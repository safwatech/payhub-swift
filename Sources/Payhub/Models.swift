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

// MARK: - 1.2.0 typed models (merchant client)
//
// These types match the server's `/merchant/*` JSON envelopes 1:1 and back
// the namespaces added in 1.2.0 (payments / settlements / devices / account /
// mfa / org / sub-merchants). They coexist with the 1.1.0 row-shaped types
// (`PaymentRow`, `PaymentDetail`, `SettlementFile`, `SettlementRow`,
// `DeviceInfo`) so existing callers compile; the new namespace methods return
// these typed forms exclusively.

public struct PaymentEventView: Codable, Hashable, Sendable {
    public let id: String
    public let kind: String
    public let occurredAt: String

    public init(id: String, kind: String, occurredAt: String) {
        self.id = id
        self.kind = kind
        self.occurredAt = occurredAt
    }

    enum CodingKeys: String, CodingKey {
        case id, kind
        case occurredAt = "occurred_at"
    }
}

public struct PaymentView: Codable, Hashable, Sendable {
    public let id: String
    public let merchantOrderRef: String
    public let status: String
    public let amountMinor: Int64
    public let currency: String
    public let psp: String?
    public let pspRef: String?
    public let createdAt: String
    public let updatedAt: String?
    public let subMerchantId: String?
    public let description: String?
    public let customerMsisdnHint: String?
    public let events: [PaymentEventView]

    public init(
        id: String,
        merchantOrderRef: String,
        status: String,
        amountMinor: Int64,
        currency: String,
        psp: String? = nil,
        pspRef: String? = nil,
        createdAt: String,
        updatedAt: String? = nil,
        subMerchantId: String? = nil,
        description: String? = nil,
        customerMsisdnHint: String? = nil,
        events: [PaymentEventView] = []
    ) {
        self.id = id
        self.merchantOrderRef = merchantOrderRef
        self.status = status
        self.amountMinor = amountMinor
        self.currency = currency
        self.psp = psp
        self.pspRef = pspRef
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.subMerchantId = subMerchantId
        self.description = description
        self.customerMsisdnHint = customerMsisdnHint
        self.events = events
    }

    enum CodingKeys: String, CodingKey {
        case id, status, currency, psp, description, events
        case merchantOrderRef = "merchant_order_ref"
        case amountMinor = "amount_minor"
        case pspRef = "psp_ref"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case subMerchantId = "sub_merchant_id"
        case customerMsisdnHint = "customer_msisdn_hint"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        merchantOrderRef = try c.decode(String.self, forKey: .merchantOrderRef)
        status = try c.decode(String.self, forKey: .status)
        amountMinor = try c.decode(Int64.self, forKey: .amountMinor)
        currency = try c.decode(String.self, forKey: .currency)
        psp = try c.decodeIfPresent(String.self, forKey: .psp)
        pspRef = try c.decodeIfPresent(String.self, forKey: .pspRef)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
        subMerchantId = try c.decodeIfPresent(String.self, forKey: .subMerchantId)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        customerMsisdnHint = try c.decodeIfPresent(String.self, forKey: .customerMsisdnHint)
        events = (try? c.decodeIfPresent([PaymentEventView].self, forKey: .events)) ?? []
    }
}

public struct PaymentList: Codable, Hashable, Sendable {
    public let items: [PaymentView]
    public let cursor: String?

    public init(items: [PaymentView], cursor: String? = nil) {
        self.items = items
        self.cursor = cursor
    }
}

public struct SettlementRowOut: Codable, Hashable, Sendable {
    public let id: String
    public let paymentId: String?
    public let merchantOrderRef: String?
    public let pspRef: String?
    public let amountMinor: Int64
    public let currency: String
    public let status: String
    public let settledAt: String?

    public init(
        id: String,
        paymentId: String? = nil,
        merchantOrderRef: String? = nil,
        pspRef: String? = nil,
        amountMinor: Int64,
        currency: String,
        status: String,
        settledAt: String? = nil
    ) {
        self.id = id
        self.paymentId = paymentId
        self.merchantOrderRef = merchantOrderRef
        self.pspRef = pspRef
        self.amountMinor = amountMinor
        self.currency = currency
        self.status = status
        self.settledAt = settledAt
    }

