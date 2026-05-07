import Foundation
import XCTest
@testable import Payhub

final class NextActionTests: XCTestCase {

    func testAllFixtures() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "next-action-fixtures", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let doc = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let fixtures = doc["fixtures"] as! [[String: Any]]
        XCTAssertGreaterThan(fixtures.count, 0)

        for f in fixtures {
            let name = f["name"] as! String
            let kind = f["expect_kind"] as! String
            let payload = f["json"] as! [String: Any]
            let na = try NextAction.fromJSON(payload)
            switch (kind, na) {
            case ("OtpRequired", .otpRequired): break
            case ("Redirect", .redirect): break
            case ("QR", .qr): break
            case ("Lightbox", .lightbox): break
            default:
                XCTFail("fixture \(name) decoded to \(String(describing: na)), expected \(kind)")
            }
        }
    }

    func testNullReturnsNil() throws {
        XCTAssertNil(try NextAction.fromJSON(nil))
        XCTAssertNil(try NextAction.fromJSON(NSNull()))
    }

    func testUnknownTypeThrows() {
        XCTAssertThrowsError(try NextAction.fromJSON(["type": "new_thing"]))
    }
}
