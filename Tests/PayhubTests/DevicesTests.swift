import Foundation
import XCTest
@testable import Payhub

// Standalone DevicesTests — covers 1.2.0 `client.devices` (list /
// register(platform: DevicePlatform, ...) / unregister via JSON body).
// The wire shape matches the server's `RegisterDeviceBody`
// (`app/api/merchant/devices.py`) — `keys: {p256dh, auth}` is nested under a
// dedicated key (so the Web Push VAPID pair stays internally consistent for
// validation) and is required only when `platform == "web"`.

private final class DeviceStubProtocol: URLProtocol {
    static var responder: ((URLRequest) -> (Int, [String: String], Data))?
    static var calls: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        // URLProtocol strips the request body — pull it from the
        // BodyStream the URLSession installed.
        var captured = request
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
            defer { buf.deallocate() }
            while stream.hasBytesAvailable {
                let read = stream.read(buf, maxLength: 4096)
                if read <= 0 { break }
                data.append(buf, count: read)
            }
            captured.httpBody = data
        }
        Self.calls.append(captured)
        let (status, headers, body) = Self.responder?(captured) ?? (200, [:], Data())
        let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func jsonBody(_ s: String) -> Data { Data(s.utf8) }
private let jsonHeader = ["Content-Type": "application/json"]

final class DevicesTests: XCTestCase {

    private func makeClient(access: String? = "acc-token") -> PayhubMerchantClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DeviceStubProtocol.self]
        let session = URLSession(configuration: config)
        return PayhubMerchantClient(
            baseURL: URL(string: "https://stub.payhub.test")!,
            accessToken: access, refreshToken: "ref-token",
            urlSession: session)
    }

    override func setUp() {
        DeviceStubProtocol.responder = nil
        DeviceStubProtocol.calls = []
    }

    func testListReturnsDeviceInfo() async throws {
        // Server's `DeviceOut` doesn't echo the raw token in the response —
        // `id` / `platform` / `created_at` / `last_seen_at` only.
        DeviceStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            [{"id":"d1","platform":"android","created_at":"2026-05-14T10:00:00Z","last_seen_at":"2026-05-14T10:05:00Z"},
             {"id":"d2","platform":"ios","created_at":"2026-05-13T10:00:00Z","last_seen_at":"2026-05-14T11:00:00Z"}]
            """#))
        }
        let list = try await makeClient().devices.list()
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list[0].platform, .android)
        XCTAssertEqual(list[1].platform, .ios)
        let req = DeviceStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "GET")
        XCTAssertEqual(req?.url?.path, "/merchant/devices")
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Authorization"), "Bearer acc-token")
    }

    func testRegisterAndroidSendsPlatformAndToken() async throws {
        DeviceStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"d_1","platform":"android","created_at":"2026-05-14T10:00:00Z","last_seen_at":"2026-05-14T10:00:00Z"}
            """#))
        }
        let d = try await makeClient().devices.register(platform: .android, token: "fcm-abc")
        XCTAssertEqual(d.id, "d_1")
        XCTAssertEqual(d.platform, .android)
        let req = DeviceStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.url?.path, "/merchant/devices")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""platform":"android""#), "body: \(body)")
        XCTAssertTrue(body.contains(#""token":"fcm-abc""#), "body: \(body)")
        XCTAssertFalse(body.contains("p256dh"), "android registration must omit p256dh: \(body)")
        XCTAssertFalse(body.contains("\"keys\""), "android registration must omit keys envelope: \(body)")
    }

    func testRegisterWebNestsP256dhAndAuthUnderKeys() async throws {
        DeviceStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"d_2","platform":"web","created_at":"2026-05-14T10:00:00Z","last_seen_at":"2026-05-14T10:00:00Z"}
            """#))
        }
        _ = try await makeClient().devices.register(
            platform: .web,
            token: "https://fcm/sub",
            p256dh: "p256dh-value",
            authSecret: "auth-value")
        let body = String(data: DeviceStubProtocol.calls.first?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""platform":"web""#), "body: \(body)")
        // Wire shape mirrors the server's `SubscriptionKeys` model — nested
        // under `keys`, with the inner key named `auth` (not `auth_secret`).
        XCTAssertTrue(body.contains(#""p256dh":"p256dh-value""#), "body: \(body)")
        XCTAssertTrue(body.contains(#""auth":"auth-value""#), "body: \(body)")
        XCTAssertTrue(body.contains(#""keys""#), "keys envelope must be present: \(body)")
        XCTAssertFalse(body.contains("auth_secret"), "wire key is `auth`, not `auth_secret`: \(body)")
    }

    func testUnregisterPutsTokenInJsonBodyNotQuery() async throws {
        DeviceStubProtocol.responder = { _ in (204, [:], Data()) }
        try await makeClient().devices.unregister(token: "fcm-old")
        let req = DeviceStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "DELETE")
        XCTAssertEqual(req?.url?.path, "/merchant/devices")
        XCTAssertNil(req?.url?.query)
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertEqual(body, #"{"token":"fcm-old"}"#)
    }
}