    enum CodingKeys: String, CodingKey {
        case id, currency, status
        case paymentId = "payment_id"
        case merchantOrderRef = "merchant_order_ref"
        case pspRef = "psp_ref"
        case amountMinor = "amount_minor"
        case settledAt = "settled_at"
    }
}

public struct Settlement: Codable, Hashable, Sendable {
    public let id: String
    public let psp: String
    public let subMerchantId: String?
    public let period: String
    public let createdAt: String
    public let rowCount: Int
    public let totalMinor: Int64
    public let currency: String
    public let status: String

    public init(
        id: String,
        psp: String,
        subMerchantId: String? = nil,
        period: String,
        createdAt: String,
        rowCount: Int,
        totalMinor: Int64,
        currency: String,
        status: String
    ) {
        self.id = id
        self.psp = psp
        self.subMerchantId = subMerchantId
        self.period = period
        self.createdAt = createdAt
        self.rowCount = rowCount
        self.totalMinor = totalMinor
        self.currency = currency
        self.status = status
    }

    enum CodingKeys: String, CodingKey {
        case id, psp, period, currency, status
        case subMerchantId = "sub_merchant_id"
        case createdAt = "created_at"
        case rowCount = "row_count"
        case totalMinor = "total_minor"
    }
}

public struct SettlementList: Codable, Hashable, Sendable {
    public let items: [Settlement]
    public let cursor: String?

    public init(items: [Settlement], cursor: String? = nil) {
        self.items = items
        self.cursor = cursor
    }
}

public struct SettlementRows: Codable, Hashable, Sendable {
    public let items: [SettlementRowOut]
    public let cursor: String?

    public init(items: [SettlementRowOut], cursor: String? = nil) {
        self.items = items
        self.cursor = cursor
    }
}

public enum DevicePlatform: String, Codable, Hashable, Sendable {
    case web
    case android
    case ios
}

/// A single registered push device for the signed-in merchant user. Mirrors
/// the server's `DeviceOut` (`app/api/merchant/devices.py`) and Kotlin's
/// `DeviceInfo` 1:1 — the server intentionally does NOT return the raw
/// FCM/APNs/Web-Push token in the response (it's set-only on register), so
/// neither do we.
public struct DeviceInfo: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let platform: DevicePlatform
    public let createdAt: String
    public let lastSeenAt: String

    public init(
        id: String,
        platform: DevicePlatform,
        createdAt: String,
        lastSeenAt: String
    ) {
        self.id = id
        self.platform = platform
        self.createdAt = createdAt
        self.lastSeenAt = lastSeenAt
    }

    enum CodingKeys: String, CodingKey {
        case id, platform
        case createdAt = "created_at"
        case lastSeenAt = "last_seen_at"
    }
}

/// TOTP enrolment payload — the secret + otpauth URI you'd hand to an
/// authenticator app. Mirrors the server's `EnrolOut` and Kotlin's `MfaEnrol`.
public struct MfaEnrol: Codable, Hashable, Sendable {
    public let secret: String
    public let otpauthUri: String
    public let issuer: String
    public let account: String

    public init(secret: String, otpauthUri: String, issuer: String = "", account: String = "") {
        self.secret = secret
        self.otpauthUri = otpauthUri
        self.issuer = issuer
        self.account = account
    }

    enum CodingKeys: String, CodingKey {
        case secret, issuer, account
        case otpauthUri = "otpauth_uri"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        secret = try c.decode(String.self, forKey: .secret)
        otpauthUri = try c.decode(String.self, forKey: .otpauthUri)
        issuer = (try? c.decodeIfPresent(String.self, forKey: .issuer)) ?? ""
        account = (try? c.decodeIfPresent(String.self, forKey: .account)) ?? ""
    }
}

