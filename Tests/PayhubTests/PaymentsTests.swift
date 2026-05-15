import Foundation
import XCTest
@testable import Payhub

// Standalone PaymentsTests scaffold — kept separate from `MerchantClientTests`
// for parallel test-runner isolation (distinct `URLProtocol` registry per file).
// Coverage for `client.payments` in 1.2.0: cursor-paginated list + typed
// `PaymentView` get. The 1.1.0 offset-paginated `[PaymentRow]` shape was
// removed in 1.2.0 (callers move to `after`).

private final class PaymentsStubProtocol: URLProtocol {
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

final class PaymentsTests: XCTestCase {

    private func makeClient() -> PayhubMerchantClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PaymentsStubProtocol.self]
        let session = URLSession(configuration: config)
        return PayhubMerchantClient(
            baseURL: URL(string: "https://stub.payhub.test")!,
            accessToken: "acc-token", refreshToken: "ref-token",
            urlSession: session)
    }

    override func setUp() {
        PaymentsStubProtocol.responder = nil
        PaymentsStubProtocol.calls = []
    }

    func testListReturnsPaymentList() async throws {
        PaymentsStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"items":[
              {"id":"p_1","merchant_order_ref":"ord-1","status":"succeeded","amount_minor":1500,
               "currency":"LYD","psp":"moamalat","created_at":"2026-05-14T10:00:00Z","events":[]},
              {"id":"p_2","merchant_order_ref":"ord-2","status":"pending","amount_minor":12000,
               "currency":"LYD","psp":"sadad","created_at":"2026-05-14T09:00:00Z","events":[]}
             ],"cursor":"p_2"}
            """#))
        }
        let list = try await makeClient().payments.list(status: "succeeded", limit: 10)
        XCTAssertEqual(list.items.count, 2)
        XCTAssertEqual(list.cursor, "p_2")
        XCTAssertEqual(list.items[0].id, "p_1")
        let req = PaymentsStubProtocol.calls.first
        XCTAssertEqual(req?.url?.path, "/merchant/payments")
        let q = req?.url?.query ?? ""
        XCTAssertTrue(q.contains("status=succeeded"))
        XCTAssertTrue(q.contains("limit=10"))
    }

    func testGetReturnsPaymentViewWithEvents() async throws {
        PaymentsStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"p-xyz","merchant_order_ref":"ord-9","status":"succeeded",
             "amount_minor":99900,"currency":"LYD","psp":"moamalat",
             "created_at":"2026-05-14T10:00:00Z","updated_at":"2026-05-14T10:05:00Z",
             "events":[{"id":"e1","kind":"payment.succeeded","occurred_at":"2026-05-14T10:05:00Z"}]}
            """#))
        }
        let pv = try await makeClient().payments.get("p-xyz")
        XCTAssertEqual(pv.id, "p-xyz")
        XCTAssertEqual(pv.events.count, 1)
        XCTAssertEqual(pv.events[0].kind, "payment.succeeded")
        XCTAssertEqual(PaymentsStubProtocol.calls.first?.url?.path, "/merchant/payments/p-xyz")
    }
}
