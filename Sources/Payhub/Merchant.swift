// Merchant-portal client (SDK 1.1.0+).
//
// `PayhubClient` is the API-key client (`/v1`, `Authorization: Bearer phk_…`).
// `PayhubMerchantClient` is the *bearer-token* client the native apps use:
// it talks to `/merchant/*` with a short-lived stateless access token, holds
// a long-lived refresh token, and on a 401 transparently refreshes (once)
// via `/merchant/auth/token/refresh` and retries. Same transport machinery;
// only the credential model differs.
//
// Typical flow:
//   let c = PayhubMerchantClient()
//   let res = try await c.auth.login(merchantCode: "acme", username: "boss", password: pw)
//   // if res.requiresMfa, call c.auth.loginMfa(challengeToken:code:)
//   _ = try await c.payLinks.create(.init(amountMinor: 4500, merchantOrderRef: "ord-1"))
//   // persist `await c.currentTokens()` (or use onTokensRefreshed) for next launch

import Foundation

// MARK: - Models

public struct TokenPair: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

/// Either a token pair or an MFA challenge — the shape `/merchant/auth/token` returns.
public struct LoginResult: Sendable {
    public let tokens: TokenPair?
    public let requiresMFA: Bool
    public let challengeToken: String?
}

public struct SubMerchantRef: Codable, Sendable {
    public let id: String
    public let code: String
    public let codePrefix: String
    public let name: String
    enum CodingKeys: String, CodingKey { case id, code, name, codePrefix = "code_prefix" }
}

public struct Entitlements: Codable, Sendable {
    public let aggregator: Bool
    public let smartRouting: Bool
    public let payLinkQuota: Int
    enum CodingKeys: String, CodingKey {
        case aggregator
        case smartRouting = "smart_routing"
        case payLinkQuota = "pay_link_quota"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        aggregator = (try? c.decode(Bool.self, forKey: .aggregator)) ?? false
        smartRouting = (try? c.decode(Bool.self, forKey: .smartRouting)) ?? false
        payLinkQuota = (try? c.decode(Int.self, forKey: .payLinkQuota)) ?? 0
    }
}

public struct MerchantRefInfo: Codable, Sendable {
    public let id: String
    public let code: String
    public let name: String
    public let type: String
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        code = try c.decode(String.self, forKey: .code)
        name = try c.decode(String.self, forKey: .name)
        type = (try? c.decode(String.self, forKey: .type)) ?? "company"
    }
    enum CodingKeys: String, CodingKey { case id, code, name, type }
}

public struct MerchantMe: Codable, Sendable {
    public let id: String
    public let username: String
    public let role: String
    public let effectiveRole: String
    public let fullName: String
    public let email: String?
    public let mobile: String?
    public let mfaEnabled: Bool
    public let merchant: MerchantRefInfo
    public let subMerchant: SubMerchantRef?
    public let entitlements: Entitlements?
    public let pushPublicKey: String?

    enum CodingKeys: String, CodingKey {
        case id, username, role, email, mobile, merchant, entitlements
        case effectiveRole = "effective_role"
        case fullName = "full_name"
        case mfaEnabled = "mfa_enabled"
        case subMerchant = "sub_merchant"
        case pushPublicKey = "push_public_key"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        username = try c.decode(String.self, forKey: .username)
        role = try c.decode(String.self, forKey: .role)
        effectiveRole = try c.decode(String.self, forKey: .effectiveRole)
        fullName = (try? c.decode(String.self, forKey: .fullName)) ?? ""
        email = try? c.decodeIfPresent(String.self, forKey: .email)
        mobile = try? c.decodeIfPresent(String.self, forKey: .mobile)
        mfaEnabled = (try? c.decode(Bool.self, forKey: .mfaEnabled)) ?? false
        merchant = try c.decode(MerchantRefInfo.self, forKey: .merchant)
        subMerchant = try? c.decodeIfPresent(SubMerchantRef.self, forKey: .subMerchant)
        entitlements = try? c.decodeIfPresent(Entitlements.self, forKey: .entitlements)
        pushPublicKey = try? c.decodeIfPresent(String.self, forKey: .pushPublicKey)
    }
}

public struct CreatePayLinkRequest: Encodable, Sendable {
    public var amountMinor: Int64
    public var currency: String
    public var merchantOrderRef: String
    public var description: String?
    public var allowedPSPs: [String]?
    public var customerMSISDNHint: String?
    public var expiresInSeconds: Int?
    public var language: String

    public init(amountMinor: Int64, merchantOrderRef: String, currency: String = "LYD",
                description: String? = nil, allowedPSPs: [String]? = nil,
                customerMSISDNHint: String? = nil, expiresInSeconds: Int? = nil, language: String = "both") {
        self.amountMinor = amountMinor
        self.merchantOrderRef = merchantOrderRef
        self.currency = currency
        self.description = description
        self.allowedPSPs = allowedPSPs
        self.customerMSISDNHint = customerMSISDNHint
        self.expiresInSeconds = expiresInSeconds
        self.language = language
    }
    enum CodingKeys: String, CodingKey {
        case currency, description, language
        case amountMinor = "amount_minor"
        case merchantOrderRef = "merchant_order_ref"
        case allowedPSPs = "allowed_psps"
        case customerMSISDNHint = "customer_msisdn_hint"
        case expiresInSeconds = "expires_in_seconds"
    }
}

public struct PayLink: Codable, Sendable {
    public let id: String
    public let shortToken: String
    public let url: String
    public let status: String
    public let amountMinor: Int64
    public let currency: String
    public let merchantOrderRef: String
    public let description: String?
    public let allowedPSPs: [String]?
    public let expiresAt: String?
    public let attempts: Int
    public let createdAt: String?
    public let extendCount: Int
    public let lastExtendedAt: String?
    public let resharedCount: Int
    public let lastSharedAt: String?
    public let cloneGeneration: Int
    public let clonedFromId: String?