/// Merchant organisation profile. Mirrors the server's `OrgOut`
/// (`app/api/merchant/org.py`) and Kotlin's `OrgInfo` 1:1.
public struct OrgInfo: Codable, Hashable, Sendable {
    public let id: String
    public let code: String
    public let name: String
    public let type: String
    public let status: String
    public let createdAt: String
    public let legalName: String?
    public let taxNumber: String?
    public let commercialRegisterNo: String?
    public let billingEmail: String?
    public let supportEmail: String?
    public let phone: String?
    public let website: String?
    public let addressLine1: String?
    public let addressLine2: String?
    public let city: String?
    public let country: String?
    public let logoUrl: String?

    public init(
        id: String,
        code: String,
        name: String,
        type: String = "company",
        status: String = "",
        createdAt: String = "",
        legalName: String? = nil,
        taxNumber: String? = nil,
        commercialRegisterNo: String? = nil,
        billingEmail: String? = nil,
        supportEmail: String? = nil,
        phone: String? = nil,
        website: String? = nil,
        addressLine1: String? = nil,
        addressLine2: String? = nil,
        city: String? = nil,
        country: String? = nil,
        logoUrl: String? = nil
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.type = type
        self.status = status
        self.createdAt = createdAt
        self.legalName = legalName
        self.taxNumber = taxNumber
        self.commercialRegisterNo = commercialRegisterNo
        self.billingEmail = billingEmail
        self.supportEmail = supportEmail
        self.phone = phone
        self.website = website
        self.addressLine1 = addressLine1
        self.addressLine2 = addressLine2
        self.city = city
        self.country = country
        self.logoUrl = logoUrl
    }

    enum CodingKeys: String, CodingKey {
        case id, code, name, type, status, phone, website, city, country
        case createdAt = "created_at"
        case legalName = "legal_name"
        case taxNumber = "tax_number"
        case commercialRegisterNo = "commercial_register_no"
        case billingEmail = "billing_email"
        case supportEmail = "support_email"
        case addressLine1 = "address_line_1"
        case addressLine2 = "address_line_2"
        case logoUrl = "logo_url"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        code = try c.decode(String.self, forKey: .code)
        name = try c.decode(String.self, forKey: .name)
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? "company"
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        legalName = try c.decodeIfPresent(String.self, forKey: .legalName)
        taxNumber = try c.decodeIfPresent(String.self, forKey: .taxNumber)
        commercialRegisterNo = try c.decodeIfPresent(String.self, forKey: .commercialRegisterNo)
        billingEmail = try c.decodeIfPresent(String.self, forKey: .billingEmail)
        supportEmail = try c.decodeIfPresent(String.self, forKey: .supportEmail)
        phone = try c.decodeIfPresent(String.self, forKey: .phone)
        website = try c.decodeIfPresent(String.self, forKey: .website)
        addressLine1 = try c.decodeIfPresent(String.self, forKey: .addressLine1)
        addressLine2 = try c.decodeIfPresent(String.self, forKey: .addressLine2)
        city = try c.decodeIfPresent(String.self, forKey: .city)
        country = try c.decodeIfPresent(String.self, forKey: .country)
        logoUrl = try c.decodeIfPresent(String.self, forKey: .logoUrl)
    }
}

/// PATCH body for `/merchant/org`. Uses `encodeIfPresent` so `nil` fields are
/// omitted from the wire (the server treats "missing key" == unchanged; the
/// caller passes `""` to clear a field — server coerces `""` → null). Mirrors
/// Kotlin's `OrgPatch` 1:1.
public struct OrgPatch: Encodable, Sendable {
    public var name: String?
    public var type: String?
    public var legalName: String?
    public var taxNumber: String?
    public var commercialRegisterNo: String?
    public var billingEmail: String?
    public var supportEmail: String?
    public var phone: String?
    public var website: String?
    public var addressLine1: String?
    public var addressLine2: String?
    public var city: String?
    public var country: String?
    public var logoUrl: String?

