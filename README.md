# PayHub Swift SDK

Official PayHub SDK for iOS, macOS, watchOS and tvOS. Async/await,
discriminated `NextAction`, typed `PayhubError`, and an opt-in `PayhubUI`
target with SwiftUI views for each next-action variant (OTP entry,
Safari redirect, QR display, Moamalat lightbox).

## Install (Swift Package Manager)

```swift
dependencies: [
    .package(url: "https://github.com/safwatech/payhub", from: "1.0.0"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "Payhub",   package: "payhub"),
        .product(name: "PayhubUI", package: "payhub"), // optional SwiftUI helpers
    ]),
]
```

## Quickstart — Sadad OTP

```swift
import Payhub

let client = try PayhubClient(apiKey: ProcessInfo.processInfo.environment["PAYHUB_API_KEY"]!)

let payment = try await client.payments.create(
    CreatePaymentRequest(
        psp: "sadad",
        merchantOrderRef: "ord-42",
        amountMinor: 4500,
        currency: "LYD",
        customer: ["msisdn": "218910000001", "birth_year": 1990]
    )
)

switch payment.nextAction {
case .otpRequired(_, let masked, _):
    print("Sadad sent OTP to \(masked)")
case .redirect(let url, _, _, _):
    UIApplication.shared.open(URL(string: url)!)
case .qr(_, let payload, _):
    showQR(payload)
case .lightbox(let params, _):
    presentLightbox(params)
case .none:
    print("Already final state")
}

let confirmed = try await client.payments.confirmOTP(paymentId: payment.id, code: "111111")
```

## SwiftUI integration

```swift
import SwiftUI
import Payhub
import PayhubUI

struct CheckoutView: View {
    @State var payment: Payment

    var body: some View {
        PaymentActionView(
            payment: payment,
            onConfirmOTP: { code in
                Task {
                    payment = try await client.payments.confirmOTP(paymentId: payment.id, code: code)
                }
            },
            onCancel: { ... }
        )
    }
}
```

`PaymentActionView` chooses the right view per `NextAction` variant:

- `OTPEntryView` — text field with `.oneTimeCode` content type, masked
  destination shown above.
- `SafariView` (iOS) — `SFSafariViewController` for redirect flows.
- `QRDisplayView` — generates a QR image with `CIFilter.qrCodeGenerator`.
- `LightboxWebView` — wraps `WKWebView`, posts a hidden form with the
  Moamalat lightbox params and includes the lightbox JS.

## Webhook verification (Vapor)

The single most important rule: **verify the raw request body bytes**.
Re-encoding through `Codable` will corrupt the signature.

```swift
import Vapor
import Payhub

app.post("webhooks", "payhub") { req async throws -> HTTPStatus in
    let body = req.body.data?.getData(at: 0, length: req.body.data?.readableBytes ?? 0) ?? Data()
    let header = req.headers["Hub-Signature"].first ?? ""
    let secret = Environment.get("PAYHUB_WEBHOOK_SECRET")!

    do {
        let ev = try WebhookEvent.verify(
            secret: Data(secret.utf8), body: body, header: header)
        // ev.type ∈ "payment.succeeded" | "payment.failed" | "payment.expired" | "payment.refunded"
        return .ok
    } catch let PayhubError.webhookSignature(failure) {
        req.logger.warning("rejected webhook: \(failure)")
        return .badRequest
    }
}
```

## Errors

`PayhubError` is the single error enum:

- `.api(kind, code, httpStatus, message, details, requestId)` — server returned non-2xx.
  `kind` is `.authentication`, `.permission`, `.notFound`, `.validation`,
  `.idempotencyConflict`, `.rateLimited(retryAfter:)`, `.gateway`, `.server`, or `.other`.
- `.transport(kind, message)` — `kind` is `.timeout`, `.connection`, or `.decode`.
- `.webhookSignature(failure)` — `failure` is `.malformedHeader`,
  `.timestampOutOfTolerance(skewSeconds:)`, or `.invalidSignature`.
- `.invalidArgument(message)` — caller programming error.

## License

MIT — see `LICENSE`.
