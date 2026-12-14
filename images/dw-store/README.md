# DateWise store image package v2 (for owner approval)

Status: PENDING OWNER APPROVAL. Nothing has been uploaded to App Store Connect, Google Play or White Glove.

Source: app code of main e34ebae (build 55399). The only repo additions are this folder and four `_shot` lines in
`integration_test/release_e2e_test.dart` (test-only) used to capture extra voice screens.

Real captures
- Voice images: real native-app screens from the GitHub macOS iPhone simulator (ios-sim-release-e2e run 49416201244, branch claude/dw-store-images; app code identical to main e34ebae). Speech recognition is scripted and the simulator cannot play the voices to you, so no audio is claimed. The top 110 px (empty safe-area band) is cropped.
- All other phone screens: real screens of the app code from the web review build (`DW_MOCK_AI`, `DW_FAKE_STORE`: offline demo coach, sample data). Not device captures.
- iPad: the app's own iPad layout from the same web build, panels cropped to their content (empty margins and tab bar removed), arranged three-up. There is no iPad simulator capture (the workflow only boots an iPhone), so there is no voice screen on iPad.

Design: brand tones sampled from `assets/icon/app_icon.png` (indigo field, pink/magenta heart) over a brighter violet-to-pink gradient, white headlines (contrast on the headline zone: about 8:1 or better against #5E2796, 6:1 or better at the lowest text position), pink/violet frame ring and badge, gold kept in the app UI. Newsreader headings, Inter body.

Spanish verification: all Spanish images were inspected. UI chrome is Spanish (tabs, buttons, placeholders); the coach shown is Sofía (chat, voice) or Diego (voice 2). The Coaches picker shows all four coaches by design (Ava and Ethan carry the "English" chip). The Spanish Home/plan screen was DROPPED: it shows Ava's portrait (`Coaches.featured` is fixed in `home_screen.dart`) beside Sofía's text, an app inconsistency to report to Lovable. The Spanish welcome screen was dropped for the same reason.

Counts (see manifest.json `counts`)
- App Store iPhone 6.9in 1320x2868: EN 7, ES 6. iPhone 6.5in 1284x2778: EN 7, ES 6. iPad 13in 2064x2752: EN 3, ES 2.
- Google Play phone 1080x1920: EN 7, ES 6. Feature graphic 1024x500: EN 1, ES 1. Icon 512x512: 1 (existing, unchanged).

Files: `captions.json` (to approve), `manifest.json` (file, store, locale, size, caption, source, build/commit, sha256), `FEATURE_VERIFICATION.md`, `contact-sheet.jpg`, `previews/`, `tools/compose.mjs`, `tools/capture_raw.mjs`.
