import Foundation
import XCTest
@testable import Payhub

private final class StubProtocol: URLProtocol {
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

final class ClientTests: XCTestCase {

    private func makeClient(maxRetries: Int = 0) throws -> PayhubClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let session = URLSession(configuration: config)
        return try PayhubClient(
            apiKey: "phk_a.b",
            baseURL: URL(string: "https://stub.payhub.test")!,
            maxRetries: maxRetries,
            urlSession: session
        )
    }

    override func setUp() {
        StubProtocol.responder = nil
        StubProtocol.calls = []
    }

    func testRejectsBadAPIKey() {
        XCTAssertThrowsError(try PayhubClient(apiKey: "no-prefix"))
    }

    func testCreateDecodesPayment() async throws {
        StubProtocol.responder = { _ in
            (201, ["Content-Type": "application/json"], Data("""
            {"id":"pay_1","status":"requires_action","psp":"sadad","psp_ref":"TXN_1",
             "next_action":{"type":"otp_required","psp_ref":"TXN_1","masked_destination":"2189...12"},
             "amount_minor":4500,"currency":"LYD","merchant_order_ref":"ord-1"}
            """.utf8))
        }
        let c = try makeClient()
        let p = try await c.payments.create(
            CreatePaymentRequest(psp: "sadad", merchantOrderRef: "ord-1", amountMinor: 4500))
        XCTAssertEqual(p.status, "requires_action")
        if case .otpRequired = p.nextAction {} else { XCTFail("expected OtpRequired") }
        let req = StubProtocol.calls.first
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Authorization"), "Bearer phk_a.b")
        XCTAssertNotNil(req?.value(forHTTPHeaderField: "Idempotency-Key"))
    }

    func test401MapsToAuthentication() async throws {
        StubProtocol.responder = { _ in
            (401, [:], Data("{\"error\":{\"code\":\"hub.unauthenticated\",\"message\":\"no\"}}".utf8))
        }
        let c = try makeClient()
        do {
            _ = try await c.health.check()
            XCTFail("expected throw")
        } catch let PayhubError.api(kind, _, _, _, _, _) {
            if case .authentication = kind { return }
            XCTFail("wrong kind: \(kind)")
        }
    }

    func testRetriesOn503ThenSucceeds() async throws {
        var n = 0
        StubProtocol.responder = { _ in
            n += 1
            return n == 1
                ? (503, [:], Data("{\"error\":{\"code\":\"hub.unavailable\",\"message\":\"x\"}}".utf8))
                : (200, ["Content-Type": "application/json"],
                   Data("{\"status\":\"ok\",\"psps\":[\"sadad\"]}".utf8))
        }
        let c = try makeClient(maxRetries: 2)
        let h = try await c.health.check()
        XCTAssertEqual(h.status, "ok")
        XCTAssertEqual(StubProtocol.calls.count, 2)
    }
}
