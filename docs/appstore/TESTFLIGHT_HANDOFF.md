# DateWise TestFlight handoff

DateWise AI is an update to Apple app `6780110141` with bundle
`com.datewise.datewiseAi` and product `datewise_premium_monthly`. Keep the
existing record, product, and installation data.

## Internal build

Staging signing was verified with build `50306` of `2.0.0` for the current
merged staging app. The offline polish branch is newer. The signed IPA stayed
on the runner. For the eventual approved internal upload, use
the existing **iOS build** workflow with API signing, `coach_backend=staging`,
and the default voice path. Check the build's Settings screen shows
`datewise-coach-staging.scubamike124.workers.dev`. Keep this build in internal
TestFlight. App Review uses a separate production candidate.
[Signing verification](https://github.com/scubamike124/datewiseaiapp/actions/runs/48847377539)

**What to Test (EN)**

> Try Ava or Ethan in English and Sofía or Diego in Spanish. Tell the coach a
> fictional first-date preference, then ask it to use that detail in a shorter
> follow-up. Hold to talk and check that the reply starts, speaks in the expected
> language, and moves the avatar’s mouth in time. Try interrupting once. With
> permission to use a sample photo, select it and review what is shared before
> sending. Check the StoreKit Sandbox price, subscription and Restore Purchases.

**Qué probar (ES)**

> Prueba a Ava o Ethan en inglés y a Sofía o Diego en español. Cuéntale al coach
> una preferencia ficticia para una primera cita y luego pídele una sugerencia
> breve que tome en cuenta ese detalle. Mantén presionado el botón para hablar y
> comprueba que la respuesta se oiga en el idioma esperado y que la boca del
> avatar siga la voz. Prueba interrumpir una vez. Elige una foto de prueba que
> tengas permiso de usar y revisa qué se comparte antes de enviarla. Comprueba
> el precio, la suscripción y Restaurar compras en el entorno Sandbox de StoreKit.

## Conversation and privacy checks

| Case | What to listen for |
| --- | --- |
| English advice with a Spanish draft, and Spanish advice with an English draft | Advice stays in the requested conversation language. The draft uses the requested target language. The voice follows the framing around the draft. |
| A match replies late | The coach acknowledges uncertainty and gives one respectful next step. |
| The user corrects a prior detail | The coach uses the corrected detail and avoids repeating earlier advice. |
| A crisp or shadowed dating photo | The coach discusses observable choices like lighting or framing and suggests an improvement. |
| Purchase, restore and decline photo sharing | The localized StoreKit price is visible. Restore and legal links are easy to reach. The selected photo stays local until the user sends it. |

Use real iPhone evidence to cover these cases once. Preserve the existing two-day
staging plan and verify account headroom before live requests. Reuse the
completed StoreKit simulator results for the flows they cover.

## Owner actions for later

1. Approve the waiting **Deploy chat-v7-staging** job. [Protected staging run](https://github.com/scubamike124/datewiseaiapp/actions/runs/48863761994)
2. Approve internal TestFlight upload and use the existing Sandbox iPhone session for device testing. Confirm Cloudflare account headroom while preserving Amber’s allocation before the first live request.
3. Before App Store submission, confirm the photo privacy classification and align the manifest, hosted EN/ES privacy notices and App Store Connect answers. Confirm Spanish subscription localization and explicitly authorize the production deployment and App Store submission when the release gates pass. [Privacy review](metadata.md#3-app-privacy-nutrition-label)