    enum CodingKeys: String, CodingKey {
        case id, url, status, currency, description, attempts
        case shortToken = "short_token"
        case amountMinor = "amount_minor"
        case merchantOrderRef = "merchant_order_ref"
        case allowedPSPs = "allowed_psps"
        case expiresAt = "expires_at"
        case createdAt = "created_at"
        case extendCount = "extend_count"
        case lastExtendedAt = "last_extended_at"
        case resharedCount = "reshared_count"
        case lastSharedAt = "last_shared_at"
        case cloneGeneration = "clone_generation"
        case clonedFromId = "cloned_from_id"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        shortToken = try c.decode(String.self, forKey: .shortToken)
        url = try c.decode(String.self, forKey: .url)
        status = try c.decode(String.self, forKey: .status)
        amountMinor = try c.decode(Int64.self, forKey: .amountMinor)
        currency = try c.decode(String.self, forKey: .currency)
        merchantOrderRef = try c.decode(String.self, forKey: .merchantOrderRef)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        allowedPSPs = try? c.decodeIfPresent([String].self, forKey: .allowedPSPs)
        expiresAt = try? c.decodeIfPresent(String.self, forKey: .expiresAt)
        attempts = (try? c.decode(Int.self, forKey: .attempts)) ?? 0
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        extendCount = (try? c.decode(Int.self, forKey: .extendCount)) ?? 0
        lastExtendedAt = try? c.decodeIfPresent(String.self, forKey: .lastExtendedAt)
        resharedCount = (try? c.decode(Int.self, forKey: .resharedCount)) ?? 0
        lastSharedAt = try? c.decodeIfPresent(String.self, forKey: .lastSharedAt)
        cloneGeneration = (try? c.decode(Int.self, forKey: .cloneGeneration)) ?? 0
        clonedFromId = try? c.decodeIfPresent(String.self, forKey: .clonedFromId)
    }
}

public struct PayLinkList: Codable, Sendable {
    public let items: [PayLink]
    public let nextCursor: String?
    enum CodingKeys: String, CodingKey { case items, nextCursor = "next_cursor" }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? c.decode([PayLink].self, forKey: .items)) ?? []
        nextCursor = try? c.decodeIfPresent(String.self, forKey: .nextCursor)
    }
}

public struct DashboardOutcome: Codable, Sendable {
    public let status: String
    public let count: Int
    public let volumeMinor: Int64
    enum CodingKeys: String, CodingKey { case status, count, volumeMinor = "volume_minor" }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decode(String.self, forKey: .status)
        count = (try? c.decode(Int.self, forKey: .count)) ?? 0
        volumeMinor = (try? c.decode(Int64.self, forKey: .volumeMinor)) ?? 0
    }
}

public struct MerchantDashboard: Codable, Sendable {
    public let windowHours: Int
    public let scope: String
    public let subMerchantId: String?
    public let paymentsByStatus: [DashboardOutcome]
    public let inflight: Int
    public let activePayLinks: Int
    public let needsFollowup: Int
    /// Populated when the caller passes `groupBySub: true` to
    /// `reports.dashboard(...)`. `nil` for non-aggregator dashboards. Added 1.2.0.
    public let subBreakdown: [SubBreakdownRow]?

    enum CodingKeys: String, CodingKey {
        case scope, inflight
        case windowHours = "window_hours"
        case subMerchantId = "sub_merchant_id"
        case paymentsByStatus = "payments_by_status"
        case activePayLinks = "active_pay_links"
        case needsFollowup = "needs_followup"
        case subBreakdown = "sub_breakdown"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        windowHours = try c.decode(Int.self, forKey: .windowHours)
        scope = (try? c.decode(String.self, forKey: .scope)) ?? "merchant"
        subMerchantId = try? c.decodeIfPresent(String.self, forKey: .subMerchantId)
        paymentsByStatus = (try? c.decode([DashboardOutcome].self, forKey: .paymentsByStatus)) ?? []
        inflight = (try? c.decode(Int.self, forKey: .inflight)) ?? 0
        activePayLinks = (try? c.decode(Int.self, forKey: .activePayLinks)) ?? 0
        needsFollowup = (try? c.decode(Int.self, forKey: .needsFollowup)) ?? 0
        subBreakdown = try? c.decodeIfPresent([SubBreakdownRow].self, forKey: .subBreakdown)
    }
}

// MARK: - Payments

/// A heterogeneous JSON value — used for the `metadata` field on PaymentDetail.
public enum JSONValue: Decodable, Sendable, Equatable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int64.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown JSON type")
    }

    /// Compact display string for a primitive; nil for composite/null values.
    public var displayString: String? {
        switch self {
        case .null, .object, .array: return nil
        case .string(let s): return s.isEmpty ? nil : s
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        case .bool(let b): return b ? "true" : "false"
        }
    }

    /// For `diff`-shaped objects like `{ "hub": …, "psp": … }`.
    public func string(forKey key: String) -> String? {
        if case let .object(dict) = self, let v = dict[key] { return v.displayString }
        return nil
    }
}

/// A single payment in the list view. Mirrors `PaymentRowOut`.
public struct PaymentRow: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let pspCode: String
    public let pspRef: String?
    public let merchantOrderRef: String
    public let amountMinor: Int64
    public let currency: String
    public let status: String
    public let createdAt: String
    public let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case pspCode = "psp_code"
        case pspRef = "psp_ref"
        case merchantOrderRef = "merchant_order_ref"
        case amountMinor = "amount_minor"
        case currency, status
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

