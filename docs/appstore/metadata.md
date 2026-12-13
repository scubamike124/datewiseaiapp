# DateWise AI 2.0.0: App Store metadata

Existing App Store record: **DateWise AI - Dating Coach**, Apple ID `6780110141`,
bundle id `com.datewise.datewiseAi`. Version 2.0.0 is an update to that app:
do **not** create a new app record.

Everything here describes what the v2 app actually does. There are no
statistics, ratings, testimonials or results claims; keep it that way.

Items marked **OWNER** need the owner's decision or confirmation.
The ordered owner steps, with every answer filled in, are in
[SUBMISSION_READY.md](SUBMISSION_READY.md); it is also the copy-paste source
for the App Review notes.

Locales: English (U.S.) is the primary language. Spanish text is written for
**Spanish (Mexico)**; it can be copied to Spanish (Spain) if the owner wants
both. The app's interface follows the device language (English or Spanish)
and can be changed in You › Language; Ava and Ethan coach in English, Sofía
and Diego in Spanish.

---

## 1. App information

| Field | English (U.S.) | Spanish (Mexico) |
|--|--|--|
| Name (≤30) | DateWise AI | DateWise AI |
| Subtitle (≤30) | Your AI dating coach | Tu coach de citas con IA |
| Primary category | Lifestyle | Lifestyle (Estilo de vida) |
| Secondary category | none (optional: Social Networking is **not** recommended; the app has no social features) | |
| Support URL | `https://datewise-legal.lovable.app/support.html` (customer support page: contact email, subscription, refunds, restore, AI permission and data deletion; generated from `lib/content/support_text.dart`) | `https://datewise-legal.lovable.app/support-es.html` if a per-language Support URL is used, otherwise the same |
| Marketing URL (optional) | Leave blank (optional field; `datewiseai.com`'s home page is not published from this branch) | same |
| Privacy Policy URL | `https://datewise-legal.lovable.app/privacy-policy` (hard-coded in the app, `lib/app_links.dart`; it must serve the v2 text, "Last updated: November 23, 2026", before submission: see "Where the legal pages are hosted" below) | same |
| Copyright | **OWNER:** `2026 <legal owner name>` | same |

**Where the legal pages are hosted (2026-11-24).** The owner published the four
v2 pages on Lovable, and the app and App Store Connect use these URLs:

| Page | URL |
|---|---|
| Privacy Policy (EN) | `https://datewise-legal.lovable.app/privacy-policy` |
| Terms of Use (EN) | `https://datewise-legal.lovable.app/terms-of-service` |
| Política de privacidad (ES) | `https://datewise-legal.lovable.app/privacy-es.html` |
| Términos de uso (ES) | `https://datewise-legal.lovable.app/terms-es.html` |
| Support (EN) | `https://datewise-legal.lovable.app/support.html` (to publish, 2026-11-24) |
| Soporte (ES) | `https://datewise-legal.lovable.app/support-es.html` (to publish, 2026-11-24) |

Checked live on 2026-11-24: all four return 200, and their text matches
`web/privacy.html`, `web/terms.html`, `web/privacy-es.html` and
`web/terms-es.html` from `main` word for word ("Last updated: November 23,
2026"). The only addition is Lovable's "Edit with Lovable" badge on the two
English pages. No DNS change is needed. `https://datewiseai.com/privacy-policy`
still serves the old June 2026 policy, so it is no longer used. If the legal
text changes, regenerate the `web/` pages and republish them on Lovable.

Name note: the store record is currently named "DateWise AI - Dating Coach".
Changing it to "DateWise AI" is optional; the subtitle carries "dating coach".

### Promotional text (≤170, can change without a new build)

**EN** (145 chars)
> Meet four AI dating coaches: Ava and Ethan in English, Sofía and Diego in Spanish. Get help with your profile, your messages and your first date.

**ES** (149 chars)
> Conoce a cuatro coaches de citas con IA: Ava y Ethan en inglés, Sofía y Diego en español. Recibe ayuda con tu perfil, tus mensajes y tu primera cita.

### Keywords (≤100 bytes, comma separated, no spaces)

**EN** (96): `advice,openers,profile,bio,first date,texting,flirting,conversation,relationship,match,tips,chat`

**ES** (97 bytes): `consejos,ligar,primer mensaje,perfil,biografía,primera cita,conversación,pareja,amor,match,chat`

(Do not repeat the app name or category in keywords; Apple ignores them.
Do not add competitor or other app names.)

### Description (≤4000 characters per locale)

**EN**

> Meet Ava, the featured AI coach in DateWise. Get practical help with your dating profile, messages and first dates. Choose from four coaches and switch any time.
>
> FOUR AI COACHES
> • Ava: a direct, supportive confidence coach (English)
> • Ethan: a practical, laid-back strategy coach (English)
> • Sofía: a warm, motivating confidence coach (Spanish)
> • Diego: a practical, honest relationship coach (Spanish)
> Switch coaches any time. Each coach keeps its own conversations on your device.
>
> WHAT YOU CAN DO
> • Improve your dating profile and bio, and choose a photo for AI feedback
> • Get openers and replies you can adapt to your own words
> • Work out what to say when a conversation stalls
> • Plan a first date that is simple and safe
> • Follow a short weekly plan and see your progress
>
> VOICE PRACTICE
> Tap the microphone once and talk with your coach naturally: it answers when you pause and listens again, hands-free. Apple’s speech recognition turns your voice into text (Apple may process audio when needed for your language); only the text of your message is sent to your coach, and the coach’s reply text is sent to DateWise’s speech service to be spoken.
>
> PRIVACY
> • No account and no sign-in
> • Conversations, your plan and progress are stored on your device
> • Your messages are sent to our AI provider only to generate a reply
> • Coach memory is off unless you turn it on
> • No ads, no analytics, no tracking
> • Delete your conversations or all your data from the You tab
>
> IMPORTANT
> DateWise AI is for adults 18+. The coaches are AI, not people, and they can make mistakes. Their advice is not professional, medical, legal or mental health advice. Always meet new people in public places and put your safety first.
>
> DATEWISE PREMIUM
> Chatting with the coaches requires DateWise Premium, an auto-renewing monthly subscription ($19.99/month in the U.S.; local prices vary). Payment is charged to your Apple Account at confirmation of purchase. The subscription renews automatically unless canceled at least 24 hours before the end of the current period. Manage or cancel it in Settings › [your name] › Subscriptions.
>
> Fair use: DateWise Premium includes generous everyday coaching for personal use, up to 150 coach replies a day and 1,500 a month (at most 12 a minute and 2 at a time). Typed and spoken messages count the same. You will see a notice in the chat when you are close to a limit. When a limit is reached, chat pauses until the next day (00:00 UTC) or the next month.
>
> Terms of Use: https://datewise-legal.lovable.app/terms-of-service
> Privacy Policy: https://datewise-legal.lovable.app/privacy-policy

**ES**

> Conoce a Ava, la coach destacada de DateWise. Recibe ayuda práctica con tu perfil, tus mensajes y tus primeras citas. Elige entre cuatro coaches con IA y cambia cuando quieras.
>
> CUATRO COACHES CON IA
> • Ava: coach de autoconfianza, directa y comprensiva (inglés)
> • Ethan: coach de estrategia, práctico y relajado (inglés)
> • Sofía: coach de autoconfianza, cálida y motivadora (español)
> • Diego: coach de relaciones, práctico y honesto (español)
> Cambia de coach cuando quieras. Cada coach guarda sus propias conversaciones en tu dispositivo.
>
> QUÉ PUEDES HACER
> • Mejorar tu perfil y tu biografía, y elegir una foto para recibir comentarios con IA
> • Recibir primeros mensajes y respuestas que puedes adaptar a tus palabras
> • Saber qué escribir cuando una conversación se enfría
> • Planear una primera cita sencilla y segura
> • Seguir un plan semanal corto y ver tu progreso
>
> PRÁCTICA POR VOZ
> Toca el micrófono una vez y habla con tu coach de forma natural: responde cuando haces una pausa y vuelve a escuchar, sin usar las manos. El reconocimiento de voz de Apple convierte tu voz en texto (Apple puede procesar el audio cuando tu idioma lo necesita); solo se envía a tu coach el texto de tu mensaje, y el texto de la respuesta se envía al servicio de voz de DateWise para decirla en voz alta.
>
> PRIVACIDAD
> • Sin cuenta y sin inicio de sesión
> • Tus conversaciones, tu plan y tu progreso se guardan en tu dispositivo
> • Tus mensajes se envían a nuestro proveedor de IA solo para generar la respuesta
> • La memoria del coach está apagada salvo que la actives
> • Sin anuncios, sin analíticas, sin rastreo
> • Borra tus conversaciones o todos tus datos desde la pestaña Tú
>
> IMPORTANTE
> DateWise AI es para mayores de 18 años. Los coaches son IA, no personas, y pueden equivocarse. Sus consejos no son asesoría profesional, médica, legal ni de salud mental. Conoce a personas nuevas siempre en lugares públicos y prioriza tu seguridad.
>
> DATEWISE PREMIUM
> Para chatear con los coaches necesitas DateWise Premium, una suscripción mensual con renovación automática (US$19.99 al mes en EE. UU.; el precio local puede variar). El pago se carga a tu Cuenta de Apple al confirmar la compra. La suscripción se renueva automáticamente salvo que la canceles al menos 24 horas antes de que termine el período actual. Adminístrala o cancélala en Configuración › [tu nombre] › Suscripciones.
>
> Uso justo: DateWise Premium incluye coaching diario generoso para uso personal, hasta 150 respuestas del coach al día y 1500 al mes (con un máximo de 12 por minuto y 2 a la vez). Los mensajes escritos y hablados cuentan igual. Verás un aviso en el chat cuando estés cerca de un límite. Al alcanzar un límite, el chat se pausa hasta el día siguiente (00:00 UTC) o el mes siguiente.
>
> Términos de uso: https://datewise-legal.lovable.app/terms-es.html
> Política de privacidad: https://datewise-legal.lovable.app/privacy-es.html

### What's New in 2.0.0 (≤4000; EN 171, ES 180 characters)

**EN**
> DateWise AI 2.0 is a full redesign: four AI coaches (two in English, two in Spanish), voice practice, a weekly plan, and DateWise Premium, one simple monthly subscription.

**ES**
> DateWise AI 2.0 es un rediseño completo: cuatro coaches con IA (dos en inglés y dos en español), práctica por voz, un plan semanal y DateWise Premium, una sola suscripción mensual.

---

## 2. Age rating questionnaire (App Store Connect › App Information › Age Rating)

Target result: **18+** (Apple's current top tier; older App Store Connect
versions call it 17+). The app is a dating coach for adults and has an 18+
confirmation in onboarding.

| Question | Answer |
|--|--|
| **Dating and Relationships** | **Yes** (new descriptor, required for new declarations from 2026-11-16 and for every app by 2027-01-12. The coaches give dating advice and practice role-play is a generated romantic exchange. Apple: apps with this descriptor get a minimum rating of **18+**, which matches the 18+ Terms) |
| Shared location | No |
| Parental controls | No |
| Age assurance | No (the app asks users to confirm they are 18+; it does not verify age) |
| Unrestricted web access | No (links open only the privacy policy, terms, support email and an Apple Maps search) |
| User-generated content | No (no content is shared with other users) |
| Messaging and chat (with other people) | No (chat is with an AI coach only) |
| Advertising | No |
| Cartoon or fantasy violence / realistic violence / prolonged graphic violence | None |
| Profanity or crude humor | Infrequent/Mild (the AI may echo the user's language) |
| Mature or suggestive themes | **Frequent/Intense** (dating and relationships are the subject of the app) |
| Horror/fear themes | None |
| Medical or treatment information | None |
| Alcohol, tobacco or drug use or references | Infrequent/Mild (first-date suggestions can mention cafés or bars) |
| Simulated gambling / contests / loot boxes | None / No |
| Sexual content or nudity / graphic sexual content | None |
| Health or wellness topics | No |
| Override to a higher rating | Not needed with "Dating and Relationships: Yes" (18+ directly). If App Store Connect still calculates below 18+, choose the 18+ override: the Terms set 18 as the minimum age |

AI disclosure: in "App Review Information" notes (below) state that the app
generates AI content and that coaches are clearly labelled as AI.

---

## 3. App Privacy (nutrition label)

Matches `ios/Runner/PrivacyInfo.xcprivacy`. App Store Connect › App Privacy.

**Do you or your third-party partners collect data from this app?** Yes.

| Data type | Collected | Linked to the user's identity | Used for tracking | Purposes |
|--|--|--|--|--|
| User Content › Other User Content (chat messages, optional coach memory note, coaching goals and language) | Yes | No | No | App Functionality |
| Purchases › Purchase History (the App Store-signed StoreKit transaction, sent with each message and verified on the server with Apple's certificates; a refund or revocation status is stored as a hash of the transaction ID; with App Store Server Notifications on, the renewal and billing-grace end dates are stored, keyed by a hash, and deleted 35 days after the paid or grace period ends) | Yes | No | No | App Functionality |
| Usage Data › Product Interaction (anonymous counts of coach replies for the fair-use limits, keyed by a one-way salted hash of the transaction ID; daily counts reset daily, monthly counts are kept for the current month) | Yes | No | No | App Functionality |
| User Content › Photos or Videos (one photo the user selects and explicitly sends to Cloudflare Workers AI, processed for feedback) | Confirm classification before submission | Review which identifiers accompany the upload | No tracking in the app | App Functionality |
| Everything else (Contact Info, Health, Financial Info, Location, Sensitive Info, Contacts, Browsing/Search History, Identifiers, other Usage Data, Diagnostics, Audio Data, Other) | No | | | |

The three confirmed types in the manifest are **Data Not Linked to You**: User Content, Purchases, Usage
Data. Confirm the Photos or Videos classification before submitting the photo-enabled build.

- The photo screen sends a re-encoded image after explicit consent and keeps the
  result on the open screen. The request also carries the StoreKit entitlement.
  Confirm Cloudflare's applicable retention and access settings, then apply
  Apple's real-time processing and identity-linkage definitions to Photos or
  Videos. Align App Store Connect, `ios/Runner/PrivacyInfo.xcprivacy`, and the
  hosted EN/ES privacy pages with the decision before submission.
- Network identifier: a one-way hash of the IP address (or IPv6 network
  block) is used only for rate limiting and abuse protection, and the
  rate-limit entries last about a minute; the IP address itself is not
  stored. The privacy policy discloses it. It is not declared as a collected
  type because it is not retained beyond that short window and is never
  linked to the user. **OWNER:** confirm this reading when you fill in App
  Privacy.
- Audio: iOS speech recognition is Apple's framework and is not forced on-device
  (the recognizer does not set `requiresOnDeviceRecognition`; `speech_service.dart`),
  so Apple may process audio, as the Info.plist says. DateWise never receives or
  stores audio, so Audio Data is not declared. The coach's reply text, with Apple's signed
  subscription proof (`X-DateWise-Entitlement`, checked and not stored), is sent to the
  Kokoro speech host (Railway) to render audio: it is covered by User Content (chat
  messages) and Purchases, and the privacy policy names Railway as a service provider.
- Natural coach voice (on-device, optional): the voice files are downloaded from GitHub release assets
  (github.com / objects.githubusercontent.com) after the person taps Download. The request carries no
  account, identifier, message or audio, so nothing new is collected by DateWise and no App Privacy answer
  changes; GitHub sees the device's IP address like any download, and the privacy policy says so. Speech is
  made on the device. Privacy manifest: File timestamp C617.1 declared (voice-pack file checks and the
  sherpa-onnx framework); see the comment in `PrivacyInfo.xcprivacy`. **OWNER:** the Kokoro/Railway sentence
  above is out of date (Apple voices only since #81) and was left unchanged here.
- Model provider wording: the policy and the AI disclosure name Cloudflare Workers AI
  running Meta's Llama. Update both (and regenerate the hosted pages) before
  `CHAT_MODEL` is switched to Gemma or any other model.
- If a future version collects gender, age, orientation or city in the
  profile, add Sensitive Info / Coarse Location and update the manifest.

---

## 4. App Review Information

- Sign-in required: **No** (the app has no accounts). Leave the demo account blank.
- Contact: **OWNER** name, phone, email.
- Notes (paste; [SUBMISSION_READY.md](SUBMISSION_READY.md) step 14 links here):

> DateWise AI is an AI dating coach for adults (18+). There is no account or sign-in.
>
> HOW TO TEST
> 1. Launch the app, tap Get started, choose goals and a coaching language, confirm you are 18 or older, and pick a coach.
> 2. Chat requires the auto-renewable subscription "DateWise Premium" (datewise_premium_monthly, 1 month). Tap any coach's chat button or "Talk to <coach>", then Subscribe, and complete the purchase with a Sandbox Apple Account. No DateWise account is needed.
> 3. After purchase, send a message such as "Give me a strong opener". The reply is generated by AI.
> 4. Voice: on Home or in Chat, tap the microphone button once and speak; pausing ends your turn and the coach answers aloud, then listens again (tap to interrupt). Apple's speech recognition turns the voice into text (Apple may process audio when needed for the language); the app asks for microphone and speech recognition permission at that moment.
> 5. Restore Purchases is on the paywall and in the You tab. Delete my data is in the You tab.
>
> AI DISCLOSURE
> All four coaches (Ava, Ethan, Sofía, Diego) are AI and are labelled "AI coach" throughout the app. Replies are generated by a large language model (Meta Llama 3.3 70B on Cloudflare Workers AI) through our backend; only the message text, the chosen goals and language, and an optional memory note the user writes are sent, to generate the reply. The app states that advice is not professional advice. Messages are not used to train models.
> On first message the app asks permission to share messages with its AI provider (Cloudflare Workers AI, Meta Llama).
>
> AGE
> Onboarding asks users to confirm they are 18 or older; users who say they are under 18 cannot continue.
>
> FAIR USE
> DateWise Premium has fair-use limits, disclosed on the paywall, in the description and in the Terms of Use: up to 150 coach replies a day and 1,500 a month, at most 12 a minute and 2 at a time. Sandbox purchases (App Review and TestFlight) have a smaller limit of 20 replies a day. A notice appears near the limit.
>
> FIND A TABLE
> Find a table opens Apple Maps; no in-app booking.
>
> OTHER
> No ads, no analytics, no tracking. Encryption: HTTPS only (exempt).

- Attachment: optional screen recording of the purchase flow in sandbox (helps review of subscriptions).

---

## 5. In-app purchase: subscription metadata

Create in App Store Connect › Monetization › Subscriptions (must match
`ios/Runner/DateWise.storekit` and `lib/services/store_service.dart`).

| Field | Value |
|--|--|
| Subscription group reference name | DateWise Premium |
| Group display name (EN / ES) | DateWise Premium / DateWise Premium |
| Product reference name | DateWise Premium Monthly |
| Product ID | `datewise_premium_monthly` (cannot be changed or reused later) |
| Duration | 1 month |
| Price | USD 19.99 (Tier equivalent; let Apple set other storefronts or set manually) |
| Introductory offer / free trial | None |
| Family Sharing | Off |
| Availability | All storefronts where the app is sold |
| Display name (≤35) EN | DateWise Premium Monthly |
| Description (≤55) EN | Chat and voice coaching with all four AI coaches. |
| Display name ES | DateWise Premium Mensual |
| Description ES | Coaching por chat y voz con los cuatro coaches con IA. |
| Review screenshot | Required: a screenshot of the paywall on an iPhone (any supported size, e.g. 1320x2868). Capture it from a TestFlight or simulator build so it shows the real StoreKit price, without the "Review build" note that only the web review build shows. |
| Review notes | "Unlocks chat and voice with the AI coaches. Testable with a Sandbox Apple Account; no app account needed. Fair use: up to 150 coach replies a day and 1,500 a month (Sandbox: 20 a day), at most 12 a minute and 2 at a time." |

The first subscription must be submitted **together with** app version 2.0.0
(select it under "In-App Purchases and Subscriptions" on the version page).

---

## 6. Export compliance

- `ITSAppUsesNonExemptEncryption` = NO is set in `ios/Runner/Info.plist`, so
  App Store Connect will not ask per build.
- If asked: "Does your app use encryption?" **Yes, only standard encryption
  through Apple's operating system (HTTPS/TLS)** → qualifies for the exemption;
  no proprietary or non-standard encryption; no export compliance documents
  needed. (Answer as "None of the algorithms mentioned above" / exempt,
  depending on how the current form words it.)

---

## 7. Screenshots

Generated from the web review build by `tool/appstore_screenshots/generate.sh`
(one command; see `checklist.md`). Files:
`docs/appstore/screenshots/{en,es}/{6.9,6.5,ipad-13}/NN-name.png`

| # | File | EN headline / caption | ES headline / caption |
|--|--|--|--|
| 1 | 01-coaches | Choose your AI dating coach / Four coaches, in English and Spanish | Elige tu coach de citas con IA / Cuatro coaches, en inglés y en español |
| 2 | 02-home | A simple plan for your week / Profile, conversations and first dates | Un plan sencillo para tu semana / Perfil, conversaciones y primeras citas |
| 3 | 03-chat | Know what to say next / Example chat: openers and replies you can adapt | Sabrás qué escribir / Chat de ejemplo: primeros mensajes y respuestas a tu medida |
| 4 | 04-coach | Honest, practical advice / From an AI dating coach, not a person (Welcome screen) | Coaches en español / Sofía y Diego te ayudan en tu idioma (Diego's chat) |
| 5 | 05-privacy | Your data, your controls / Coach memory is off unless you turn it on | Tus datos, tu control / La memoria del coach está apagada salvo que la actives |

Sizes (Apple's "Screenshot specifications", App Store Connect Help,
checked 2026-11-23):

| Set | Pixels | Apple's display class | Required |
|--|--|--|--|
| `6.9` | 1320x2868 | iPhone 6.9" | Yes (or 6.5") |
| `6.5` | 1284x2778 | iPhone 6.5" | Fallback for 6.9" |
| `ipad-13` | 2064x2752 | iPad 13" | Yes: the app runs on iPad (`TARGETED_DEVICE_FAMILY = 1,2`) |

App Store Connect scales these down for smaller iPhones and iPads. The iPad
set shows the app's own iPad layout (1032x1376 points at 2x: wider columns,
taller portraits), not a stretched phone screen.

Honesty: the chats are example conversations produced by the review build's
offline demo coach; the chat caption says "Example chat" / "Chat de
ejemplo". Each coach is shown as a still portrait labelled "AI coach"; no
screenshot shows or implies live video or a real person.
The web review build's "Review build" paywall note never appears in these
five screens.

The screenshots in `docs/appstore/screenshots/` are **final**: they show the
owner-approved portraits (PR #40, merged as `de430f7` on 2026-11-23; same
sizes, RGB without alpha). Regenerate only if the portraits change.
