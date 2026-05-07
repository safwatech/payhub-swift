// Webhook signature verification.
//
// Algorithmic reference: app/core/signing.py. Header is
//   Hub-Signature: t=<unix>,v1=<hmac_sha256_hex>
// Signed bytes: "\(t).".utf8 + body. Default tolerance ±300 s.

import Foundation
import CryptoKit

public struct WebhookEventPayload: Sendable, Equatable {
    public var id: String = ""
    public var type: String = ""
    public var paymentId: String = ""
    public var prevStatus: String? = nil
    public var newStatus: String = ""
    public var source: String = ""
    public var payload: [String: String] = [:]
    public var createdAt: String = ""
}

public enum WebhookEvent {
    public static let defaultToleranceSeconds: Int = 300

    /// Verify a webhook delivery and return the decoded event.
    public static func verify(
        secret: Data,
        body: Data,
        header: String,
        toleranceSeconds: Int = defaultToleranceSeconds,
        now: Int64? = nil
    ) throws -> WebhookEventPayload {
        let (t, v1) = try parseHeader(header)
        let wallNow = now ?? Int64(Date().timeIntervalSince1970)
        let skew = Int(abs(wallNow - t))
        if skew > toleranceSeconds {
            throw PayhubError.webhookSignature(.timestampOutOfTolerance(skewSeconds: skew))
        }

        var signed = Data("\(t).".utf8)
        signed.append(body)
        let mac = HMAC<SHA256>.authenticationCode(for: signed, using: SymmetricKey(data: secret))
        let expected = Data(mac).map { String(format: "%02x", $0) }.joined()
        let received = v1
        guard constantTimeEqual(expected, received) else {
            throw PayhubError.webhookSignature(.invalidSignature("Hub-Signature v1 does not match"))
        }
        return try decodePayload(body)
    }

    /// Convenience: secret + body as UTF-8 strings.
    public static func verify(
        secret: String,
        body: String,
        header: String,
        toleranceSeconds: Int = defaultToleranceSeconds,
        now: Int64? = nil
    ) throws -> WebhookEventPayload {
        try verify(
            secret: Data(secret.utf8),
            body: Data(body.utf8),
            header: header,
            toleranceSeconds: toleranceSeconds,
            now: now
        )
    }

    private static func parseHeader(_ header: String) throws -> (Int64, String) {
        var t: String?
        var v1: String?
        for seg in header.split(separator: ",") {
            guard let eq = seg.firstIndex(of: "=") else { continue }
            let key = String(seg[..<eq]).trimmingCharacters(in: .whitespaces)
            let val = String(seg[seg.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if key == "t" { t = val }
            else if key == "v1" { v1 = val }
        }
        guard let t = t, let v1 = v1 else {
            throw PayhubError.webhookSignature(.malformedHeader("Hub-Signature missing t or v1: '\(header)'"))
        }
        guard let ts = Int64(t) else {
            throw PayhubError.webhookSignature(.malformedHeader("Hub-Signature t is not an integer: '\(t)'"))
        }
        return (ts, v1)
    }

    private static func decodePayload(_ body: Data) throws -> WebhookEventPayload {
        if body.isEmpty { return WebhookEventPayload() }
        let parsed: Any
        do { parsed = try JSONSerialization.jsonObject(with: body) }
        catch {
            throw PayhubError.webhookSignature(.invalidSignature("webhook body is not JSON: \(error.localizedDescription)"))
        }
        guard let dict = parsed as? [String: Any] else {
            throw PayhubError.webhookSignature(.invalidSignature("webhook body is not a JSON object"))
        }
        var payload: [String: String] = [:]
        if let pl = dict["payload"] as? [String: Any] {
            for (k, v) in pl {
                if let s = v as? String { payload[k] = s }
                else { payload[k] = "\(v)" }
            }
        }
        return WebhookEventPayload(
            id: dict["id"] as? String ?? "",
            type: dict["type"] as? String ?? "",
            paymentId: dict["payment_id"] as? String ?? "",
            prevStatus: dict["prev_status"] as? String,
            newStatus: dict["new_status"] as? String ?? "",
            source: dict["source"] as? String ?? "",
            payload: payload,
            createdAt: dict["created_at"] as? String ?? ""
        )
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ad = Array(a.utf8)
        let bd = Array(b.utf8)
        guard ad.count == bd.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<ad.count { diff |= ad[i] ^ bd[i] }
        return diff == 0
    }
}
