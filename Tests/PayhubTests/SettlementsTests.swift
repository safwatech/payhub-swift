import Foundation
import XCTest
@testable import Payhub

// Standalone SettlementsTests — covers 1.2.0 `client.settlements`
// (list / get / rows). Server emits `{items, cursor}` envelopes; the typed
// `SettlementList` / `SettlementRows` model that. The 1.1.0 offset-paginated
// `[SettlementFile]` / `[SettlementRow]` shape was removed in 1.2.0.

private final class SettleStubProtocol: URLProtocol {
    static var responder: ((URLRequest) -> (Int, [String: String], Data))?
    static var calls: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.calls.append(request)
        let (status, headers, body) = Self.responder?(request) ?? (200, [:], Data())
        let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func jsonBody(_ s: String) -> Data { Data(s.utf8) }
private let jsonHeader = ["Content-Type": "application/json"]

final class SettlementsTests: XCTestCase {

    private func makeClient() -> PayhubMerchantClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettleStubProtocol.self]
        let session = URLSession(configuration: config)
        return PayhubMerchantClient(
            baseURL: URL(string: "https://stub.payhub.test")!,
            accessToken: "acc-token", refreshToken: "ref-token",
            urlSession: session)
    }

    override func setUp() {
        SettleStubProtocol.responder = nil
        SettleStubProtocol.calls = []
    }

    func testListSendsSubMerchantFilterAndDecodes() async throws {
        SettleStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"items":[{"id":"s_1","psp":"sadad","period":"2026-05",
                       "created_at":"2026-05-14T02:15:00Z","row_count":12,
                       "total_minor":150000,"currency":"LYD","status":"posted"}],
             "cursor":null}
            """#))
        }
        let list = try await makeClient().settlements.list(subMerchantId: "sm_1")
        XCTAssertEqual(list.items.count, 1)
        XCTAssertEqual(list.items.first?.psp, "sadad")
        XCTAssertEqual(list.items.first?.rowCount, 12)
        let q = SettleStubProtocol.calls.first?.url?.query ?? ""
        XCTAssertTrue(q.contains("sub_merchant_id=sm_1"))
    }

    func testGetReturnsSettlement() async throws {
        SettleStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"s_9","psp":"moamalat","period":"2026-05",
             "created_at":"2026-05-14T02:15:00Z","row_count":3,
             "total_minor":4500,"currency":"LYD","status":"posted"}
            """#))
        }
        let s = try await makeClient().settlements.get("s_9")
        XCTAssertEqual(s.id, "s_9")
        XCTAssertEqual(s.psp, "moamalat")
        XCTAssertEqual(SettleStubProtocol.calls.first?.url?.path, "/merchant/settlements/s_9")
    }

    func testRowsPaginates() async throws {
        SettleStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"items":[{"id":"sr_1","amount_minor":1500,"currency":"LYD","status":"posted"}],
             "cursor":"sr_1"}
            """#))
        }
        let rows = try await makeClient().settlements.rows("s_1", after: "sr_0", limit: 200)
        XCTAssertEqual(rows.cursor, "sr_1")
        XCTAssertEqual(rows.items.first?.amountMinor, 1500)
        let req = SettleStubProtocol.calls.first
        XCTAssertEqual(req?.url?.path, "/merchant/settlements/s_1/rows")
        let q = req?.url?.query ?? ""
        XCTAssertTrue(q.contains("after=sr_0"))
        XCTAssertTrue(q.contains("limit=200"))
    }
}
