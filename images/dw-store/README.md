# DateWise store image package (for owner approval)

Status: PENDING OWNER APPROVAL. Nothing here has been uploaded to App Store Connect, Google Play or White Glove.

Source: real screens of the DateWise app built from `main` e34ebae (the commit of internal TestFlight build 55399),
captured from the app's web review build (`DW_MOCK_AI`, `DW_FAKE_STORE`: offline demo coach and sample data) with
`tool/appstore_screenshots/capture.mjs` (unmodified capture logic, raw screens saved before framing). These are
screens of the real app code, not a device capture. The `voice` image is the exception: a real capture from the GitHub macOS iPhone simulator (ios-sim-release-e2e run 49408817837 on main e34ebae, raw in `source/`, hands-free voice mode); chat text is the demo coach's, and the Progress counts are sample data.

Contents
- `app-store/<en|es>/iphone-6.9/` 1320x2868 (required iPhone size), `iphone-6.5/` 1284x2778, `ipad-13/` 2064x2752 (the app supports iPad)
- `google-play/<en|es>/phone-1080x1920/`, `feature-graphic-1024x500.png` (per language), `icon-512x512.png`
- `captions.json` captions to approve (headline + one line), EN and Latin American ES
- `manifest.json` file, store, locale, size, caption, source screenshot, source build/commit, sha256
- `contact-sheet.jpg`, `previews/` (small JPEG of each image)
- `source/` raw simulator captures used for the voice images (phone sizes only; not used for iPad)
- `tools/compose.mjs` regenerates everything from raw screens

Rules applied: only verified features, no statistics or ratings, no price or trial claim, no Phase 2 features.