    public init(
        name: String? = nil,
        type: String? = nil,
        legalName: String? = nil,
        taxNumber: String? = nil,
        commercialRegisterNo: String? = nil,
        billingEmail: String? = nil,
        supportEmail: String? = nil,
        phone: String? = nil,
        website: String? = nil,
        addressLine1: String? = nil,
        addressLine2: String? = nil,
        city: String? = nil,
        country: String? = nil,
        logoUrl: String? = nil
    ) {
        self.name = name
        self.type = type
        self.legalName = legalName
        self.taxNumber = taxNumber
        self.commercialRegisterNo = commercialRegisterNo
        self.billingEmail = billingEmail
        self.supportEmail = supportEmail
        self.phone = phone
        self.website = website
        self.addressLine1 = addressLine1
        self.addressLine2 = addressLine2
        self.city = city
        self.country = country
        self.logoUrl = logoUrl
    }

    enum CodingKeys: String, CodingKey {
        case name, type, phone, website, city, country
        case legalName = "legal_name"
        case taxNumber = "tax_number"
        case commercialRegisterNo = "commercial_register_no"
        case billingEmail = "billing_email"
        case supportEmail = "support_email"
        case addressLine1 = "address_line_1"
        case addressLine2 = "address_line_2"
        case logoUrl = "logo_url"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(type, forKey: .type)
        try c.encodeIfPresent(legalName, forKey: .legalName)
        try c.encodeIfPresent(taxNumber, forKey: .taxNumber)
        try c.encodeIfPresent(commercialRegisterNo, forKey: .commercialRegisterNo)
        try c.encodeIfPresent(billingEmail, forKey: .billingEmail)
        try c.encodeIfPresent(supportEmail, forKey: .supportEmail)
        try c.encodeIfPresent(phone, forKey: .phone)
        try c.encodeIfPresent(website, forKey: .website)
        try c.encodeIfPresent(addressLine1, forKey: .addressLine1)
        try c.encodeIfPresent(addressLine2, forKey: .addressLine2)
        try c.encodeIfPresent(city, forKey: .city)
        try c.encodeIfPresent(country, forKey: .country)
        try c.encodeIfPresent(logoUrl, forKey: .logoUrl)
    }
}

/// PATCH body for `/merchant/auth/me`. Only non-nil fields ride the wire (the
/// server treats omitted == unchanged). A mobile or email change clears the
/// matching `_verified_at` flag — the user must re-verify. Mirrors Kotlin's
/// `ProfilePatch`.
public struct ProfilePatch: Encodable, Sendable {
    public var fullName: String?
    public var phone: String?
    public var mobile: String?
    public var email: String?
    public var preferredLang: String?

    public init(
        fullName: String? = nil,
        phone: String? = nil,
        mobile: String? = nil,
        email: String? = nil,
        preferredLang: String? = nil
    ) {
        self.fullName = fullName
        self.phone = phone
        self.mobile = mobile
        self.email = email
        self.preferredLang = preferredLang
    }

    enum CodingKeys: String, CodingKey {
        case phone, mobile, email
        case fullName = "full_name"
        case preferredLang = "preferred_lang"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(fullName, forKey: .fullName)
        try c.encodeIfPresent(phone, forKey: .phone)
        try c.encodeIfPresent(mobile, forKey: .mobile)
        try c.encodeIfPresent(email, forKey: .email)
        try c.encodeIfPresent(preferredLang, forKey: .preferredLang)
    }
}

