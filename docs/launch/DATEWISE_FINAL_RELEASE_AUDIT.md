# DateWise release audit

## Web and support

Live checks on December 16, 2026 confirmed that the production apex and its
English privacy and terms pages return HTTP 200 over valid HTTPS. The apex
still reports web version 1.0.0. Its `/app`, `/support.html`,
`/support-es.html`, and `/es/support.html` return HTTP 404. Both languages of
support and legal content returned the expected pages on the isolated Pages
support preview. The existing Lovable `/support.html` and `/es/support.html`
paths still return HTTP 404. Redirecting the DateWise apex or changing App
Store metadata cannot redirect an HTTPS request to a Lovable hostname.
Publishing at the original Lovable paths is the no-rebuild route.

The current app branch has all eight portrait assets for Ava, Ethan, Sofía,
and Diego. The source does not supply a browser purchase or entitlement
path, and disables browser voice and speech recognition. The Worker also
does not yet return the Pages preview origin in the live CORS preflight.
Flutter 3.47.9 compiled the current web source as JavaScript, reporting
compatibility warnings for an optional Wasm build. The resulting 2.0.1+100
preview passed the deployment inventory and 20 local Pages asset checks,
including byte comparisons for all eight original portraits. The artifact
has not been published. Consequently the staged browser shell does not certify live coaching,
subscriptions, hands-free Supertonic 3, or persisted conversation history.

## Production security

TLS validation passed for the public apex and support preview. The preview
serves HSTS, CSP, Permissions-Policy, Referrer-Policy, frame protection, and
nosniff headers. Those headers were absent on the tested production apex
responses. Public DNS still delegates to GoDaddy and the MX still points to
Microsoft 365. An authoritative zone export, effective WAF rules,
security alert delivery, and restoration were not verified from the
available account access. These checks require provider evidence before
production security can pass. OSV returned no known advisories for the 148
hosted Dart dependencies in the lockfile. GitHub reports Dependabot alerts
are disabled, and the available integration could not read secret or code
scanning alerts.

## Android readiness

| Area | Result and requirement |
| --- | --- |
| Identity and signing | The application ID is `com.datewise.ai`. A public Play lookup returned HTTP 404, which does not establish whether a private Play Console record exists. Confirm the existing app record and upload key. The Gradle release target falls back to debug signing without `key.properties`; an AAB intended for Play must use the authorized upload key. |
| Package policy | Verify the final bundle's merged manifest targets the API level required by Google Play when submitted. The Gradle file inherits `flutter.targetSdkVersion`. The current official policy lists API 36 for new apps and updates. Check 16 KB page alignment for packaged native libraries, the version code against Play Console, and the release manifest permissions. |
| Billing and coaching | The client uses the Flutter in-app purchase plugin, but the coaching Worker verifies Apple-signed transactions. Confirm the existing $19.99 product and base plan in Play Console, then implement server-side Google Play purchase verification and lifecycle handling. Verify purchase, restore, renewal, refund, cancellation, and cross-account isolation in an internal testing track. Do not grant coaching from a client purchase flag. |
| Voice and privacy | The Supertonic backend is iOS-only and its PCM plugin registers only on iOS. The Android app therefore does not meet the approved voice requirement. Verify original voice identities, audio focus, microphone lifecycle and locale behavior on Android once an equivalent path exists. The manifest disables backup and declares extraction rules. Test device transfer, deletion, and privacy behavior on hardware. |
| Store and release | Confirm Play Console access, internal testers, store assets, Data safety disclosure, content rating, and policy forms. Inspect a signed AAB and test all four coaches and both languages on real devices before requesting release authorization. |

No Android build or Play release was started.

- [Google Play target API requirements](https://developer.android.com/google/play/requirements/target-sdk)
- [Android 16 KB page-size guidance](https://developer.android.com/guide/practices/page-sizes)
