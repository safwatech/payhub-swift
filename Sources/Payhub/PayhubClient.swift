// Async-only PayHub client built on URLSession + structured concurrency.
// Construct one per app and reuse — URLSession holds a connection pool.

import Foundation

public actor PayhubClient {
    public static let version = "1.2.0"
    public static let defaultBaseURL = URL(string: "https://app.payhub.ly")!

    private let apiKey: String
    private let baseURL: URL
    private let session: URLSession
    private let maxRetries: Int
    private let userAgent: String

    public init(
        apiKey: String,
        baseURL: URL = PayhubClient.defaultBaseURL,
        timeout: TimeInterval = 30,
        maxRetries: Int = 2,
        urlSession: URLSession? = nil,
        userAgentSuffix: String? = nil
    ) throws {
        guard apiKey.hasPrefix("phk_") else {
            throw PayhubError.invalidArgument("PayHub API key must start with 'phk_'")
        }
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.maxRetries = maxRetries
        if let urlSession = urlSession {
            self.session = urlSession
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = timeout
            config.timeoutIntervalForResource = timeout * 4
            self.session = URLSession(configuration: config)
        }
        let device = "\(ProcessInfo.processInfo.operatingSystemVersionString); \(Self.platformTag())"
        let base = "payhub-swift/\(Self.version) (\(device))"
        self.userAgent = userAgentSuffix.map { "\(base) \($0)" } ?? base
    }

    private static func platformTag() -> String {
        #if os(iOS)
        return "iOS"
        #elseif os(macOS)
        return "macOS"
        #elseif os(watchOS)
        return "watchOS"
        #elseif os(tvOS)
        return "tvOS"
        #elseif os(Linux)
        return "Linux"
        #else
        return "unknown"
        #endif
    }

    // MARK: - Resources

    public var payments: Payments { Payments(client: self) }
    public var health: HealthResource { HealthResource(client: self) }

    public struct Payments: Sendable {
        let client: PayhubClient

        public func create(_ request: CreatePaymentRequest, idempotencyKey: String? = nil) async throws -> Payment {
            let key = idempotencyKey ?? UUID().uuidString
            let raw = try await client.requestRaw(
                method: "POST", path: "/v1/payments",
                body: try JSONEncoder.snakeCase.encode(request),
                idempotencyKey: key, retriable: true)
            return try Payment.fromJSON(parseObject(raw))
        }

        public func confirmOTP(paymentId: String, code: String, idempotencyKey: String? = nil) async throws -> Payment {
            let key = idempotencyKey ?? UUID().uuidString
            let body = try JSONEncoder().encode(["code": code])
            let raw = try await client.requestRaw(
                method: "POST", path: "/v1/payments/\(paymentId)/otp",
                body: body, idempotencyKey: key, retriable: true)
            return try Payment.fromJSON(parseObject(raw))
        }

        public func refund(paymentId: String, amountMinor: Int64? = nil, reason: String? = nil,
                           idempotencyKey: String? = nil) async throws -> Payment {
            let key = idempotencyKey ?? UUID().uuidString
            let body = try JSONEncoder.snakeCase.encode(RefundRequest(amountMinor: amountMinor, reason: reason))
            let raw = try await client.requestRaw(
                method: "POST", path: "/v1/payments/\(paymentId)/refund",
                body: body, idempotencyKey: key, retriable: true)
            return try Payment.fromJSON(parseObject(raw))
        }

        public func retrieve(_ paymentId: String) async throws -> Payment {
            let raw = try await client.requestRaw(
                method: "GET", path: "/v1/payments/\(paymentId)",
                body: nil, idempotencyKey: nil, retriable: true)
            return try Payment.fromJSON(parseObject(raw))
        }
    }

    public struct HealthResource: Sendable {
        let client: PayhubClient

        public func check() async throws -> Health {
            let raw = try await client.requestRaw(
                method: "GET", path: "/v1/health",
                body: nil, idempotencyKey: nil, retriable: true)
            do {
                return try JSONDecoder().decode(Health.self, from: raw)
            } catch {
                throw PayhubError.transport(kind: .decode, message: "\(error)")
            }
        }
    }

    // MARK: - Internals

    internal func requestRaw(
        method: String,
        path: String,
        body: Data?,
        idempotencyKey: String?,
        retriable: Bool
    ) async throws -> Data {
        let url = baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
            .standardized
        // appendingPathComponent of a leading-slash path strips it — rebuild via URLComponents.
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.path = (components.path == "/" ? "" : components.path) + path
        let finalURL = components.url ?? url

        let attempts = retriable ? max(1, maxRetries + 1) : 1
        var lastErr: PayhubError?

        for attempt in 0..<attempts {
            var req = URLRequest(url: finalURL)
            req.httpMethod = method
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if let key = idempotencyKey {
                req.setValue(key, forHTTPHeaderField: "Idempotency-Key")
            }
            if let body = body {
                req.httpBody = body
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }

            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse else {
                    throw PayhubError.transport(kind: .decode, message: "non-HTTP response")
                }
                if (200..<300).contains(http.statusCode) {
                    return data
                }
                let retryAfter = (http.value(forHTTPHeaderField: "Retry-After")).flatMap(Int.init)
                let apiErr = ErrorMapping.fromEnvelope(httpStatus: http.statusCode, body: data, retryAfter: retryAfter)
                if retriable, http.statusCode >= 500 || http.statusCode == 429,
                   attempt + 1 < attempts {
                    let waitMs = retryAfter.map { $0 * 1000 } ?? backoffMs(attempt: attempt)
                    try await Task.sleep(nanoseconds: UInt64(waitMs) * 1_000_000)
                    // Only `PayhubError` cases drive the retry loop's
                    // accumulator; typed merchant errors (validation /
                    // mfa-required) are 4xx-only and never reach the
                    // retry-eligible branch above.
                    if let pe = apiErr as? PayhubError { lastErr = pe }
                    continue
                }
                throw apiErr
            } catch let payhubErr as PayhubError {
                throw payhubErr
            } catch let urlErr as URLError {
                lastErr = urlErr.code == .timedOut
                    ? .transport(kind: .timeout, message: urlErr.localizedDescription)
                    : .transport(kind: .connection, message: urlErr.localizedDescription)
            } catch {
                lastErr = .transport(kind: .connection, message: "\(error)")
            }

            if retriable, attempt + 1 < attempts {
                try await Task.sleep(nanoseconds: UInt64(backoffMs(attempt: attempt)) * 1_000_000)
                continue
            }
            throw lastErr ?? .transport(kind: .connection, message: "payhub: unreachable retry loop")
        }
        throw lastErr ?? .transport(kind: .connection, message: "payhub: unreachable retry loop")
    }

    private nonisolated func backoffMs(attempt: Int) -> Int {
        let base = 500 * (1 << attempt)
        let jitter = Double.random(in: 0.8...1.2)
        return Int(Double(base) * jitter)
    }
}

private func parseObject(_ data: Data) throws -> [String: Any] {
    do {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PayhubError.transport(kind: .decode, message: "expected JSON object")
        }
        return obj
    } catch let payhubErr as PayhubError {
        throw payhubErr
    } catch {
        throw PayhubError.transport(kind: .decode, message: "\(error)")
    }
}

private extension JSONEncoder {
    static var snakeCase: JSONEncoder {
        let e = JSONEncoder()
        // Models declare their own snake_case keys; conversion is unnecessary.
        return e
    }
}