/// One sub-merchant under a parent. Mirrors the server's `SubMerchantOut`
/// (`app/api/merchant/sub_merchants.py`) and Kotlin's `SubMerchant` 1:1.
public struct SubMerchant: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let merchantId: String
    public let code: String
    public let codePrefix: String
    public let name: String
    public let status: String
    public let externalRef: String?
    public let createdAt: String
    public let updatedAt: String
    public let paymentsCount: Int

    public init(
        id: String,
        merchantId: String = "",
        code: String,
        codePrefix: String,
        name: String,
        status: String,
        externalRef: String? = nil,
        createdAt: String = "",
        updatedAt: String = "",
        paymentsCount: Int = 0
    ) {
        self.id = id
        self.merchantId = merchantId
        self.code = code
        self.codePrefix = codePrefix
        self.name = name
        self.status = status
        self.externalRef = externalRef
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.paymentsCount = paymentsCount
    }

    enum CodingKeys: String, CodingKey {
        case id, code, name, status
        case merchantId = "merchant_id"
        case codePrefix = "code_prefix"
        case externalRef = "external_ref"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case paymentsCount = "payments_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        merchantId = (try? c.decodeIfPresent(String.self, forKey: .merchantId)) ?? ""
        code = try c.decode(String.self, forKey: .code)
        codePrefix = try c.decode(String.self, forKey: .codePrefix)
        name = try c.decode(String.self, forKey: .name)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "active"
        externalRef = try c.decodeIfPresent(String.self, forKey: .externalRef)
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        updatedAt = (try? c.decodeIfPresent(String.self, forKey: .updatedAt)) ?? ""
        paymentsCount = (try? c.decodeIfPresent(Int.self, forKey: .paymentsCount)) ?? 0
    }
}

/// POST `/merchant/sub-merchants` body. Mirrors the server's `SubMerchantCreate`
/// and Kotlin's `SubMerchantCreate` 1:1.
public struct SubMerchantCreate: Codable, Hashable, Sendable {
    public var code: String
    public var codePrefix: String
    public var name: String
    public var status: String
    public var externalRef: String?

    public init(
        code: String,
        codePrefix: String,
        name: String,
        status: String = "active",
        externalRef: String? = nil
    ) {
        self.code = code
        self.codePrefix = codePrefix
        self.name = name
        self.status = status
        self.externalRef = externalRef
    }

    enum CodingKeys: String, CodingKey {
        case code, name, status
        case codePrefix = "code_prefix"
        case externalRef = "external_ref"
    }
}

/// PATCH body for `/merchant/sub-merchants/{id}` — only non-nil fields ride
/// the wire. Re-enabling a disabled sub is `SubMerchantPatch(status: "active")`.
/// Mirrors Kotlin's `SubMerchantPatch`.
public struct SubMerchantPatch: Encodable, Sendable {
    public var name: String?
    public var status: String?
    public var externalRef: String?

    public init(name: String? = nil, status: String? = nil, externalRef: String? = nil) {
        self.name = name
        self.status = status
        self.externalRef = externalRef
    }

    enum CodingKeys: String, CodingKey {
        case name, status
        case externalRef = "external_ref"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encodeIfPresent(externalRef, forKey: .externalRef)
    }
}

/// One sub-merchant user / cashier. Mirrors the server's `SubUserOut` and
/// Kotlin's `SubUser` 1:1.
public struct SubUser: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let subMerchantId: String
    public let username: String
    public let role: String
    public let status: String
    public let fullName: String
    public let email: String?
    public let mobile: String?
    public let phone: String?
    public let mfaEnabled: Bool
    public let lastLoginAt: String?
    public let createdAt: String

    public init(
        id: String,
        subMerchantId: String = "",
        username: String,
        role: String,
        status: String,
        fullName: String = "",
        email: String? = nil,
        mobile: String? = nil,
        phone: String? = nil,
        mfaEnabled: Bool = false,
        lastLoginAt: String? = nil,
        createdAt: String = ""
    ) {
        self.id = id
        self.subMerchantId = subMerchantId
        self.username = username
        self.role = role
        self.status = status
        self.fullName = fullName
        self.email = email
        self.mobile = mobile
        self.phone = phone
        self.mfaEnabled = mfaEnabled
        self.lastLoginAt = lastLoginAt
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, username, role, status, email, mobile, phone
        case subMerchantId = "sub_merchant_id"
        case fullName = "full_name"
        case mfaEnabled = "mfa_enabled"
        case lastLoginAt = "last_login_at"
        case createdAt = "created_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        subMerchantId = (try? c.decodeIfPresent(String.self, forKey: .subMerchantId)) ?? ""
        username = try c.decode(String.self, forKey: .username)
        role = try c.decode(String.self, forKey: .role)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "active"
        fullName = (try? c.decodeIfPresent(String.self, forKey: .fullName)) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email)
        mobile = try c.decodeIfPresent(String.self, forKey: .mobile)
        phone = try c.decodeIfPresent(String.self, forKey: .phone)
        mfaEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .mfaEnabled)) ?? false
        lastLoginAt = try c.decodeIfPresent(String.self, forKey: .lastLoginAt)
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
    }
}

