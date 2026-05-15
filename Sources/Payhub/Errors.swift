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

// MARK: - Typed merchant-client errors (1.2.0)
//
// Added so the native apps' `ErrorCatalog` can switch on a typed error
// instead of pattern-matching `PayhubError.api(code: ...)`. The merchant
// transport recognises `code == "mfa_required"` (401, auth state preserved)
// and `params != nil || code` matching a `merchant.*` prefix (4xx validation)
// and surfaces those as `MfaRequiredError` / `MerchantValidationError`
// respectively. Anything else falls through to `PayhubError.api(...)`.

/// A 401 carrying `code = "mfa_required"`. The caller's bearer/refresh state
/// is **unchanged** — re-prompt for TOTP and retry the call. Do NOT clear the
/// session.
public struct MfaRequiredError: Error, Sendable, Equatable {
    public let code: String
    public let message: String

    public init(message: String) {
        self.code = "mfa_required"
        self.message = message
    }
}

/// A 4xx with a structured envelope `{code, message, params?}` — the apps key
/// off `code` for localized rendering and use `params` to interpolate
/// placeholders. `message` is the server's English fallback.
public struct MerchantValidationError: Error, Sendable, Equatable {
    public let code: String
    public let params: [String]
    public let message: String

    public init(code: String, params: [String], message: String) {
        self.code = code
        self.params = params
        self.message = message
    }
}

internal enum ErrorMapping {
    static func fromEnvelope(httpStatus: Int, body: Data, retryAfter: Int?) -> Error {
        var code = "hub.unknown"
        var message = "HTTP \(httpStatus)"
        var details: [String: Any] = [:]
        var requestId: String? = nil
        var params: [String]? = nil

        if !body.isEmpty,
           let parsed = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            // Two envelope shapes coexist: the legacy `{error: {...}}` (API-key
            // client / `/v1`) and the merchant-portal `{code, message, params?}`
            // emitted by `/merchant/*`. Try the legacy shape first, fall through
            // to the flat one — same fields, just at the top level.
            if let err = parsed["error"] as? [String: Any] {
                code = err["code"] as? String ?? code
                message = err["message"] as? String ?? message
                requestId = err["request_id"] as? String
                details = err["details"] as? [String: Any] ?? [:]
                params = err["params"] as? [String]
            } else {
                code = parsed["code"] as? String ?? code
                message = parsed["message"] as? String ?? message
                requestId = parsed["request_id"] as? String
                params = parsed["params"] as? [String]
            }
        }

        // 1.2.0 typed-error mapping. `mfa_required` is checked first because
        // it shares the 401 status with `bearer_expired` but must NOT trigger
        // the session-drop path; it's a soft "step-up auth" signal. The
        // server emits both the bare `mfa_required` and the namespaced
        // `hub.merchant.mfa_required` — handle both, matching the Kotlin SDK.
        if httpStatus == 401, code == "mfa_required" || code == "hub.merchant.mfa_required" {
            return MfaRequiredError(message: message)
        }
        // A 4xx body that carried a `params` array, or a `merchant.*`-style
        // catalogue code, surfaces as MerchantValidationError so apps can
        // localise it via the catalogue. Mirrors Kotlin's rule.
        if httpStatus >= 400 && httpStatus < 500,
           (params?.isEmpty == false)
             || code.hasPrefix("merchant.")
             || code.hasPrefix("hub.merchant.") {
            return MerchantValidationError(code: code, params: params ?? [], message: message)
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
        return PayhubError.api(kind: kind, code: code, httpStatus: httpStatus, message: message, details: details, requestId: requestId)
    }
}