/// One row in a payment's status-history timeline. Mirrors `PaymentEventOut`.
public struct PaymentEvent: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let eventType: String
    public let prevStatus: String?
    public let newStatus: String?
    public let source: String
    public let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case eventType = "event_type"
        case prevStatus = "prev_status"
        case newStatus = "new_status"
        case source
        case createdAt = "created_at"
    }
}

/// Full payment detail incl. events + (PSP-specific) metadata. Mirrors `PaymentDetailOut`.
public struct PaymentDetail: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let pspCode: String
    public let pspRef: String?
    public let merchantOrderRef: String
    public let amountMinor: Int64
    public let currency: String
    public let status: String
    public let createdAt: String
    public let updatedAt: String
    public let events: [PaymentEvent]
    public let metadata: [String: JSONValue]

    enum CodingKeys: String, CodingKey {
        case id
        case pspCode = "psp_code"
        case pspRef = "psp_ref"
        case merchantOrderRef = "merchant_order_ref"
        case amountMinor = "amount_minor"
        case currency, status
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case events, metadata
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        pspCode = try c.decode(String.self, forKey: .pspCode)
        pspRef = try c.decodeIfPresent(String.self, forKey: .pspRef)
        merchantOrderRef = try c.decode(String.self, forKey: .merchantOrderRef)
        amountMinor = try c.decode(Int64.self, forKey: .amountMinor)
        currency = try c.decode(String.self, forKey: .currency)
        status = try c.decode(String.self, forKey: .status)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        updatedAt = try c.decode(String.self, forKey: .updatedAt)
        events = (try? c.decodeIfPresent([PaymentEvent].self, forKey: .events)) ?? []
        metadata = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .metadata)) ?? [:]
    }
}

// MARK: - Settlements

/// A reconciled settlement file from the PSP. Mirrors `SettlementFileOut`.
public struct SettlementFile: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let pspCode: String
    public let filename: String
    public let fileSha256: String
    public let periodFrom: String?
    public let periodTo: String?
    public let rowCount: Int
    public let matchedCount: Int
    public let mismatchCount: Int
    public let missingInHubCount: Int
    public let missingInPspCount: Int
    public let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case pspCode = "psp_code"
        case filename
        case fileSha256 = "file_sha256"
        case periodFrom = "period_from"
        case periodTo = "period_to"
        case rowCount = "row_count"
        case matchedCount = "matched_count"
        case mismatchCount = "mismatch_count"
        case missingInHubCount = "missing_in_hub_count"
        case missingInPspCount = "missing_in_psp_count"
        case createdAt = "created_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        pspCode = try c.decode(String.self, forKey: .pspCode)
        filename = try c.decode(String.self, forKey: .filename)
        fileSha256 = try c.decode(String.self, forKey: .fileSha256)
        periodFrom = try c.decodeIfPresent(String.self, forKey: .periodFrom)
        periodTo = try c.decodeIfPresent(String.self, forKey: .periodTo)
        rowCount = (try? c.decodeIfPresent(Int.self, forKey: .rowCount)) ?? 0
        matchedCount = (try? c.decodeIfPresent(Int.self, forKey: .matchedCount)) ?? 0
        mismatchCount = (try? c.decodeIfPresent(Int.self, forKey: .mismatchCount)) ?? 0
        missingInHubCount = (try? c.decodeIfPresent(Int.self, forKey: .missingInHubCount)) ?? 0
        missingInPspCount = (try? c.decodeIfPresent(Int.self, forKey: .missingInPspCount)) ?? 0
        createdAt = try c.decode(String.self, forKey: .createdAt)
    }
}

/// One row from a settlement file. Mirrors `SettlementRowOut`.
public struct SettlementRow: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let merchantOrderRef: String?
    public let pspRef: String?
    public let pspStatus: String?
    public let amountMinor: Int64?
    public let currency: String?
    public let paymentId: String?
    public let status: String
    public let diff: [String: JSONValue]
    public let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case merchantOrderRef = "merchant_order_ref"
        case pspRef = "psp_ref"
        case pspStatus = "psp_status"
        case amountMinor = "amount_minor"
        case currency
        case paymentId = "payment_id"
        case status, diff
        case createdAt = "created_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        merchantOrderRef = try c.decodeIfPresent(String.self, forKey: .merchantOrderRef)
        pspRef = try c.decodeIfPresent(String.self, forKey: .pspRef)
        pspStatus = try c.decodeIfPresent(String.self, forKey: .pspStatus)
        amountMinor = try c.decodeIfPresent(Int64.self, forKey: .amountMinor)
        currency = try c.decodeIfPresent(String.self, forKey: .currency)
        paymentId = try c.decodeIfPresent(String.self, forKey: .paymentId)
        status = try c.decode(String.self, forKey: .status)
        diff = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .diff)) ?? [:]
        createdAt = try c.decode(String.self, forKey: .createdAt)
    }
}

// The canonical `DeviceInfo` (id / platform / createdAt / lastSeenAt) lives in
// `Models.swift`; it matches the server's `DeviceOut` and Kotlin's `DeviceInfo`
// 1:1. The legacy 1.1.0 `DeviceInfo` struct that used to live here is gone —
// the merged shape is the only one we expose in 1.2.0.

/// Web Push VAPID subscription keys — required only for `platform="web"`.
public struct WebPushKeys: Codable, Sendable, Equatable {
    public let p256dh: String
    public let auth: String
    public init(p256dh: String, auth: String) {
        self.p256dh = p256dh
        self.auth = auth
    }
}

// MARK: - Client