/// POST `/merchant/sub-merchants/{sid}/users` body. Mirrors the server's
/// `SubUserCreate` and Kotlin's `SubUserCreate` 1:1.
public struct SubUserCreate: Codable, Hashable, Sendable {
    public var username: String
    public var fullName: String
    public var email: String?
    public var mobile: String?
    public var phone: String?
    public var role: String

    public init(
        username: String,
        fullName: String,
        email: String? = nil,
        mobile: String? = nil,
        phone: String? = nil,
        role: String = "sub_operator"
    ) {
        self.username = username
        self.fullName = fullName
        self.email = email
        self.mobile = mobile
        self.phone = phone
        self.role = role
    }

    enum CodingKeys: String, CodingKey {
        case username, email, mobile, phone, role
        case fullName = "full_name"
    }
}

/// POST `/merchant/sub-merchants/{sid}/users` response — a `SubUser` plus the
/// freshly-minted invite link. Mirrors the server's `SubUserCreated` and
/// Kotlin's `SubUserCreated` 1:1.
public struct SubUserCreated: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let subMerchantId: String
    public let username: String
    public let role: String
    public let status: String
    public let fullName: String
    public let email: String?
    public let mobile: String?
    public let phone: String?
    public let mfaEnabled: Bool
    public let lastLoginAt: String?
    public let createdAt: String
    public let inviteUrl: String
    public let inviteSentToChannel: String?
    public let inviteExpiresAt: String

    public init(
        id: String,
        subMerchantId: String = "",
        username: String,
        role: String,
        status: String,
        fullName: String = "",
        email: String? = nil,
        mobile: String? = nil,
        phone: String? = nil,
        mfaEnabled: Bool = false,
        lastLoginAt: String? = nil,
        createdAt: String = "",
        inviteUrl: String,
        inviteSentToChannel: String? = nil,
        inviteExpiresAt: String = ""
    ) {
        self.id = id
        self.subMerchantId = subMerchantId
        self.username = username
        self.role = role
        self.status = status
        self.fullName = fullName
        self.email = email
        self.mobile = mobile
        self.phone = phone
        self.mfaEnabled = mfaEnabled
        self.lastLoginAt = lastLoginAt
        self.createdAt = createdAt
        self.inviteUrl = inviteUrl
        self.inviteSentToChannel = inviteSentToChannel
        self.inviteExpiresAt = inviteExpiresAt
    }

    enum CodingKeys: String, CodingKey {
        case id, username, role, status, email, mobile, phone
        case subMerchantId = "sub_merchant_id"
        case fullName = "full_name"
        case mfaEnabled = "mfa_enabled"
        case lastLoginAt = "last_login_at"
        case createdAt = "created_at"
        case inviteUrl = "invite_url"
        case inviteSentToChannel = "invite_sent_to_channel"
        case inviteExpiresAt = "invite_expires_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        subMerchantId = (try? c.decodeIfPresent(String.self, forKey: .subMerchantId)) ?? ""
        username = try c.decode(String.self, forKey: .username)
        role = try c.decode(String.self, forKey: .role)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "active"
        fullName = (try? c.decodeIfPresent(String.self, forKey: .fullName)) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email)
        mobile = try c.decodeIfPresent(String.self, forKey: .mobile)
        phone = try c.decodeIfPresent(String.self, forKey: .phone)
        mfaEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .mfaEnabled)) ?? false
        lastLoginAt = try c.decodeIfPresent(String.self, forKey: .lastLoginAt)
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        inviteUrl = try c.decode(String.self, forKey: .inviteUrl)
        inviteSentToChannel = try c.decodeIfPresent(String.self, forKey: .inviteSentToChannel)
        inviteExpiresAt = (try? c.decodeIfPresent(String.self, forKey: .inviteExpiresAt)) ?? ""
    }
}

