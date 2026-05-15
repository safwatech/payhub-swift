import Foundation
import XCTest
@testable import Payhub

private final class MerchantStubProtocol: URLProtocol {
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

final class MerchantClientTests: XCTestCase {

    private func makeClient(access: String? = nil, refresh: String? = nil,
                            onTokens: (@Sendable (TokenPair) -> Void)? = nil) -> PayhubMerchantClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MerchantStubProtocol.self]
        let session = URLSession(configuration: config)
        return PayhubMerchantClient(
            baseURL: URL(string: "https://stub.payhub.test")!,
            accessToken: access, refreshToken: refresh,
            onTokensRefreshed: onTokens, urlSession: session)
    }

    override func setUp() {
        MerchantStubProtocol.responder = nil
        MerchantStubProtocol.calls = []
    }

    func testLoginStoresTokens() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"{"access_token":"acc1","refresh_token":"ref1","expires_in":1800}"#))
        }
        final class Box: @unchecked Sendable { var v: TokenPair? }
        let box = Box()
        let c = makeClient(onTokens: { box.v = $0 })
        let res = try await c.auth.login(merchantCode: "acme", username: "boss", password: "pw-1234567890")
        XCTAssertFalse(res.requiresMFA)
        XCTAssertEqual(res.tokens?.accessToken, "acc1")
        XCTAssertEqual(box.v?.refreshToken, "ref1")
        let tokens = await c.currentTokens()
        XCTAssertEqual(tokens?.accessToken, "acc1")
        XCTAssertEqual(MerchantStubProtocol.calls.first?.url?.path, "/merchant/auth/token")
    }

    func testLoginSurfacesMfaChallenge() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"{"requires_mfa":true,"challenge_token":"chal-xyz"}"#))
        }
        let res = try await makeClient().auth.login(merchantCode: "acme", username: "boss", password: "pw-1234567890")
        XCTAssertTrue(res.requiresMFA)
        XCTAssertEqual(res.challengeToken, "chal-xyz")
        XCTAssertNil(res.tokens)
    }

    func testPayLinkCreateSendsBearerAndDecodes() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"pl_1","short_token":"abc123","url":"https://x/pay/abc123","status":"active",
             "amount_minor":4500,"currency":"LYD","merchant_order_ref":"ord-1","attempts":0}
            """#))
        }
        let c = makeClient(access: "acc-token")
        let link = try await c.payLinks.create(.init(amountMinor: 4500, merchantOrderRef: "ord-1"))
        XCTAssertEqual(link.id, "pl_1")
        XCTAssertEqual(link.shortToken, "abc123")
        XCTAssertEqual(link.extendCount, 0)
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.url?.path, "/merchant/pay-links")
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Authorization"), "Bearer acc-token")
    }

    func testDashboardDecodes() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"window_hours":24,"scope":"merchant",
             "payments_by_status":[{"status":"succeeded","count":3,"volume_minor":13500}],
             "inflight":1,"active_pay_links":4,"needs_followup":2}
            """#))
        }
        let d = try await makeClient(access: "a").reports.dashboard(windowHours: 24)
        XCTAssertEqual(d.windowHours, 24)
        XCTAssertEqual(d.activePayLinks, 4)
        XCTAssertEqual(d.paymentsByStatus.first?.count, 3)
        XCTAssertTrue(MerchantStubProtocol.calls.first?.url?.absoluteString.contains("window_hours=24") ?? false)
    }

    // MARK: - 1.2.0 model round-trips (A2.1)

    func testDecodesPaymentViewWithEvents() throws {
        let json = #"""
        {"id":"p_1","merchant_order_ref":"o-1","status":"succeeded","amount_minor":1500,
         "currency":"LYD","psp":"sadad","created_at":"2026-05-14T10:00:00Z",
         "events":[{"id":"e1","kind":"payment.succeeded","occurred_at":"2026-05-14T10:01:00Z"}]}
        """#
        let pv = try JSONDecoder().decode(PaymentView.self, from: Data(json.utf8))
        XCTAssertEqual(pv.id, "p_1")
        XCTAssertEqual(pv.amountMinor, 1500)
        XCTAssertEqual(pv.events.count, 1)
        XCTAssertEqual(pv.events.first?.kind, "payment.succeeded")
        XCTAssertEqual(pv.events.first?.occurredAt, "2026-05-14T10:01:00Z")
    }

    func testDecodesMerchantDashboardWithSubBreakdown() throws {
        // SubBreakdownRow mirrors the server's `SubBreakdownRow`
        // (`app/api/merchant/dashboard.py`) — flat `paid_count` +
        // `paid_volume_minor`, NOT the counts/volume maps from an early plan draft.
        let json = #"""
        {"window_hours":24,"scope":"merchant","payments_by_status":[],
         "inflight":1,"active_pay_links":2,"needs_followup":0,
         "sub_breakdown":[{"sub_merchant_id":"sm_1","code":"A","name":"Shop A",
                           "paid_count":2,"paid_volume_minor":1000}]}
        """#
        let d = try JSONDecoder().decode(MerchantDashboard.self, from: Data(json.utf8))
        XCTAssertNotNil(d.subBreakdown)
        XCTAssertEqual(d.subBreakdown?.first?.subMerchantId, "sm_1")
        XCTAssertEqual(d.subBreakdown?.first?.code, "A")
        XCTAssertEqual(d.subBreakdown?.first?.paidCount, 2)
        XCTAssertEqual(d.subBreakdown?.first?.paidVolumeMinor, 1000)
    }

    func testMerchantValidationErrorCarriesCodeAndParams() {
        let e = MerchantValidationError(code: "merchant.last_owner", params: ["alice"], message: "must keep one owner")
        XCTAssertEqual(e.code, "merchant.last_owner")
        XCTAssertEqual(e.params, ["alice"])
        XCTAssertEqual(e.message, "must keep one owner")
    }

    func testDevicePlatformDecodesLowercase() throws {
        let json = #"["web","android","ios"]"#
        let plats = try JSONDecoder().decode([DevicePlatform].self, from: Data(json.utf8))
        XCTAssertEqual(plats, [.web, .android, .ios])
    }

    // MARK: - client.payments (A2.2)

    func testPaymentsListSendsFiltersAndDecodes() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"items":[{"id":"p_1","merchant_order_ref":"o-1","status":"succeeded",
             "amount_minor":1500,"currency":"LYD","created_at":"2026-05-14T10:00:00Z","events":[]}],
             "cursor":null}
            """#))
        }
        let c = makeClient(access: "tok")
        let list = try await c.payments.list(status: "succeeded", subMerchantId: "sm_1", after: "p_0")
        XCTAssertEqual(list.items.count, 1)
        XCTAssertEqual(list.items.first?.id, "p_1")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.url?.path, "/merchant/payments")
        let q = req?.url?.query ?? ""
        XCTAssertTrue(q.contains("status=succeeded"))
        XCTAssertTrue(q.contains("sub_merchant_id=sm_1"))
        XCTAssertTrue(q.contains("after=p_0"))
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    // MARK: - client.account (A2.5)

    func testAccountChangePasswordPostsOldAndNew() async throws {
        MerchantStubProtocol.responder = { _ in (204, [:], Data()) }
        try await makeClient(access: "tok").account.changePassword(
            oldPassword: "oldpw", newPassword: "newpw1234")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.url?.path, "/merchant/auth/change-password")
        XCTAssertEqual(req?.httpMethod, "POST")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        // Wire keys are `old_password` / `new_password` / `code` — matches
        // the server's `ChangePasswordBody` in `app/api/merchant/auth.py`.
        XCTAssertTrue(body.contains(#""old_password":"oldpw""#), "body: \(body)")
        XCTAssertTrue(body.contains(#""new_password":"newpw1234""#), "body: \(body)")
        XCTAssertFalse(body.contains("\"code\""), "code omitted when nil: \(body)")
    }

    func testAccountChangePasswordSurfacesMfaRequired() async throws {
        MerchantStubProtocol.responder = { _ in
            (401, jsonHeader, jsonBody(#"{"code":"mfa_required","message":"need totp"}"#))
        }
        do {
            try await makeClient(access: "tok").account.changePassword(
                oldPassword: "oldpw", newPassword: "newpw1234")
            XCTFail("expected MfaRequiredError")
        } catch let e as MfaRequiredError {
            XCTAssertEqual(e.code, "mfa_required")
            XCTAssertEqual(e.message, "need totp")
        }
    }

    func testAccountUpdateProfilePatchesDirtyKeysOnly() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"u_1","username":"alice","role":"OWNER","effective_role":"OWNER",
             "full_name":"Alice","merchant":{"id":"m_1","code":"ACME","name":"Acme","type":"company"}}
            """#))
        }
        _ = try await makeClient(access: "tok").account.updateProfile(
            ProfilePatch(preferredLang: "ar"))
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "PATCH")
        XCTAssertEqual(req?.url?.path, "/merchant/auth/me")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""preferred_lang":"ar""#))
        XCTAssertFalse(body.contains("full_name"), "nil fields must be skipped: \(body)")
        XCTAssertFalse(body.contains("email"), "nil fields must be skipped: \(body)")
    }

    // MARK: - client.mfa (A2.6)

    func testMfaEnrolReturnsSecretAndOtpauthUri() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"secret":"JBSWY3DPEHPK3PXP","otpauth_uri":"otpauth://totp/PayHub:alice?secret=JBSWY3DPEHPK3PXP&issuer=PayHub","issuer":"PayHub","account":"alice"}
            """#))
        }
        let en = try await makeClient(access: "tok").mfa.enrol()
        XCTAssertEqual(en.secret, "JBSWY3DPEHPK3PXP")
        XCTAssertTrue(en.otpauthUri.hasPrefix("otpauth://"))
        XCTAssertEqual(MerchantStubProtocol.calls.first?.url?.path, "/merchant/auth/mfa/enrol")
    }

    func testMfaConfirmPostsCode() async throws {
        MerchantStubProtocol.responder = { _ in (204, [:], Data()) }
        try await makeClient(access: "tok").mfa.confirm(code: "123456")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.url?.path, "/merchant/auth/mfa/confirm")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        // Server's `ConfirmBody` wire key is `code` (NOT `totp_code`).
        XCTAssertTrue(body.contains(#""code":"123456""#))
    }

    func testMfaDisablePostsPassword() async throws {
        MerchantStubProtocol.responder = { _ in (204, [:], Data()) }
        // Server's `DisableBody` takes the user's password (defence in depth),
        // not a TOTP code — matches `app/api/merchant/mfa.py`.
        try await makeClient(access: "tok").mfa.disable(password: "supersecret")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.url?.path, "/merchant/auth/mfa/disable")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""password":"supersecret""#))
        XCTAssertFalse(body.contains("totp_code"))
    }

    // MARK: - client.org (A2.7)

    func testOrgGetReturnsOrgInfo() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"m_1","code":"ACME","name":"Acme","type":"company","status":"active",
             "billing_email":"ops@acme.ly","support_email":"help@acme.ly",
             "address_line_1":"1 Main St","tax_number":"TX-1"}
            """#))
        }
        let org = try await makeClient(access: "tok").org.get()
        XCTAssertEqual(org.name, "Acme")
        XCTAssertEqual(org.billingEmail, "ops@acme.ly")
        XCTAssertEqual(org.supportEmail, "help@acme.ly")
        XCTAssertEqual(org.addressLine1, "1 Main St")
        XCTAssertEqual(org.taxNumber, "TX-1")
        XCTAssertEqual(MerchantStubProtocol.calls.first?.url?.path, "/merchant/org")
    }

    func testOrgUpdateSendsOnlyDirtyKeys() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"m_1","code":"ACME","name":"Acme Trading","type":"company","status":"active"}
            """#))
        }
        let patch = OrgPatch(name: "Acme Trading")
        _ = try await makeClient(access: "tok").org.update(patch)
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "PATCH")
        XCTAssertEqual(req?.url?.path, "/merchant/org")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""name":"Acme Trading""#))
        XCTAssertFalse(body.contains("billing_email"), "nil fields must be skipped: \(body)")
        XCTAssertFalse(body.contains("null"), "patch must not emit null literals: \(body)")
    }

    // MARK: - client.subMerchants (A2.8)

    func testSubMerchantsListGetsRoot() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            [{"id":"sm_1","merchant_id":"m_1","code":"A","code_prefix":"AAA",
              "name":"Shop A","status":"active","created_at":"2026-05-14T10:00:00Z",
              "updated_at":"2026-05-14T10:00:00Z"}]
            """#))
        }
        let list = try await makeClient(access: "tok").subMerchants.list()
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.code, "A")
        XCTAssertEqual(list.first?.status, "active")
        XCTAssertEqual(MerchantStubProtocol.calls.first?.url?.path, "/merchant/sub-merchants")
    }

    func testSubMerchantsCreatePostsBody() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"sm_2","merchant_id":"m_1","code":"B","code_prefix":"BB",
             "name":"Shop B","status":"active","created_at":"2026-05-14T10:00:00Z",
             "updated_at":"2026-05-14T10:00:00Z"}
            """#))
        }
        let req = SubMerchantCreate(code: "B", codePrefix: "BB", name: "Shop B")
        let s = try await makeClient(access: "tok").subMerchants.create(req)
        XCTAssertEqual(s.id, "sm_2")
        let body = String(data: MerchantStubProtocol.calls.first?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""code":"B""#))
        XCTAssertTrue(body.contains(#""code_prefix":"BB""#))
        XCTAssertTrue(body.contains(#""name":"Shop B""#))
    }

    func testSubMerchantsUpdatePatchesDirtyKeys() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"sm_1","merchant_id":"m_1","code":"A","code_prefix":"AAA",
             "name":"Shop A2","status":"active","created_at":"2026-05-14T10:00:00Z",
             "updated_at":"2026-05-14T10:00:00Z"}
            """#))
        }
        _ = try await makeClient(access: "tok").subMerchants.update("sm_1", SubMerchantPatch(name: "Shop A2"))
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "PATCH")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""name":"Shop A2""#))
        XCTAssertFalse(body.contains("status"), "nil fields must be skipped: \(body)")
        XCTAssertFalse(body.contains("external_ref"), "nil fields must be skipped: \(body)")
    }

    func testSubMerchantsUpdateStatusDisabledSoftDisables() async throws {
        // Soft-disable is `update(id, SubMerchantPatch(status: "disabled"))` —
        // the server has no `/disable` action endpoint. Re-enable is the same
        // call with `"active"`.
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"sm_1","merchant_id":"m_1","code":"A","code_prefix":"AAA",
             "name":"Shop A","status":"disabled","created_at":"2026-05-14T10:00:00Z",
             "updated_at":"2026-05-14T10:00:00Z"}
            """#))
        }
        let updated = try await makeClient(access: "tok").subMerchants.update(
            "sm_1", SubMerchantPatch(status: "disabled"))
        XCTAssertEqual(updated.status, "disabled")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "PATCH")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""status":"disabled""#))
    }

    func testSubMerchantsDeleteSendsDELETE() async throws {
        // Hard delete (409 if any payments exist) — separate endpoint from
        // soft-disable.
        MerchantStubProtocol.responder = { _ in (204, [:], Data()) }
        try await makeClient(access: "tok").subMerchants.delete("sm_1")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "DELETE")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1")
    }

    func testSubMerchantsUsersCreateReturnsSubUserCreated() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"u_2","sub_merchant_id":"sm_1","username":"bob","role":"sub_operator",
             "status":"invited","full_name":"Bob",
             "invite_url":"https://app.payhub.ly/m/accept-invite?token=tk",
             "invite_expires_at":"2026-05-17T10:00:00Z"}
            """#))
        }
        let body = SubUserCreate(username: "bob", fullName: "Bob", role: "sub_operator")
        let created = try await makeClient(access: "tok").subMerchants.users.create(
            subMerchantId: "sm_1", body)
        XCTAssertEqual(created.id, "u_2")
        XCTAssertEqual(created.inviteUrl, "https://app.payhub.ly/m/accept-invite?token=tk")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1/users")
        let sent = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(sent.contains(#""username":"bob""#))
        XCTAssertTrue(sent.contains(#""full_name":"Bob""#))
    }

    func testSubMerchantsUsersListReturnsArray() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            [{"id":"u_1","sub_merchant_id":"sm_1","username":"alice","role":"sub_owner",
              "status":"active","mfa_enabled":true}]
            """#))
        }
        let users = try await makeClient(access: "tok").subMerchants.users.list(subMerchantId: "sm_1")
        XCTAssertEqual(users.count, 1)
        XCTAssertTrue(users.first?.mfaEnabled ?? false)
        XCTAssertEqual(MerchantStubProtocol.calls.first?.url?.path, "/merchant/sub-merchants/sm_1/users")
    }

    func testSubMerchantsUsersUpdatePatchesDirtyKeys() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"u_2","sub_merchant_id":"sm_1","username":"bob","role":"sub_owner",
             "status":"active","full_name":"Bob B."}
            """#))
        }
        _ = try await makeClient(access: "tok").subMerchants.users.update(
            subMerchantId: "sm_1", userId: "u_2",
            SubUserPatch(fullName: "Bob B.", role: "sub_owner"))
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "PATCH")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1/users/u_2")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""full_name":"Bob B.""#))
        XCTAssertTrue(body.contains(#""role":"sub_owner""#))
        XCTAssertFalse(body.contains("status"), "nil fields must be skipped: \(body)")
    }

    func testSubMerchantsUsersReissueInvitePostsNoBody() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"invite_url":"https://x/accept?t=2","expires_at":"2026-05-17T10:00:00Z","sent_to_channel":"email"}
            """#))
        }
        let r = try await makeClient(access: "tok").subMerchants.users.reissueInvite(
            subMerchantId: "sm_1", userId: "u_2")
        XCTAssertEqual(r.inviteUrl, "https://x/accept?t=2")
        XCTAssertEqual(r.sentToChannel, "email")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1/users/u_2/reissue-invite")
    }

    func testSubMerchantsUsersClearMfaPostsCodeBody() async throws {
        MerchantStubProtocol.responder = { _ in (204, [:], Data()) }
        // Wire key is `code` (server's `SubUserClearMfaBody`), NOT
        // `owner_totp_code`. The acting owner supplies *their own* current
        // TOTP as a guard against accidental clears.
        try await makeClient(access: "tok").subMerchants.users.clearMfa(
            subMerchantId: "sm_1", userId: "u_2", code: "654321")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1/users/u_2/clear-mfa")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains(#""code":"654321""#))
        XCTAssertFalse(body.contains("owner_totp_code"))
    }

    func testSubMerchantsUsersDisableSendsDELETE() async throws {
        // The server exposes sub-user disable as DELETE — there is no
        // `/disable` or `/enable` action endpoint. Re-enable a disabled
        // sub-user via `update(subId, uid, SubUserPatch(status: "active"))`.
        MerchantStubProtocol.responder = { _ in (204, [:], Data()) }
        try await makeClient(access: "tok").subMerchants.users.disable(subMerchantId: "sm_1", userId: "u_2")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "DELETE")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1/users/u_2")
    }

    func testSubMerchantsApiKeysCreateReturnsPlaintextSecret() async throws {
        // Server's `ApiKeyCreated` is a flat envelope (id / key_id / scopes /
        // status / allowed_ips / rate_limit_tier / last_used_at / created_at /
        // sub_merchant_id / secret) — NOT a nested `{api_key, secret}` shape.
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"k_1","key_id":"phk_live_abc","scopes":["payments:write","payments:read"],
             "status":"active","allowed_ips":[],"rate_limit_tier":"standard",
             "created_at":"2026-05-14T10:00:00Z","sub_merchant_id":"sm_1",
             "secret":"phk_live_abc.s3cr3t"}
            """#))
        }
        let out = try await makeClient(access: "tok").subMerchants.apiKeys.create(
            subMerchantId: "sm_1", scopes: ["payments:write", "payments:read"])
        XCTAssertEqual(out.secret, "phk_live_abc.s3cr3t")
        XCTAssertEqual(out.keyId, "phk_live_abc")
        XCTAssertEqual(out.scopes, ["payments:write", "payments:read"])
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1/api-keys")
        let body = String(data: req?.httpBody ?? Data(), encoding: .utf8) ?? ""
        // Request body is `{scopes, allowed_ips, rate_limit_tier}` — not `{label}`.
        XCTAssertTrue(body.contains(#""scopes""#))
        XCTAssertTrue(body.contains(#""rate_limit_tier":"standard""#))
        XCTAssertFalse(body.contains("label"))
    }

    func testSubMerchantsApiKeysListReturnsArray() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            [{"id":"k_1","key_id":"phk_live_abc","scopes":["payments:read"],
              "status":"active","allowed_ips":[],"rate_limit_tier":"standard",
              "created_at":"2026-05-14T10:00:00Z","sub_merchant_id":"sm_1"}]
            """#))
        }
        let keys = try await makeClient(access: "tok").subMerchants.apiKeys.list(subMerchantId: "sm_1")
        XCTAssertEqual(keys.count, 1)
        XCTAssertEqual(keys.first?.keyId, "phk_live_abc")
        XCTAssertEqual(MerchantStubProtocol.calls.first?.url?.path, "/merchant/sub-merchants/sm_1/api-keys")
    }

    func testSubMerchantsApiKeysRevokeReturnsRevokedKey() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"k_1","key_id":"phk_live_abc","scopes":["payments:read"],
             "status":"revoked","allowed_ips":[],"rate_limit_tier":"standard",
             "created_at":"2026-05-14T10:00:00Z","sub_merchant_id":"sm_1"}
            """#))
        }
        let revoked = try await makeClient(access: "tok").subMerchants.apiKeys.revoke(
            subMerchantId: "sm_1", keyId: "k_1")
        XCTAssertEqual(revoked.status, "revoked")
        let req = MerchantStubProtocol.calls.first
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.url?.path, "/merchant/sub-merchants/sm_1/api-keys/k_1/revoke")
    }

    // MARK: - client.reports.dashboard groupBySub (A2.9)

    func testDashboardWithGroupBySubSendsQueryAndDecodesSubBreakdown() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"window_hours":24,"scope":"merchant","payments_by_status":[],
             "inflight":1,"active_pay_links":2,"needs_followup":0,
             "sub_breakdown":[{"sub_merchant_id":"sm_1","code":"A","name":"Shop A",
                               "paid_count":2,"paid_volume_minor":1000}]}
            """#))
        }
        let d = try await makeClient(access: "tok").reports.dashboard(windowHours: 24, groupBySub: true)
        let q = MerchantStubProtocol.calls.first?.url?.query ?? ""
        XCTAssertTrue(q.contains("window_hours=24"))
        XCTAssertTrue(q.contains("group_by=sub"))
        XCTAssertNotNil(d.subBreakdown)
        XCTAssertEqual(d.subBreakdown?.first?.subMerchantId, "sm_1")
        XCTAssertEqual(d.subBreakdown?.first?.paidCount, 2)
        XCTAssertEqual(d.subBreakdown?.first?.paidVolumeMinor, 1000)
    }

    // MARK: - 1.2.0 negative-path tests (A2.10)

    func testBearerExpiredTriggersTransparentRefreshAndRetry() async throws {
        final class State: @unchecked Sendable {
            var seenRefresh = false
            var seenRetry = false
        }
        let state = State()
        MerchantStubProtocol.responder = { req in
            let path = req.url?.path ?? ""
            if path == "/merchant/auth/token/refresh" {
                state.seenRefresh = true
                return (200, jsonHeader, jsonBody(#"{"access_token":"new","refresh_token":"new_r","expires_in":1800}"#))
            }
            // /merchant/payments: 401 with `bearer_expired` first, then 200 once
            // the new access token rides the retry.
            if req.value(forHTTPHeaderField: "Authorization") == "Bearer new" {
                state.seenRetry = true
                return (200, jsonHeader, jsonBody(#"{"items":[],"cursor":null}"#))
            }
            return (401, jsonHeader, jsonBody(#"{"code":"bearer_expired","message":"expired"}"#))
        }
        final class Box: @unchecked Sendable { var v: TokenPair? }
        let box = Box()
        let c = makeClient(access: "old", refresh: "old_r", onTokens: { box.v = $0 })
        let list = try await c.payments.list()
        XCTAssertEqual(list.items.count, 0)
        XCTAssertTrue(state.seenRefresh)
        XCTAssertTrue(state.seenRetry)
        XCTAssertEqual(box.v?.refreshToken, "new_r")
    }

    func testValidationErrorBecomesMerchantValidationError() async throws {
        MerchantStubProtocol.responder = { _ in
            (400, jsonHeader, jsonBody(#"""
            {"code":"merchant.last_owner","message":"You must keep at least one owner","params":["alice"]}
            """#))
        }
        // `subMerchants.users.disable` is a DELETE — a 4xx with a `params` list
        // still rides through `ErrorMapping.fromEnvelope` to the typed error.
        do {
            try await makeClient(access: "tok").subMerchants.users.disable(
                subMerchantId: "sm_1", userId: "u_1")
            XCTFail("expected MerchantValidationError")
        } catch let e as MerchantValidationError {
            XCTAssertEqual(e.code, "merchant.last_owner")
            XCTAssertEqual(e.params, ["alice"])
            XCTAssertEqual(e.message, "You must keep at least one owner")
        }
    }

    func testPaymentsGetCallsGETMerchantPaymentsId() async throws {
        MerchantStubProtocol.responder = { _ in
            (200, jsonHeader, jsonBody(#"""
            {"id":"p_1","merchant_order_ref":"o-1","status":"succeeded",
             "amount_minor":1500,"currency":"LYD","created_at":"2026-05-14T10:00:00Z","events":[]}
            """#))
        }
        let pv = try await makeClient(access: "tok").payments.get("p_1")
        XCTAssertEqual(pv.id, "p_1")
        XCTAssertEqual(MerchantStubProtocol.calls.first?.url?.path, "/merchant/payments/p_1")
    }

    func testOrgPatchSkipsNilFields() throws {
        let p = OrgPatch(name: "Acme Trading")
        let data = try JSONEncoder().encode(p)
        let body = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains("\"name\":\"Acme Trading\""))
        XCTAssertFalse(body.contains("billing_email"))
        XCTAssertFalse(body.contains("tax_number"))
        XCTAssertFalse(body.contains("null"))
    }

    func testRefreshesOnceAfter401() async throws {
        MerchantStubProtocol.responder = { req in
            let path = req.url?.path ?? ""
            if path == "/merchant/auth/token/refresh" {
                return (200, jsonHeader, jsonBody(#"{"access_token":"acc2","refresh_token":"ref2","expires_in":1800}"#))
            }
            // /merchant/auth/me: 401 the first time, 200 once we hold acc2.
            if req.value(forHTTPHeaderField: "Authorization") == "Bearer acc2" {
                return (200, jsonHeader, jsonBody(#"""
                {"id":"u1","username":"boss","role":"owner","effective_role":"owner",
                 "merchant":{"id":"m1","code":"acme","name":"Acme","type":"company"},"entitlements":{}}
                """#))
            }
            return (401, jsonHeader, jsonBody(#"{"error":{"code":"hub.merchant.token_invalid","message":"expired"}}"#))
        }
        final class Box: @unchecked Sendable { var v: TokenPair? }
        let box = Box()
        let c = makeClient(access: "acc1", refresh: "ref1", onTokens: { box.v = $0 })
        let me = try await c.auth.me()
        XCTAssertEqual(me.username, "boss")
        XCTAssertEqual(box.v?.refreshToken, "ref2")
        let tokens = await c.currentTokens()
        XCTAssertEqual(tokens?.accessToken, "acc2")
        let paths = MerchantStubProtocol.calls.map { $0.url?.path }
        XCTAssertEqual(paths, ["/merchant/auth/me", "/merchant/auth/token/refresh", "/merchant/auth/me"])
    }
}