public actor PayhubMerchantClient {
    private let baseURL: URL
    private let session: URLSession
    private var accessToken: String?
    private var refreshToken: String?
    private let onTokensRefreshed: (@Sendable (TokenPair) -> Void)?

    public init(
        baseURL: URL = PayhubClient.defaultBaseURL,
        accessToken: String? = nil,
        refreshToken: String? = nil,
        onTokensRefreshed: (@Sendable (TokenPair) -> Void)? = nil,
        timeout: TimeInterval = 30,
        urlSession: URLSession? = nil
    ) {
        self.baseURL = baseURL
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.onTokensRefreshed = onTokensRefreshed
        if let urlSession = urlSession {
            self.session = urlSession
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = timeout
            config.timeoutIntervalForResource = timeout * 4
            self.session = URLSession(configuration: config)
        }
    }

    public var auth: Auth { Auth(client: self) }
    public var payLinks: PayLinks { PayLinks(client: self) }
    public var reports: Reports { Reports(client: self) }
    public var devices: Devices { Devices(client: self) }
    public var payments: Payments { Payments(client: self) }
    public var settlements: Settlements { Settlements(client: self) }
    // 1.2.0
    public var account: Account { Account(client: self) }
    public var mfa: Mfa { Mfa(client: self) }
    public var org: Org { Org(client: self) }
    public var subMerchants: SubMerchants { SubMerchants(client: self) }

    /// The currently-held token pair, or nil if not logged in.
    public func currentTokens() -> TokenPair? {
        guard let a = accessToken, let r = refreshToken else { return nil }
        return TokenPair(accessToken: a, refreshToken: r, expiresIn: 0)
    }

    fileprivate func setTokens(_ tp: TokenPair) {
        accessToken = tp.accessToken
        refreshToken = tp.refreshToken
        onTokensRefreshed?(tp)
    }

    fileprivate func clearTokens() {
        accessToken = nil
        refreshToken = nil
    }

    // MARK: - Internals

    fileprivate func request(method: String, path: String, body: Data?, authed: Bool = true) async throws -> Data {
        let (status1, data1) = try await exec(method: method, path: path, body: body, includeAuth: authed)
        if status1 != 401 || !authed || refreshToken == nil {
            return try Self.successOrThrow(status: status1, data: data1)
        }
        // 401 on an authed call → one-shot refresh, then retry once.
        guard let rt = refreshToken else { return try Self.successOrThrow(status: status1, data: data1) }
        var refreshed: TokenPair?
        do {
            let (s, d) = try await exec(
                method: "POST", path: "/merchant/auth/token/refresh",
                body: try JSONEncoder().encode(["refresh_token": rt]), includeAuth: false)
            if (200..<300).contains(s) {
                refreshed = try JSONDecoder().decode(TokenPair.self, from: d)
            }
        } catch {
            refreshed = nil
        }
        guard let tp = refreshed else { return try Self.successOrThrow(status: status1, data: data1) }
        setTokens(tp)
        let (status2, data2) = try await exec(method: method, path: path, body: body, includeAuth: true)
        return try Self.successOrThrow(status: status2, data: data2)
    }

    private static func successOrThrow(status: Int, data: Data) throws -> Data {
        if (200..<300).contains(status) { return data }
        throw ErrorMapping.fromEnvelope(httpStatus: status, body: data, retryAfter: nil)
    }

    private func exec(method: String, path: String, body: Data?, includeAuth: Bool) async throws -> (Int, Data) {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        // Path may carry a query string; split it so URLComponents encodes it.
        if let q = path.firstIndex(of: "?") {
            components.path = (components.path == "/" ? "" : components.path) + String(path[..<q])
            components.query = String(path[path.index(after: q)...])
        } else {
            components.path = (components.path == "/" ? "" : components.path) + path
        }
        guard let url = components.url else {
            throw PayhubError.transport(kind: .connection, message: "bad URL")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("payhub-swift/\(PayhubClient.version) (merchant)", forHTTPHeaderField: "User-Agent")
        if includeAuth, let a = accessToken { req.setValue("Bearer \(a)", forHTTPHeaderField: "Authorization") }
        if let body = body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw PayhubError.transport(kind: .decode, message: "non-HTTP response")
            }
            return (http.statusCode, data)
        } catch let payhubErr as PayhubError {
            throw payhubErr
        } catch let urlErr as URLError {
            throw urlErr.code == .timedOut
                ? PayhubError.transport(kind: .timeout, message: urlErr.localizedDescription)
                : PayhubError.transport(kind: .connection, message: urlErr.localizedDescription)
        } catch {
            throw PayhubError.transport(kind: .connection, message: "\(error)")
        }
    }

    fileprivate func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw PayhubError.transport(kind: .decode, message: "\(error)") }
    }

    fileprivate func consumeTokenResponse(_ data: Data) throws -> LoginResult {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if (obj["requires_mfa"] as? Bool) == true {
            return LoginResult(tokens: nil, requiresMFA: true, challengeToken: obj["challenge_token"] as? String)
        }
        let tp = try decode(TokenPair.self, from: data)
        setTokens(tp)
        return LoginResult(tokens: tp, requiresMFA: false, challengeToken: nil)
    }

    fileprivate func currentRefreshToken() -> String? { refreshToken }

    // MARK: - Resources

    public struct Auth: Sendable {
        let client: PayhubMerchantClient

        public func login(merchantCode: String, username: String, password: String, subCode: String? = nil) async throws -> LoginResult {
            var payload: [String: String] = ["merchant_code": merchantCode, "username": username, "password": password]
            if let subCode = subCode { payload["sub_code"] = subCode }
            let data = try await client.request(method: "POST", path: "/merchant/auth/token",
                                                body: try JSONEncoder().encode(payload), authed: false)
            return try await client.consumeTokenResponse(data)
        }

        public func loginMfa(challengeToken: String, code: String) async throws -> LoginResult {
            let data = try await client.request(method: "POST", path: "/merchant/auth/token/mfa",
                body: try JSONEncoder().encode(["challenge_token": challengeToken, "code": code]), authed: false)
            return try await client.consumeTokenResponse(data)
        }

        public func tokenRefresh(refreshToken: String) async throws -> TokenPair {
            let data = try await client.request(method: "POST", path: "/merchant/auth/token/refresh",
                body: try JSONEncoder().encode(["refresh_token": refreshToken]), authed: false)
            let tp = try await client.decode(TokenPair.self, from: data)
            await client.setTokens(tp)
            return tp
        }

        public func logout() async throws {
            guard let rt = await client.currentRefreshToken() else { return }
            _ = try? await client.request(method: "POST", path: "/merchant/auth/token/revoke",
                body: try JSONEncoder().encode(["refresh_token": rt]), authed: false)
            await client.clearTokens()
        }

        public func forgotPassword(merchantCode: String, username: String, subCode: String? = nil) async throws {
            var payload: [String: String] = ["merchant_code": merchantCode, "username": username]
            if let subCode = subCode { payload["sub_code"] = subCode }
            _ = try await client.request(method: "POST", path: "/merchant/auth/forgot-password",
                body: try JSONEncoder().encode(payload), authed: false)
        }

        public func acceptInvite(token: String, newPassword: String) async throws {
            _ = try await client.request(method: "POST", path: "/merchant/auth/accept-invite",
                body: try JSONEncoder().encode(["token": token, "new_password": newPassword]), authed: false)
        }

        public func me() async throws -> MerchantMe {
            try await client.decode(MerchantMe.self, from: client.request(method: "GET", path: "/merchant/auth/me", body: nil))
        }
    }

    public struct PayLinks: Sendable {
        let client: PayhubMerchantClient

        public func create(_ request: CreatePayLinkRequest) async throws -> PayLink {
            try await client.decode(PayLink.self, from: client.request(
                method: "POST", path: "/merchant/pay-links", body: try JSONEncoder().encode(request)))
        }

        public func list(status: String? = nil, expiringBefore: String? = nil, bucket: String? = nil,
                         limit: Int? = nil, cursor: String? = nil) async throws -> PayLinkList {
            var q: [String] = []
            if let status = status { q.append("status=\(status)") }
            if let expiringBefore = expiringBefore { q.append("expiring_before=\(expiringBefore)") }
            if let bucket = bucket { q.append("bucket=\(bucket)") }
            if let limit = limit { q.append("limit=\(limit)") }
            if let cursor = cursor { q.append("cursor=\(cursor)") }
            let path = "/merchant/pay-links" + (q.isEmpty ? "" : "?" + q.joined(separator: "&"))
            return try await client.decode(PayLinkList.self, from: client.request(method: "GET", path: path, body: nil))
        }

        public func get(_ id: String) async throws -> PayLink {
            try await client.decode(PayLink.self, from: client.request(method: "GET", path: "/merchant/pay-links/\(id)", body: nil))
        }

        public func cancel(_ id: String) async throws -> PayLink {
            try await client.decode(PayLink.self, from: client.request(method: "POST", path: "/merchant/pay-links/\(id)/cancel", body: nil))
        }

        public func extend(_ id: String, additionalSeconds: Int) async throws -> PayLink {
            try await client.decode(PayLink.self, from: client.request(method: "POST", path: "/merchant/pay-links/\(id)/extend",
                body: try JSONEncoder().encode(["additional_seconds": additionalSeconds])))
        }

        public func clone(_ id: String) async throws -> PayLink {
            try await client.decode(PayLink.self, from: client.request(method: "POST", path: "/merchant/pay-links/\(id)/clone", body: nil))
        }

        public func markShared(_ id: String) async throws -> PayLink {
            try await client.decode(PayLink.self, from: client.request(method: "POST", path: "/merchant/pay-links/\(id)/mark-shared", body: nil))
        }
    }

    public struct Reports: Sendable {
        let client: PayhubMerchantClient

        public func dashboard(windowHours: Int? = nil, groupBySub: Bool = false) async throws -> MerchantDashboard {
            var q: [String] = []
            if let windowHours = windowHours { q.append("window_hours=\(windowHours)") }
            if groupBySub { q.append("group_by=sub") }
            let path = "/merchant/dashboard" + (q.isEmpty ? "" : "?" + q.joined(separator: "&"))
            return try await client.decode(MerchantDashboard.self, from: client.request(method: "GET", path: path, body: nil))
        }
    }

    // MARK: Payments
    //
    // 1.2.0: the namespace returns the typed `PaymentList` / `PaymentView` envelopes
    // mirroring the server's `app/api/merchant/payments.py`. The 1.1.0 `list(psp:status:limit:offset)
    // -> [PaymentRow]` and `get(_:) -> PaymentDetail` shapes were replaced — callers move to the
    // cursor-paginated form (`after`, not `offset`) and the sub-merchant filter is first-class.

    public struct Payments: Sendable {
        let client: PayhubMerchantClient

        /// List payments for the signed-in merchant. Cursor-paginated via `after`.
        public func list(
            status: String? = nil,
            subMerchantId: String? = nil,
            after: String? = nil,
            limit: Int = 50
        ) async throws -> PaymentList {
            var q: [String] = []
            if let status = status, !status.isEmpty { q.append("status=\(status)") }
            if let subMerchantId = subMerchantId, !subMerchantId.isEmpty { q.append("sub_merchant_id=\(subMerchantId)") }
            if let after = after, !after.isEmpty { q.append("after=\(after)") }
            q.append("limit=\(limit)")
            let path = "/merchant/payments?" + q.joined(separator: "&")
            return try await client.decode(PaymentList.self,
                from: client.request(method: "GET", path: path, body: nil))
        }

        /// Fetch one payment incl. its event history.
        public func get(_ id: String) async throws -> PaymentView {
            try await client.decode(PaymentView.self,
                from: client.request(method: "GET", path: "/merchant/payments/\(id)", body: nil))
        }
    }

    // MARK: Settlements
    //
    // 1.2.0: the namespace now returns typed `SettlementList` / `Settlement` /
    // `SettlementRows` envelopes (cursor-paginated). The 1.1.0 array-shaped
    // shape (`[SettlementFile]` / `[SettlementRow]`) was replaced — callers
    // switch to the `.items` / `.cursor` form.

    public struct Settlements: Sendable {
        let client: PayhubMerchantClient

        /// List settlement files. Cursor-paginated via `after`.
        public func list(
            subMerchantId: String? = nil,
            after: String? = nil,
            limit: Int = 50
        ) async throws -> SettlementList {
            var q: [String] = []
            if let subMerchantId = subMerchantId, !subMerchantId.isEmpty { q.append("sub_merchant_id=\(subMerchantId)") }
            if let after = after, !after.isEmpty { q.append("after=\(after)") }
            q.append("limit=\(limit)")
            let path = "/merchant/settlements?" + q.joined(separator: "&")
            return try await client.decode(SettlementList.self,
                from: client.request(method: "GET", path: path, body: nil))
        }

        /// Fetch a settlement's header / counters.
        public func get(_ id: String) async throws -> Settlement {
            try await client.decode(Settlement.self,
                from: client.request(method: "GET", path: "/merchant/settlements/\(id)", body: nil))
        }

        /// Paginated rows for a given settlement.
        public func rows(_ id: String, after: String? = nil, limit: Int = 200) async throws -> SettlementRows {
            var q: [String] = []
            if let after = after, !after.isEmpty { q.append("after=\(after)") }
            q.append("limit=\(limit)")
            let path = "/merchant/settlements/\(id)/rows?" + q.joined(separator: "&")
            return try await client.decode(SettlementRows.self,
                from: client.request(method: "GET", path: path, body: nil))
        }
    }

    // MARK: Devices
    //
    // 1.2.0: `register(...)` switches to the typed `DevicePlatform` enum +
    // `p256dh` / `authSecret` parameters (which the SDK packs into the
    // nested `keys: {p256dh, auth}` envelope the server's
    // `app/api/merchant/devices.py` expects). Returns the typed `DeviceInfo`
    // (id / platform / createdAt / lastSeenAt — the server does NOT echo the
    // raw token in the response). `unregister(token:)` keeps the JSON-body
    // DELETE (security-review fix from 1.1.0).

    public struct Devices: Sendable {
        let client: PayhubMerchantClient

        /// List the signed-in user's active push device registrations.
        public func list() async throws -> [DeviceInfo] {
            try await client.decode([DeviceInfo].self,
                from: client.request(method: "GET", path: "/merchant/devices", body: nil))
        }

        /// Register (or refresh) a push token. `p256dh` / `authSecret` are
        /// required when `platform == .web` (Web Push VAPID keys); the server
        /// 422s if they're missing. For `.android` / `.ios` they must be `nil`.
        /// The server's request schema nests the Web-Push keys under
        /// ``"keys": {"p256dh": …, "auth": …}`` so we encode that envelope
        /// when the caller supplies them (matches `app/api/merchant/devices.py`
        /// `RegisterDeviceBody`).
        public func register(
            platform: DevicePlatform,
            token: String,
            p256dh: String? = nil,
            authSecret: String? = nil
        ) async throws -> DeviceInfo {
            struct Keys: Encodable {
                let p256dh: String
                let auth: String
            }
            struct Body: Encodable {
                let platform: String
                let token: String
                let keys: Keys?
            }
            let keys: Keys? = (p256dh != nil && authSecret != nil)
                ? Keys(p256dh: p256dh!, auth: authSecret!)
                : nil
            let body = try JSONEncoder().encode(Body(
                platform: platform.rawValue, token: token, keys: keys))
            return try await client.decode(DeviceInfo.self,
                from: client.request(method: "POST", path: "/merchant/devices", body: body))
        }

        /// Unregister a push token (no-op if it doesn't exist). Sends the
        /// token in a JSON body (not a query param) so it doesn't show up in
        /// access logs.
        public func unregister(token: String) async throws {
            struct Body: Encodable { let token: String }
            _ = try await client.request(method: "DELETE", path: "/merchant/devices",
                body: try JSONEncoder().encode(Body(token: token)))
        }
    }

    // MARK: Account (1.2.0)
    //
    // `me()` delegates to `auth.me()` so callers don't need to reach across
    // namespaces. `changePassword` surfaces a `mfa_required` 401 as
    // `MfaRequiredError` (see `ErrorMapping.fromEnvelope`) — auth state is
    // preserved; the caller re-prompts for TOTP and retries.

    public struct Account: Sendable {
        let client: PayhubMerchantClient

        public func me() async throws -> MerchantMe {
            // Inline the GET rather than delegate to `client.auth.me()` so we
            // don't have to hop the actor boundary twice (once for `auth`,
            // once for `me()`); the wire shape is identical.
            try await client.decode(MerchantMe.self,
                from: client.request(method: "GET", path: "/merchant/auth/me", body: nil))
        }

        /// Change the signed-in user's password. When MFA is enabled the
        /// server requires a current TOTP `code`; without it the server
        /// returns 401 with envelope `code = "hub.merchant.mfa_required"`
        /// which the SDK surfaces as `MfaRequiredError`. Matches the server's
        /// `ChangePasswordBody` (`old_password`, `new_password`, `code`).
        public func changePassword(
            oldPassword: String,
            newPassword: String,
            code: String? = nil
        ) async throws {
            struct Body: Encodable {
                let oldPassword: String
                let newPassword: String
                let code: String?
                enum CodingKeys: String, CodingKey {
                    case oldPassword = "old_password"
                    case newPassword = "new_password"
                    case code
                }
                func encode(to encoder: Encoder) throws {
                    var c = encoder.container(keyedBy: CodingKeys.self)
                    try c.encode(oldPassword, forKey: .oldPassword)
                    try c.encode(newPassword, forKey: .newPassword)
                    try c.encodeIfPresent(code, forKey: .code)
                }
            }
            let body = try JSONEncoder().encode(
                Body(oldPassword: oldPassword, newPassword: newPassword, code: code))
            _ = try await client.request(method: "POST", path: "/merchant/auth/change-password", body: body)
        }

        /// Sparse profile update — only non-nil `ProfilePatch` fields ride the
        /// wire. A mobile or email change clears the matching `_verified_at`
        /// flag server-side; the user must re-verify.
        public func updateProfile(_ patch: ProfilePatch) async throws -> MerchantMe {
            let body = try JSONEncoder().encode(patch)
            return try await client.decode(MerchantMe.self,
                from: client.request(method: "PATCH", path: "/merchant/auth/me", body: body))
        }

        /// Begin TOTP enrolment. The server returns the secret + otpauth URI;
        /// the caller renders a QR (and a copy-paste secret), then `mfaConfirm`s
        /// with the first 6-digit code.
        public func mfaEnrol() async throws -> MfaEnrol {
            try await client.decode(MfaEnrol.self,
                from: client.request(method: "POST", path: "/merchant/auth/mfa/enrol", body: nil))
        }

        /// Confirm an in-progress enrolment with the first 6-digit TOTP code.
        public func mfaConfirm(code: String) async throws {
            struct Body: Encodable { let code: String }
            _ = try await client.request(method: "POST", path: "/merchant/auth/mfa/confirm",
                body: try JSONEncoder().encode(Body(code: code)))
        }

        /// Disable TOTP — requires re-supplying the password (defence in depth).
        /// Matches the server's `DisableBody` (`{password: …}`), NOT a TOTP code.
        public func mfaDisable(password: String) async throws {
            struct Body: Encodable { let password: String }
            _ = try await client.request(method: "POST", path: "/merchant/auth/mfa/disable",
                body: try JSONEncoder().encode(Body(password: password)))
        }
    }

    // MARK: Mfa (1.2.0)
    //
    // Alias namespace exposing the MFA endpoints under `client.mfa.*` — same
    // routes the `Account` namespace covers, kept as a separate surface so
    // app code reads naturally (`client.mfa.enrol()` vs `client.account.mfaEnrol()`).

    public struct Mfa: Sendable {
        let client: PayhubMerchantClient

        public func enrol() async throws -> MfaEnrol {
            try await client.account.mfaEnrol()
        }

        public func confirm(code: String) async throws {
            try await client.account.mfaConfirm(code: code)
        }

        /// Disable MFA, password-gated (NOT a TOTP code — see `Account.mfaDisable`).
        public func disable(password: String) async throws {
            try await client.account.mfaDisable(password: password)
        }
    }

    // MARK: Org (1.2.0)
    //
    // PATCH semantics: `OrgPatch` uses `encodeIfPresent` so nil fields are
    // omitted (the server treats "missing key" == unchanged; passing `""` for
    // a field clears it — server coerces `""` → null).

    public struct Org: Sendable {
        let client: PayhubMerchantClient

        public func get() async throws -> OrgInfo {
            try await client.decode(OrgInfo.self,
                from: client.request(method: "GET", path: "/merchant/org", body: nil))
        }

        public func update(_ patch: OrgPatch) async throws -> OrgInfo {
            let body = try JSONEncoder().encode(patch)
            return try await client.decode(OrgInfo.self,
                from: client.request(method: "PATCH", path: "/merchant/org", body: body))
        }
    }

    // MARK: SubMerchants (1.2.0)
    //
    // Mirrors `app/api/merchant/sub_merchants.py`. Nested `users` / `apiKeys`
    // namespaces avoid the server's flat URL space leaking into Swift call
    // sites (`client.subMerchants.users.create(...)` reads naturally).
    //
    // Soft-disable is via `update(id, SubMerchantPatch(status: "disabled"))`;
    // re-enable is the same call with `"active"`. `delete(id:)` is a hard
    // delete (409 if any payments exist for the sub). Sub-user disable is
    // `DELETE` (the server has no `/disable` action endpoint — the
    // soft-disable for a user is `update(... SubUserPatch(status: "disabled"))`).

    public struct SubMerchants: Sendable {
        let client: PayhubMerchantClient

        public var users: Users { Users(client: client) }
        public var apiKeys: ApiKeys { ApiKeys(client: client) }

        public func list() async throws -> [SubMerchant] {
            try await client.decode([SubMerchant].self,
                from: client.request(method: "GET", path: "/merchant/sub-merchants", body: nil))
        }

        public func get(_ id: String) async throws -> SubMerchant {
            try await client.decode(SubMerchant.self,
                from: client.request(method: "GET", path: "/merchant/sub-merchants/\(id)", body: nil))
        }

        public func create(_ body: SubMerchantCreate) async throws -> SubMerchant {
            let payload = try JSONEncoder().encode(body)
            return try await client.decode(SubMerchant.self,
                from: client.request(method: "POST", path: "/merchant/sub-merchants", body: payload))
        }

        public func update(_ id: String, _ patch: SubMerchantPatch) async throws -> SubMerchant {
            let body = try JSONEncoder().encode(patch)
            return try await client.decode(SubMerchant.self,
                from: client.request(method: "PATCH", path: "/merchant/sub-merchants/\(id)", body: body))
        }

        /// Hard-delete a sub-merchant. The server 409s if any payments reference
        /// it (audit / PCI retention) — disable it via
        /// ``update(id, SubMerchantPatch(status: "disabled"))`` instead.
        public func delete(_ id: String) async throws {
            _ = try await client.request(method: "DELETE",
                path: "/merchant/sub-merchants/\(id)", body: nil)
        }

        public struct Users: Sendable {
            let client: PayhubMerchantClient

            public func list(subMerchantId: String) async throws -> [SubUser] {
                try await client.decode([SubUser].self,
                    from: client.request(method: "GET",
                        path: "/merchant/sub-merchants/\(subMerchantId)/users", body: nil))
            }

            /// Create a sub-user. The server mints a single-use INVITE token
            /// (72h) and bundles the resulting link into the response —
            /// `SubUserCreated.inviteUrl` is the operator-shareable link.
            public func create(subMerchantId: String, _ body: SubUserCreate) async throws -> SubUserCreated {
                let payload = try JSONEncoder().encode(body)
                return try await client.decode(SubUserCreated.self,
                    from: client.request(method: "POST",
                        path: "/merchant/sub-merchants/\(subMerchantId)/users", body: payload))
            }

            /// Sparse PATCH — only non-nil `SubUserPatch` fields ride the wire.
            /// Re-enabling a disabled sub-user is
            /// ``update(subMerchantId, userId, SubUserPatch(status: "active"))``.
            public func update(subMerchantId: String, userId: String, _ patch: SubUserPatch) async throws -> SubUser {
                let payload = try JSONEncoder().encode(patch)
                return try await client.decode(SubUser.self,
                    from: client.request(method: "PATCH",
                        path: "/merchant/sub-merchants/\(subMerchantId)/users/\(userId)", body: payload))
            }

            public func reissueInvite(subMerchantId: String, userId: String) async throws -> ReissueInvite {
                try await client.decode(ReissueInvite.self,
                    from: client.request(method: "POST",
                        path: "/merchant/sub-merchants/\(subMerchantId)/users/\(userId)/reissue-invite",
                        body: nil))
            }

            /// Clear a sub-user's MFA. The acting owner supplies their own
            /// current TOTP `code` as a guard against accidental clears
            /// (server's `SubUserClearMfaBody` — wire key is `code`, NOT
            /// `owner_totp_code`).
            public func clearMfa(subMerchantId: String, userId: String, code: String) async throws {
                struct Body: Encodable { let code: String }
                _ = try await client.request(method: "POST",
                    path: "/merchant/sub-merchants/\(subMerchantId)/users/\(userId)/clear-mfa",
                    body: try JSONEncoder().encode(Body(code: code)))
            }

            /// Disable (soft-delete) a sub-user — the server exposes this as
            /// `DELETE /merchant/sub-merchants/{sid}/users/{uid}` (NOT a
            /// `/disable` action endpoint). Re-enable via
            /// ``update(subMerchantId, userId, SubUserPatch(status: "active"))``.
            public func disable(subMerchantId: String, userId: String) async throws {
                _ = try await client.request(method: "DELETE",
                    path: "/merchant/sub-merchants/\(subMerchantId)/users/\(userId)", body: nil)
            }
        }

        public struct ApiKeys: Sendable {
            let client: PayhubMerchantClient

            /// List the (masked) API keys minted for one sub-merchant.
            public func list(subMerchantId: String) async throws -> [MerchantApiKey] {
                try await client.decode([MerchantApiKey].self,
                    from: client.request(method: "GET",
                        path: "/merchant/sub-merchants/\(subMerchantId)/api-keys", body: nil))
            }

            /// Mint a new API key for one sub-merchant. The plaintext `secret`
            /// on the returned `MerchantApiKeyWithSecret` is shown **once** —
            /// persist or hand it to the operator immediately. The server
            /// stores only an argon2 hash. Matches the server's
            /// `SubApiKeyCreate` body (`scopes`, `allowed_ips`, `rate_limit_tier`).
            public func create(
                subMerchantId: String,
                scopes: [String],
                allowedIps: [String] = [],
                rateLimitTier: String = "standard"
            ) async throws -> MerchantApiKeyWithSecret {
                struct Body: Encodable {
                    let scopes: [String]
                    let allowedIps: [String]
                    let rateLimitTier: String
                    enum CodingKeys: String, CodingKey {
                        case scopes
                        case allowedIps = "allowed_ips"
                        case rateLimitTier = "rate_limit_tier"
                    }
                }
                let body = try JSONEncoder().encode(Body(
                    scopes: scopes, allowedIps: allowedIps, rateLimitTier: rateLimitTier))
                return try await client.decode(MerchantApiKeyWithSecret.self,
                    from: client.request(method: "POST",
                        path: "/merchant/sub-merchants/\(subMerchantId)/api-keys", body: body))
            }

            /// Revoke a sub-merchant API key. Returns the now-revoked (masked) row.
            public func revoke(subMerchantId: String, keyId: String) async throws -> MerchantApiKey {
                try await client.decode(MerchantApiKey.self,
                    from: client.request(method: "POST",
                        path: "/merchant/sub-merchants/\(subMerchantId)/api-keys/\(keyId)/revoke",
                        body: nil))
            }
        }
    }
}
