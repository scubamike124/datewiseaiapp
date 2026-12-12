# DateWise AI 2.0.1 production handoff

Use the existing DateWise App Store record (Apple ID `6780110141`), bundle `com.datewise.datewiseAi` and monthly subscription `datewise_premium_monthly`. Version 2.0.1 gives the production candidate its own build-number sequence after the 2.0.0 staging upload 50312. Keep both builds on their intended backends.

## Review gates

- Verify production reports `chat-v7-cost-guard` on the production host and passes the no-entitlement and malformed-entitlement checks. Confirm the backend serves an entitled reply and photo review, then check purchase and restore on the production-pointing build. The pre-existing production deploy job targets an older commit. It is not the release candidate's Worker deployment.
- Confirm the hosted English and Spanish privacy notices match the photo-enabled source notices. Reconcile Photos or Videos in App Store Connect and the privacy manifest after confirming provider retention and whether uploaded photos can be linked to an identity. Verify the localized subscription product and required review screenshot in App Store Connect.
- Use [metadata.md](metadata.md) for English and Spanish copy, keywords, review notes, age rating and support details. Use the regenerated [Ava screenshot artifact](https://github.com/scubamike124/datewiseaiapp/actions/runs/48889566541/artifacts/16578380382) for the promotional images.
- Select the production IPA, attach the existing subscription if requested by App Store Connect, and select **Manually release this version** before sending to Apple. Record the submission ID, selected build and release option. Leave **Release This Version** for the owner after Apple approves.

## Amber White Glove handoff after owner release

Use the existing App Store listing as the destination for organic announcements and support. Record the release date, version and organic placement links. Use App Store Connect campaign links for placements that need attribution and compare campaign views, first-time downloads, trial starts if configured, subscriptions and proceeds using Apple’s reports. Establish a baseline before comparing the first seven and thirty days. Keep aggregate results in the operating report. Use Apple’s reporting definitions for each denominator and avoid treating unobserved conversions as zero. Reuse the approved Ava promo assets and localized copy. Keep iOS packaging and marketing infrastructure unchanged for this release.
