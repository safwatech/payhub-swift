// SwiftUI integration helpers. Optional, opt-in via `import PayhubUI`.
//
// Renders the appropriate UI for each NextAction variant — OTP entry,
// Safari redirect, QR display, or a Moamalat lightbox WebView. Merchants
// who want full control can ignore this module and pattern-match on
// `payment.nextAction` themselves.

#if canImport(SwiftUI)
import SwiftUI
import Payhub

#if canImport(SafariServices) && os(iOS)
import SafariServices
#endif

#if canImport(WebKit)
import WebKit
#endif

#if canImport(CoreImage)
import CoreImage
import CoreImage.CIFilterBuiltins
#endif

@available(iOS 15, macOS 12, *)
public struct PaymentActionView: View {
    public let payment: Payment
    public let onConfirmOTP: (String) -> Void
    public let onCancel: () -> Void

    public init(payment: Payment,
                onConfirmOTP: @escaping (String) -> Void,
                onCancel: @escaping () -> Void) {
        self.payment = payment
        self.onConfirmOTP = onConfirmOTP
        self.onCancel = onCancel
    }

    public var body: some View {
        switch payment.nextAction {
        case .otpRequired(_, let masked, _):
            OTPEntryView(masked: masked, onSubmit: onConfirmOTP, onCancel: onCancel)
        case .redirect(let url, _, _, _):
            #if os(iOS)
            if let u = URL(string: url) {
                SafariView(url: u)
            } else {
                Text("Invalid redirect URL")
            }
            #else
            Link(destination: URL(string: url)!) { Text("Continue to \(url)") }
            #endif
        case .qr(_, let payload, let expires):
            QRDisplayView(payload: payload, expiresAt: expires)
        case .lightbox(let params, let scriptUrl):
            #if canImport(WebKit)
            LightboxWebView(params: params, scriptUrl: scriptUrl)
            #else
            Text("Lightbox unsupported on this platform")
            #endif
        case .none:
            Text("Payment complete — no further action.")
        }
    }
}

@available(iOS 15, macOS 12, *)
public struct OTPEntryView: View {
    let masked: String
    let onSubmit: (String) -> Void
    let onCancel: () -> Void

    @State private var code: String = ""

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Enter the OTP sent to \(masked)").font(.headline)
            TextField("OTP code", text: $code)
                #if os(iOS)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                #endif
            HStack {
                Button("Cancel", action: onCancel)
                Spacer()
                Button("Confirm") { onSubmit(code) }
                    .disabled(code.isEmpty)
            }
        }
        .padding()
    }
}

@available(iOS 15, macOS 12, *)
public struct QRDisplayView: View {
    let payload: String
    let expiresAt: String?

    public var body: some View {
        VStack(spacing: 12) {
            #if canImport(CoreImage)
            if let image = QRDisplayView.makeQR(from: payload) {
                #if canImport(UIKit)
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                #elseif canImport(AppKit)
                Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                #endif
            } else {
                Text(payload).font(.system(.caption, design: .monospaced))
            }
            #else
            Text(payload).font(.system(.caption, design: .monospaced))
            #endif
            if let expiresAt = expiresAt { Text("Expires at \(expiresAt)").font(.caption2) }
        }
        .padding()
    }

    #if canImport(CoreImage)
    #if canImport(UIKit)
    static func makeQR(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        let scale = CGAffineTransform(scaleX: 8, y: 8)
        guard let outputImage = filter.outputImage?.transformed(by: scale),
              let cgImage = context.createCGImage(outputImage, from: outputImage.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
    #elseif canImport(AppKit)
    static func makeQR(from string: String) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        let scale = CGAffineTransform(scaleX: 8, y: 8)
        guard let outputImage = filter.outputImage?.transformed(by: scale),
              let cgImage = context.createCGImage(outputImage, from: outputImage.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: outputImage.extent.width, height: outputImage.extent.height))
    }
    #endif
    #endif
}

#if canImport(SafariServices) && os(iOS)
public struct SafariView: UIViewControllerRepresentable {
    public let url: URL

    public init(url: URL) { self.url = url }

    public func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    public func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
#endif

#if canImport(WebKit)
@available(iOS 15, macOS 12, *)
public struct LightboxWebView: View {
    let params: [String: String]
    let scriptUrl: String?

    public var body: some View {
        WebViewRepresentable(html: Self.renderHTML(params: params, scriptUrl: scriptUrl))
    }

    static func renderHTML(params: [String: String], scriptUrl: String?) -> String {
        let inputs = params.map { (k, v) in
            "<input type=\"hidden\" id=\"\(htmlEscape(k))\" name=\"\(htmlEscape(k))\" value=\"\(htmlEscape(v))\" />"
        }.joined(separator: "\n")
        let src = scriptUrl ?? params["lightbox_js_url"] ?? ""
        return """
        <html><head><meta name="viewport" content="width=device-width, initial-scale=1"></head>
        <body><form id="payhub-moamalat" method="POST">\(inputs)</form>
        <script src="\(htmlEscape(src))"></script></body></html>
        """
    }

    private static func htmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

#if os(iOS)
struct WebViewRepresentable: UIViewRepresentable {
    let html: String
    func makeUIView(context: Context) -> WKWebView { WKWebView() }
    func updateUIView(_ uiView: WKWebView, context: Context) { uiView.loadHTMLString(html, baseURL: nil) }
}
#elseif os(macOS)
struct WebViewRepresentable: NSViewRepresentable {
    let html: String
    func makeNSView(context: Context) -> WKWebView { WKWebView() }
    func updateNSView(_ nsView: WKWebView, context: Context) { nsView.loadHTMLString(html, baseURL: nil) }
}
#else
struct WebViewRepresentable: View {
    let html: String
    var body: some View { Text("WebView unavailable on this platform") }
}
#endif
#endif
#endif
