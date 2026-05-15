# Changelog

## [1.2.0](https://github.com/safwatech/payhub-swift/compare/v1.0.0...v1.2.0) (2026-05-15)

### Features

* **client:** full merchant API surface — `auth`, `payLinks`, `reports`, `devices`, `payments`, `settlements`, `account`, `org`, `subMerchants` (incl. nested `users` + `apiKeys`).
* **models:** cursor-paginated `PaymentList`, `SettlementList`, `SettlementRows` envelopes.
* **errors:** typed `MerchantValidationError` and `MfaRequiredError`.
* **devices:** `DevicePlatform` enum on `devices.register`.
* **type renames vs 1.1**: `PaymentDetail` → `PaymentView`, `SettlementFile` → `Settlement`.

### Bug Fixes

* **client:** internal refresh-coalescing via Swift actor — drops the bespoke `refreshAccessToken` / `refreshTask` shims consumers carried through 1.0.x.

### Notes

This release replaces every `MerchantRawAPI` shim that the consumer iOS apps were carrying through the 1.0.x line — see the `payhub-merchant-ios` app's 0.4.0 release for the corresponding migration.