/// PATCH `/merchant/sub-merchants/{sid}/users/{uid}` body — only non-nil
/// fields ride the wire. Re-enabling a disabled sub-user is
/// `SubUserPatch(status: "active")`. Mirrors Kotlin's `SubUserPatch`.
public struct SubUserPatch: Encodable, Sendable {
    public var fullName: String?
    public var email: String?
    public var mobile: String?
    public var phone: String?
    public var role: String?
    public var status: String?

    public init(
        fullName: String? = nil,
        email: String? = nil,
        mobile: String? = nil,
        phone: String? = nil,
        role: String? = nil,
        status: String? = nil
    ) {
        self.fullName = fullName
        self.email = email
        self.mobile = mobile
        self.phone = phone
        self.role = role
        self.status = status
    }

    enum CodingKeys: String, CodingKey {
        case email, mobile, phone, role, status
        case fullName = "full_name"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(fullName, forKey: .fullName)
        try c.encodeIfPresent(email, forKey: .email)
        try c.encodeIfPresent(mobile, forKey: .mobile)
        try c.encodeIfPresent(phone, forKey: .phone)
        try c.encodeIfPresent(role, forKey: .role)
        try c.encodeIfPresent(status, forKey: .status)
    }
}

/// POST `/merchant/sub-merchants/{sid}/users/{uid}/reissue-invite` response.
/// Mirrors Kotlin's `ReissueInvite`.
public struct ReissueInvite: Codable, Hashable, Sendable {
    public let sentToChannel: String?
    public let inviteUrl: String
    public let expiresAt: String

    public init(sentToChannel: String? = nil, inviteUrl: String, expiresAt: String = "") {
        self.sentToChannel = sentToChannel
        self.inviteUrl = inviteUrl
        self.expiresAt = expiresAt
    }

    enum CodingKeys: String, CodingKey {
        case sentToChannel = "sent_to_channel"
        case inviteUrl = "invite_url"
        case expiresAt = "expires_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sentToChannel = try c.decodeIfPresent(String.self, forKey: .sentToChannel)
        inviteUrl = try c.decode(String.self, forKey: .inviteUrl)
        expiresAt = (try? c.decodeIfPresent(String.self, forKey: .expiresAt)) ?? ""
    }
}

/// A sub-merchant API key, masked (no plaintext secret). Mirrors the server's
/// `ApiKeyOut` and Kotlin's `MerchantApiKey` 1:1.
public struct MerchantApiKey: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let keyId: String
    public let scopes: [String]
    public let status: String
    public let allowedIps: [String]
    public let rateLimitTier: String
    public let lastUsedAt: String?
    public let createdAt: String
    public let subMerchantId: String?

    public init(
        id: String,
        keyId: String,
        scopes: [String] = [],
        status: String,
        allowedIps: [String] = [],
        rateLimitTier: String = "standard",
        lastUsedAt: String? = nil,
        createdAt: String,
        subMerchantId: String? = nil
    ) {
        self.id = id
        self.keyId = keyId
        self.scopes = scopes
        self.status = status
        self.allowedIps = allowedIps
        self.rateLimitTier = rateLimitTier
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
        self.subMerchantId = subMerchantId
    }

    enum CodingKeys: String, CodingKey {
        case id, scopes, status
        case keyId = "key_id"
        case allowedIps = "allowed_ips"
        case rateLimitTier = "rate_limit_tier"
        case lastUsedAt = "last_used_at"
        case createdAt = "created_at"
        case subMerchantId = "sub_merchant_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        keyId = try c.decode(String.self, forKey: .keyId)
        scopes = (try? c.decodeIfPresent([String].self, forKey: .scopes)) ?? []
        status = try c.decode(String.self, forKey: .status)
        allowedIps = (try? c.decodeIfPresent([String].self, forKey: .allowedIps)) ?? []
        rateLimitTier = (try? c.decodeIfPresent(String.self, forKey: .rateLimitTier)) ?? "standard"
        lastUsedAt = try c.decodeIfPresent(String.self, forKey: .lastUsedAt)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        subMerchantId = try c.decodeIfPresent(String.self, forKey: .subMerchantId)
    }
}

