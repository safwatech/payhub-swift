// Discriminated NextAction enum. Mirrors the four server-side variants;
// merchants `switch` on it to handle each flow exhaustively.

import Foundation

public enum NextAction: Equatable, Sendable {
    case otpRequired(pspRef: String, maskedDestination: String, expiresAt: String?)
    case redirect(url: String, method: String, fields: [String: String], expiresAt: String?)
    case qr(reference: String, qrPayload: String, expiresAt: String?)
    case lightbox(params: [String: String], scriptUrl: String?)

    /// Decode the server's untyped JSON shape into a typed NextAction. Returns
    /// nil when the input is JSON null. Throws PayhubError.invalidArgument
    /// for malformed or unknown variants — bumping the SDK is the correct
    /// response to seeing a new variant.
    public static func fromJSON(_ value: Any?) throws -> NextAction? {
        guard let value = value, !(value is NSNull) else { return nil }
        guard let dict = value as? [String: Any] else {
            throw PayhubError.invalidArgument("next_action must be an object or null")
        }
        let type = (dict["type"] as? String) ?? ""
        switch type {
        case "otp_required":
            return .otpRequired(
                pspRef: dict["psp_ref"] as? String ?? "",
                maskedDestination: dict["masked_destination"] as? String ?? "",
                expiresAt: dict["expires_at"] as? String
            )
        case "redirect":
            let methodRaw = dict["method"] as? String ?? "GET"
            return .redirect(
                url: dict["url"] as? String ?? "",
                method: methodRaw.uppercased(),
                fields: stringMap(dict["fields"]),
                expiresAt: dict["expires_at"] as? String
            )
        case "qr":
            return .qr(
                reference: dict["reference"] as? String ?? "",
                qrPayload: dict["qr_payload"] as? String ?? "",
                expiresAt: dict["expires_at"] as? String
            )
        case "lightbox":
            let params = stringMap(dict["params"])
            return .lightbox(params: params, scriptUrl: params["lightbox_js_url"])
        default:
            throw PayhubError.invalidArgument("unknown next_action.type: \(type)")
        }
    }

    private static func stringMap(_ value: Any?) -> [String: String] {
        guard let raw = value as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in raw {
            if let s = v as? String { out[k] = s }
            else if let n = v as? NSNumber { out[k] = n.stringValue }
            else if v is NSNull { continue }
            else { out[k] = "\(v)" }
        }
        return out
    }
}
