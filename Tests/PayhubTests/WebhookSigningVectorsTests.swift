// Cross-language signing vector test. Loads the canonical JSON file shared
// across every PayHub SDK and asserts the Swift implementation classifies
// each case the same way as the Python reference.

import Foundation
import XCTest
@testable import Payhub

final class WebhookSigningVectorsTests: XCTestCase {

    func testAllVectors() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "webhook-signing", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let doc = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let cases = doc["cases"] as! [[String: Any]]
        XCTAssertGreaterThan(cases.count, 0, "vector file must contain cases")

        for c in cases {
            let name = c["name"] as! String
            let secret = Data(hex: c["secret_hex"] as! String)
            let body = Data(base64Encoded: c["body_b64"] as! String) ?? Data()
            let header = c["header"] as! String
            let tolerance = c["tolerance_seconds"] as! Int
            let now = Int64((c["now"] as! NSNumber).int64Value)
            let expect = c["expect"] as! String

            do {
                _ = try WebhookEvent.verify(secret: secret, body: body, header: header,
                                            toleranceSeconds: tolerance, now: now)
                XCTAssertEqual(expect, "ok", "vector \(name) verified but expected \(expect)")
            } catch let PayhubError.webhookSignature(failure) {
                switch (expect, failure) {
                case ("TimestampOutOfTolerance", .timestampOutOfTolerance): break
                case ("InvalidSignature", .invalidSignature): break
                case ("MalformedHeader", .malformedHeader): break
                default:
                    XCTFail("vector \(name) threw \(failure) but expected \(expect)")
                }
            }
        }
    }

    func testValidV1ReturnsTypedPayload() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "webhook-signing", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let doc = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let cases = doc["cases"] as! [[String: Any]]
        let c = try XCTUnwrap(cases.first { ($0["name"] as? String) == "valid_v1" })
        let secret = Data(hex: c["secret_hex"] as! String)
        let body = Data(base64Encoded: c["body_b64"] as! String)!
        let ev = try WebhookEvent.verify(
            secret: secret, body: body, header: c["header"] as! String,
            toleranceSeconds: c["tolerance_seconds"] as! Int,
            now: Int64((c["now"] as! NSNumber).int64Value))
        XCTAssertEqual(ev.id, "evt_1")
        XCTAssertEqual(ev.type, "payment.succeeded")
        XCTAssertEqual(ev.paymentId, "pay_1")
    }
}

extension Data {
    init(hex string: String) {
        var data = Data(capacity: string.count / 2)
        var i = string.startIndex
        while i < string.endIndex {
            let next = string.index(i, offsetBy: 2)
            data.append(UInt8(string[i..<next], radix: 16) ?? 0)
            i = next
        }
        self = data
    }
}