/// Result of `POST /merchant/sub-merchants/{sid}/api-keys` — the plaintext
/// secret is returned **once** at creation and must be copied immediately; it
/// is not retrievable later (only an argon2 hash is stored). Wire format:
/// `phk_<key_id>.<secret>`. Mirrors the server's `ApiKeyCreated` and Kotlin's
/// `MerchantApiKeyWithSecret` 1:1 — flat fields, NOT a nested `{api_key, secret}`.
public struct MerchantApiKeyWithSecret: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let keyId: String
    public let scopes: [String]
    public let status: String
    public let allowedIps: [String]
    public let rateLimitTier: String
    public let lastUsedAt: String?
    public let createdAt: String
    public let subMerchantId: String?
    public let secret: String

    public init(
        id: String,
        keyId: String,
        scopes: [String] = [],
        status: String,
        allowedIps: [String] = [],
        rateLimitTier: String = "standard",
        lastUsedAt: String? = nil,
        createdAt: String,
        subMerchantId: String? = nil,
        secret: String
    ) {
        self.id = id
        self.keyId = keyId
        self.scopes = scopes
        self.status = status
        self.allowedIps = allowedIps
        self.rateLimitTier = rateLimitTier
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
        self.subMerchantId = subMerchantId
        self.secret = secret
    }

    enum CodingKeys: String, CodingKey {
        case id, scopes, status, secret
        case keyId = "key_id"
        case allowedIps = "allowed_ips"
        case rateLimitTier = "rate_limit_tier"
        case lastUsedAt = "last_used_at"
        case createdAt = "created_at"
        case subMerchantId = "sub_merchant_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        keyId = try c.decode(String.self, forKey: .keyId)
        scopes = (try? c.decodeIfPresent([String].self, forKey: .scopes)) ?? []
        status = try c.decode(String.self, forKey: .status)
        allowedIps = (try? c.decodeIfPresent([String].self, forKey: .allowedIps)) ?? []
        rateLimitTier = (try? c.decodeIfPresent(String.self, forKey: .rateLimitTier)) ?? "standard"
        lastUsedAt = try c.decodeIfPresent(String.self, forKey: .lastUsedAt)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        subMerchantId = try c.decodeIfPresent(String.self, forKey: .subMerchantId)
        secret = try c.decode(String.self, forKey: .secret)
    }
}

/// Per-sub row inside the parent dashboard's `?group_by=sub` breakdown.
/// Mirrors the server's `SubBreakdownRow` (`app/api/merchant/dashboard.py`)
/// and Kotlin's `SubBreakdownRow` 1:1 — flat `paid_count` + `paid_volume_minor`,
/// NOT the `counts` / `volume` maps from an earlier plan draft.
public struct SubBreakdownRow: Codable, Hashable, Sendable, Identifiable {
    public let subMerchantId: String
    public let code: String
    public let name: String
    public let paidCount: Int
    public let paidVolumeMinor: Int64

    public var id: String { subMerchantId }

    public init(
        subMerchantId: String,
        code: String,
        name: String,
        paidCount: Int = 0,
        paidVolumeMinor: Int64 = 0
    ) {
        self.subMerchantId = subMerchantId
        self.code = code
        self.name = name
        self.paidCount = paidCount
        self.paidVolumeMinor = paidVolumeMinor
    }

    enum CodingKeys: String, CodingKey {
        case code, name
        case subMerchantId = "sub_merchant_id"
        case paidCount = "paid_count"
        case paidVolumeMinor = "paid_volume_minor"
    }
}
