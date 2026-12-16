# Google Play review draft

This draft reflects the Android branch. Confirm the signed manifest, Google SDK disclosures, live Worker configuration, privacy policy and real network behavior before entering legal answers.

| Data | Purpose | Handling to verify |
| --- | --- | --- |
| Chat text, prompts, optional memory, goals and language | AI coaching | Consent before processing. Disclose messages and other user content. Verify provider retention and whether processing qualifies as ephemeral. |
| Selected photo | Optional profile feedback | File selection only. Verify image sanitization, consent and lack of content logging or storage by the Worker and AI provider. |
| Microphone audio and transcript | Optional hands-free input | The device speech service may process audio remotely. Treat voice recordings as potentially transmitted until verified. Coach speech synthesis runs locally. Verify foreground stop and denial on hardware. |
| Purchase history and tokens | Subscription checks, fraud prevention and usage limits | Google Play processes payment. The backend needs a private verifier. Keep tokens out of logs and analytics. Confirm stored hashes, billing status, counters and expiry rules. |
| Product activity and network identifiers | Usage accounting and abuse prevention | Confirm rate-limit keys, reset intervals, deletion and treatment of pseudonymous identifiers. |
| Conversations, settings and plan | Local continuity | Verify encryption, backup exclusions and deletion on Android. Local deletion does not cancel a Play subscription or erase provider records. |

Publish a public, accessible Android privacy policy in English and Spanish covering the developer identity, support contact, purposes, recipients, retention, deletion and opt-out. Existing Apple-specific text cannot certify Google Play practices. Confirm data sharing classifications and any service-provider exception separately. Verify TLS for all endpoints and SDKs. Do not mark security review complete based on source checks alone.

## Review packet

- Confirm the 18+ target audience, age gate, content rating questionnaire, generative AI reporting, moderation, child safety and applicable dating-category declarations. Verify no ads, account creation, tracking or unexpected SDK collection against the final package.
- Verify Play Billing product, base plan, US monthly price, local pricing and cancellation terms. Exercise purchase, restore, expiry, refund and revocation with authorized test accounts. Arrange reviewer access without bypassing paid access.
- Verify icon, feature graphic, phone and tablet screenshots with the owner. Check the merged permission list, target SDK, 16 KB native library compatibility, bundle delivery size, upload certificate fingerprint and chosen version code.
- Check the Play Console dashboard for production access. For a personal account created after November 13, 2023, enroll at least 12 genuine closed-track testers continuously for 14 days before applying for production. Keep feedback records. Automated device runs do not count. Never use a fabricated tester list.
- No public rollout or invitation is authorized by this packet.

[Google testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465) · [Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469) · [Test Lab quota](https://firebase.google.com/docs/test-lab/usage-quotas-pricing)

The bilingual privacy drafts require verified developer identity, provider retention periods, usage counter and deletion timelines, SDK and network review, and matching in-app disclosures before publication. Confirm how the four supported device regions are classified in Data Safety.
