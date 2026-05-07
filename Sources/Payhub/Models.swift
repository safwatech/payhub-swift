// Public DTOs. JSON keys map snake_case via custom CodingKeys so the Swift
// surface stays idiomatic camelCase.

import Foundation

public enum PayhubPSP: String, Sendable {
    case sadad, moamalat, mobicash, tlync, adfali
}

public struct CreatePaymentRequest: Encodable, Sendable {
    public var psp: String
    public var merchantOrderRef: String
    public var amountMinor: Int64
    public var currency: String?
    public var customer: [String: AnyEncodable]?
    public var returnUrls: [String: String]?
    public var metadata: [String: AnyEncodable]?
    public var hostedCheckout: Bool?

    public init(psp: String,
                merchantOrderRef: String,
                amountMinor: Int64,
                currency: String? = nil,
                customer: [String: AnyEncodable]? = nil,
                returnUrls: [String: String]? = nil,
                metadata: [String: AnyEncodable]? = nil,
                hostedCheckout: Bool? = nil) {
        self.psp = psp
        self.merchantOrderRef = merchantOrderRef
        self.amountMinor = amountMinor
        self.currency = currency
        self.customer = customer
        self.returnUrls = returnUrls
        self.metadata = metadata
        self.hostedCheckout = hostedCheckout
    }

    enum CodingKeys: String, CodingKey {
        case psp
        case merchantOrderRef = "merchant_order_ref"
        case amountMinor = "amount_minor"
        case currency
        case customer
        case returnUrls = "return_urls"
        case metadata
        case hostedCheckout = "hosted_checkout"
    }
}

public struct RefundRequest: Encodable, Sendable {
    public var amountMinor: Int64?
    public var reason: String?

    public init(amountMinor: Int64? = nil, reason: String? = nil) {
        self.amountMinor = amountMinor
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey {
        case amountMinor = "amount_minor"
        case reason
    }
}

/// Payment row. The sum-typed `nextAction` is decoded separately because
/// JSONDecoder cannot model a discriminated union with arbitrary key shapes.
public struct Payment: Sendable {
    public let id: String
    public let status: String
    public let psp: String
    public let pspRef: String?
    public let nextAction: NextAction?
    public let amountMinor: Int64
    public let currency: String
    public let merchantOrderRef: String
    public let hostedCheckoutUrl: String?

    public init(id: String,
                status: String,
                psp: String,
                pspRef: String?,
                nextAction: NextAction?,
                amountMinor: Int64,
                currency: String,
                merchantOrderRef: String,
                hostedCheckoutUrl: String?) {
        self.id = id
        self.status = status
        self.psp = psp
        self.pspRef = pspRef
        self.nextAction = nextAction
        self.amountMinor = amountMinor
        self.currency = currency
        self.merchantOrderRef = merchantOrderRef
        self.hostedCheckoutUrl = hostedCheckoutUrl
    }

    /// Decode from the server's JSON object form.
    public static func fromJSON(_ raw: [String: Any]) throws -> Payment {
        return Payment(
            id: raw["id"] as? String ?? "",
            status: raw["status"] as? String ?? "",
            psp: raw["psp"] as? String ?? "",
            pspRef: raw["psp_ref"] as? String,
            nextAction: try NextAction.fromJSON(raw["next_action"]),
            amountMinor: (raw["amount_minor"] as? NSNumber)?.int64Value ?? 0,
            currency: raw["currency"] as? String ?? "",
            merchantOrderRef: raw["merchant_order_ref"] as? String ?? "",
            hostedCheckoutUrl: raw["hosted_checkout_url"] as? String
        )
    }
}

public typealias Refund = Payment

public struct Health: Decodable, Sendable {
    public let status: String
    public let psps: [String]
}

/// Lightweight type-erased Encodable wrapper so callers can pass mixed JSON
/// values in `customer`/`metadata` without the SDK pulling a third-party
/// AnyCodable dependency.
public struct AnyEncodable: Encodable, Sendable {
    private let _encode: @Sendable (Encoder) throws -> Void

    public init<T: Encodable & Sendable>(_ value: T) {
        self._encode = { encoder in try value.encode(to: encoder) }
    }

    public func encode(to encoder: Encoder) throws { try _encode(encoder) }
}

extension AnyEncodable: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self.init(value) }
}

extension AnyEncodable: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int) { self.init(value) }
}

extension AnyEncodable: ExpressibleByBooleanLiteral {
    public init(booleanLiteral value: Bool) { self.init(value) }
}
