# Apple integration workflow

Use separate App Store Connect signing and App Store Server API purchase credentials. Keep shared account credentials in the existing secret manager and grant each app repository only the secrets its workflow requires.

## App and catalog preflight

For a new app, record the approved bundle ID, Apple team, targets requiring provisioning, subscription group and product IDs before registering anything. For an existing app, retain its bundle ID, product IDs, subscription group and customer rights.

Copy `.github/workflows/apple-catalog-preflight.yml`, `tool/asc/catalog_preflight.mjs` and `tool/asc/apple_api_token.mjs` into the app repository. Call the local reusable workflow with the app's bundle ID, comma-separated subscription IDs and three App Store Connect API secrets. It reads the app record, subscription groups and subscription product states. It never registers or edits an identifier, product, price or agreement.

Use Apple's Bundle IDs and subscription catalog APIs for explicitly approved changes when the existing key has the necessary role. Confirm account agreements, app-record creation where the API lacks support, and purchase-key provisioning in the corresponding Apple interface. Keep registration/configuration a separate, approved job, with exact app identifiers. Validate the result with the read-only preflight before building.

## Test and build in separate stages

1. Run StoreKit Test locally or on already authorized CI. A simulator Xcode signed transaction exercises the native store lifecycle.
2. On a secure runner, reuse a fresh StoreKit Sandbox transaction or retrieve it from Apple using the existing In-App Purchase key and a transaction ID from a real test purchase. Recover from the Sandbox endpoint only. Keep purchase credentials, transaction IDs, and signed transactions out of arguments, logs, artifacts, and source.
3. Verify the signed payload, app, product, environment, revocation and expiry before invoking a live workflow. Use a bounded probe for the authorized staging endpoint.
4. Reuse the app's existing signing lane and provisioning profiles. Keep internal TestFlight uploads and App Store submissions separate. New registration, paid CI, credential revocation and public submission each require existing authorization.

DateWise can run the existing Ava verification with a valid `DW_TEST_JWS` or these repository secrets: `APPLE_IAP_KEY_ID`, `APPLE_IAP_ISSUER_ID`, `APPLE_IAP_KEY_P8`, and `APPLE_SANDBOX_TRANSACTION_ID`. The Apple API recovery verifies a current signed Sandbox purchase and passes the result directly to the probe in memory. After verifying headroom for both DateWise staging and the shared Cloudflare account, explicitly enable `ava_headroom_verified` to check two conversations, Kokoro rendering and WAV delivery. The default mode verifies the entitlement without inference. Neither mode creates a new purchase or persists the transaction.

## Smart Remote comparison

The audited RemoteOne source uses native StoreKit 2 on iPhone and Google Play BillingClient 8 on Android. Its local StoreKit test catalog contains Pro and Home, monthly and annual, and checkout is debug/Xcode-only. The release view can read or restore test entitlements. There is no RevenueCat SDK in the audited branch.

Direct StoreKit 2 removes a RevenueCat credential dependency if Apple's app record and products are available. It still requires Apple product setup, signing, verified lifecycle handling and Sandbox testing. RevenueCat can provide cross-store entitlement synchronization, hosted verification and operational tooling. If another RemoteOne branch uses it, inspect its customer IDs, product mappings, transfer and restore behavior, and entitlement delivery before changing it. Keep Google's billing and backend verification independent and unchanged. A native-only comparison does not authorize production checkout.

Apple Server API signing and signing an IPA are different permissions. StoreKit Test credentials cannot supply a production- or Sandbox-signed entitlement.

- [Apple Sandbox testing](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox)
- [App Store Server API subscription status](https://developer.apple.com/documentation/appstoreserverapi/get-all-subscription-statuses)
- [App Store Connect keys and integrations](https://appstoreconnect.apple.com/access/integrations/api)
