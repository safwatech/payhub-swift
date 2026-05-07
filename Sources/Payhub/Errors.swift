// Typed error hierarchy. The PayHub server returns
//     { "error": { "code": "...", "message": "...", "details": {...}, "request_id": "..." } }
// on every non-2xx; we surface this as PayhubError.api(...) with a typed
// `kind` so callers can match exhaustively. Transport failures land on
// PayhubError.transport(...).

import Foundation

public enum PayhubError: Error, CustomStringConvertible {
    public enum APIKind: Equatable, Sendable {
        case authentication
        case permission
        case notFound
        case validation
        case idempotencyConflict
        case rateLimited(retryAfter: Int?)
        case gateway
        case server
        case other
    }

    public enum TransportKind: Equatable, Sendable {
        case timeout
        case connection
        case decode
    }

    case api(kind: APIKind, code: String, httpStatus: Int, message: String, details: [String: Any], requestId: String?)
    case transport(kind: TransportKind, message: String)
    case webhookSignature(WebhookSignatureFailure)
    case invalidArgument(String)

    public var description: String {
        switch self {
        case .api(_, let code, let status, let message, _, let requestId):
            let suffix = requestId.map { " [request_id=\($0)]" } ?? ""
            return "PayhubAPIError[\(status) \(code)]: \(message)\(suffix)"
        case .transport(let kind, let message):
            return "PayhubTransportError[\(kind)]: \(message)"
        case .webhookSignature(let f):
            return "WebhookSignatureError: \(f)"
        case .invalidArgument(let m):
            return "InvalidArgument: \(m)"
        }
    }
}

public enum WebhookSignatureFailure: Error, Equatable, Sendable {
    case malformedHeader(String)
    case timestampOutOfTolerance(skewSeconds: Int)
    case invalidSignature(String)
}

internal enum ErrorMapping {
    static func fromEnvelope(httpStatus: Int, body: Data, retryAfter: Int?) -> PayhubError {
        var code = "hub.unknown"
        var message = "HTTP \(httpStatus)"
        var details: [String: Any] = [:]
        var requestId: String? = nil

        if !body.isEmpty,
           let parsed = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let err = parsed["error"] as? [String: Any] {
            code = err["code"] as? String ?? code
            message = err["message"] as? String ?? message
            requestId = err["request_id"] as? String
            details = err["details"] as? [String: Any] ?? [:]
        }

        let kind: PayhubError.APIKind
        switch httpStatus {
        case 401: kind = .authentication
        case 403: kind = .permission
        case 404: kind = .notFound
        case 409: kind = .idempotencyConflict
        case 422: kind = .validation
        case 429: kind = .rateLimited(retryAfter: retryAfter)
        case 500..<600 where code.hasPrefix("gateway."): kind = .gateway
        case 500..<600: kind = .server
        default: kind = .other
        }
        return .api(kind: kind, code: code, httpStatus: httpStatus, message: message, details: details, requestId: requestId)
    }
}
