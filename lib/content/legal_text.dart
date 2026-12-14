/// In-app legal copy for DateWise AI's Privacy Policy and Terms of Use, in
/// English (the governing text) and a Spanish translation. The hosted pages
/// (web/privacy.html, web/terms.html, web/privacy-es.html, web/terms-es.html)
/// are generated from this file by `dart run tool/legal_pages.dart`, so the
/// website matches the app (test/legal_pages_test.dart checks it).
///
/// Format: lines beginning with "# " render as section headings; everything
/// else is body text (see LegalScreen). A bullet's short "Label:" lead-in
/// (see [legalLeadIn]) is shown in bold, in the app and on the web pages.
///
/// The fair-use numbers come from [FairUse] (lib/config/fair_use.dart), the
/// same values the coach backend enforces (backend/wrangler.toml).
library;

import '../config/fair_use.dart';

/// The length of a bullet's bold "Label:" lead-in (up to and including the
/// colon), or 0 when it has none. Lead-ins are short; a colon later in a
/// sentence is not one.
int legalLeadIn(String bullet) {
  final colon = bullet.indexOf(':');
  return colon > 0 && colon <= 64 && colon + 1 < bullet.length ? colon + 1 : 0;
}

String _n(int n, String lang) => FairUse.format(n, lang);

const String kLegalLastUpdated = 'Last updated: November 23, 2026';
const String kLegalLastUpdatedEs = 'Última actualización: 23 de noviembre de 2026';

/// The Privacy Policy's own date: updated on its own on 2026-11-24 (the AI
/// consent step) and 2026-12-13 (voice conversations start with one tap; no
/// hold-to-talk). The Terms of Use keep [kLegalLastUpdated].
const String kPrivacyLastUpdated = 'Last updated: December 13, 2026';
const String kPrivacyLastUpdatedEs = 'Última actualización: 13 de diciembre de 2026';

// Before the coach model (CHAT_MODEL in backend/wrangler.toml) is switched from Meta's Llama to Gemma (or any other
// model or provider), update the "Service providers" bullets below (EN and ES), the AI disclosure in
// docs/appstore/metadata.md and the hosted pages, then regenerate (dart run tool/legal_pages.dart).
final String kPrivacyPolicy = '''
$kPrivacyLastUpdated

DateWise AI ("DateWise AI", "we", "us") provides an AI dating-coaching app with four AI coaches. This policy explains what information the app handles, how it is used, and your choices. DateWise AI is intended only for adults aged 18 and over.

# Information you provide
- No account: DateWise AI has no sign-in and no account. We do not collect your name, email address or password.
- Your coaching preferences: During setup you choose what you want help with, your coaching language and your coach, and you confirm you are 18 or older. These are used only to personalize the coaching.
- Coaching content: The messages you send to your AI coach, typed or spoken.
- Coach memory (optional, off by default): If you turn it on, a short note you write is sent with your messages so your coach can take it into account. You can view, edit or clear it in You › Coach memory.

# Information stored on your device
- Your conversations, preferences, weekly plan, progress counts and Coach memory note are stored locally on your device and are not uploaded to us.
- Natural coach voice (optional, iPhone and iPad): if you choose to download a coach's natural voice, the voice file (about 67 to 80 MB, plus a 6 MB word list for English voices) is stored in DateWise's own storage on your device and excluded from device backups. It is a public voice model, not your data. Remove it in You › Natural coach voice; deleting the app also removes it. You › Delete my data does not remove it.

# How we use information
- To provide AI coaching: your messages, your coaching preferences, your device's country setting (only when it is the US, Canada, Mexico or Spain, so the coach gives the right crisis lines) and (only when Coach memory is on) your note are sent to our AI processing provider to generate replies, which are returned to you.
- To operate, secure, and improve the app.
- We do not sell your personal information, do not use your messages to train AI models, and the app contains no advertising, analytics, or tracking.

# Your permission before anything is shared
- Asked first: before your first message is sent, the app asks whether you agree to share your messages (typed or spoken, as text), your coaching preferences, your country (US, Canada, Mexico or Spain only, for the right crisis lines) and, if Coach memory is on, your memory note with Cloudflare Workers AI, which runs Meta's Llama model, to write your coach's replies. Nothing is sent to the AI provider until you tap Agree. If you tap Not now, nothing is sent and the app asks again the next time you send a message.
- Withdrawing your permission: you can withdraw it at any time by turning off You › Privacy › Share messages with the AI provider. Nothing more is sent until you turn it on again, and your conversations stay on your device. You › Delete my data also withdraws it, and erases everything DateWise stored on your device. Messages already processed were not stored on our servers, so there is nothing further for us to delete.
- Photo coaching sends the photo you select to Cloudflare Workers AI when you tap Send for AI review. The app sends the image pixels, strips file metadata, and keeps new photo reviews only on the open photo-coach screen.

# Voice
- Voice mode uses Apple’s speech recognition on your iPhone to turn what you say into text during a voice conversation you start by tapping the talk button, while it is your turn to speak. Apple may process your audio when needed for your language; DateWise never receives or stores the audio, and only the resulting text is sent to your coach. To speak the coach’s reply, the reply text (not your audio) is sent to DateWise’s speech service, hosted on Railway, which renders it as audio and returns it to your device.
- The microphone is used only during a voice conversation you start with a tap, while it is your turn to speak: never while the coach speaks, and it stops when you end the conversation, type instead or leave the app. Voice features need your permission and can be turned off in your device settings.
- Natural coach voice: when you have downloaded a coach's natural voice, the coach's reply is turned into speech on your device by that voice. The reply text and the audio stay on your device for this and are not sent anywhere for it; if the natural voice cannot speak a sentence, your phone's own voice speaks it.

# How your messages are handled
- Messages are transmitted securely to our AI processing provider, processed to generate a reply, and the reply is returned to your device. They are processed transiently and are not stored on our servers. No conversation content is stored on our servers.
- Abuse protection: a one-way hash of your network identifier (your IP address, or the network block of an IPv6 address) is used for rate limiting and to protect the service from abuse. The IP address itself is not stored.

# Subscriptions
- DateWise Premium is purchased and managed through Apple. Apple processes the payment; we do not receive your payment details, your name or your Apple Account details.
- Subscription check: with each message, the app sends Apple's signed proof of your subscription (the StoreKit transaction) to our server. The server verifies it with Apple's certificates.
- Fair-use counts: to apply the fair-use limits in the Terms of Use, the server keeps anonymous counts of coach replies, keyed by a one-way salted hash of the subscription's transaction ID. These counts are not linked to your identity and contain no conversation content.
- Refunds: if Apple reports that a purchase was refunded or revoked, the server stores that status as a hash of the transaction ID, so the transaction is no longer accepted.
- Renewals and billing grace: if Apple reports a renewal or a billing grace period, the server stores the renewal and billing-grace end dates, keyed by a hash of the transaction ID, so chat keeps working until the new period reaches your device.

# Service providers
- Cloudflare (Workers AI, running Meta's Llama model) generates the AI coaching replies, only after you agree; inputs are processed to return a reply and are not used to train models.
- Apple processes subscriptions and provides speech recognition. On iPhone, Apple may process voice audio when needed for your language.
- Railway hosts DateWise’s speech service. To speak a coach’s reply, the reply text is sent to it so it can render the audio; it receives the reply text and Apple’s signed subscription proof (which it checks and does not store), but no audio from you and no account or identity details.
- GitHub (release downloads, a Microsoft company) serves the natural-voice files, only after you tap Download. Your device asks GitHub for the file, so GitHub sees your IP address and the usual connection details, as for any download. DateWise sends no account, identifier, message or audio with that request, and each file is checked against a fixed checksum before it is used. GitHub's own privacy statement applies to its handling of the request.
- Find a table (on first-date plans, iPhone and iPad) opens Apple Maps only when you tap it, with a general search for restaurants. DateWise sends no conversation content and no location; Apple Maps uses your device's own location settings. There is no booking inside the app. Apple Maps' own privacy policy applies to your search.
- These providers process data only to provide their service to us.

# Data retention and deletion
- On-device data remains until you delete it: You › Delete all conversations, You › Delete my data (erases everything DateWise stored on the device), or uninstalling the app. Deleting your data does not cancel your App Store subscription; to cancel it, go to Settings › [your name] › Subscriptions.
- Messages sent for a reply are not retained on our servers after processing.
- On our server: daily reply counts reset every day (00:00 UTC), monthly counts are kept for the current month only, and rate-limit entries are short-lived (about a minute). A refund or revocation status is kept, as a hash, only so the transaction stays refused. Renewal and billing-grace end dates are deleted 35 days after the paid period or grace period ends (for an expired subscription, 35 days after Apple's last notice).

# Security
All data in transit uses encrypted (HTTPS) connections. No method of transmission or storage is 100% secure, but we take reasonable measures to protect your information.

# International processing
Our providers may process information on servers located in various countries. By using the app you consent to this processing.

# Children
DateWise AI is for users aged 18 and older. We do not knowingly collect data from anyone under 18. If you believe a minor has used the app, contact us.

# Your choices
Your conversations and preferences stay on your device and you can delete them at any time in the app. Sharing your messages with our AI provider needs your permission, which you can withdraw at any time in You › Privacy › Share messages with the AI provider. Our server holds no conversation content and nothing linked to your identity. Depending on where you live, you may have rights to access, correct, or delete your personal information; email support@datewiseai.com.

# Changes to this policy
We may update this policy from time to time. We will revise the "Last updated" date above, and significant changes will be reflected in the app.

# Contact
Questions about privacy or this policy: support@datewiseai.com
Website: https://datewiseai.com
''';

final String kTermsOfService = '''
$kLegalLastUpdated

By using DateWise AI you agree to these terms. DateWise AI is for adults aged 18 and over.

# The service
DateWise AI provides AI-generated dating and profile coaching for informational and entertainment purposes.

# Not professional advice
Suggestions are automated and are not a substitute for professional relationship, psychological, legal, or medical advice. Suggestions are AI opinions, not guarantees; outcomes such as matches, dates, or responses are not promised.

# AI coaches
Ava, Ethan, Sofía and Diego are AI coaches, not people. Their portraits are AI-generated images of fictional coach characters; they do not depict real people.

# Subscription
Coaching chat requires DateWise Premium, an auto-renewable monthly subscription. The price is shown in the app before you buy. Payment is charged to your Apple Account at confirmation of purchase. The subscription renews automatically each month unless canceled at least 24 hours before the end of the current period. You can manage or cancel it any time in Settings › [your name] › Subscriptions. Coaching chat is available only with this paid subscription.

# Fair use
DateWise Premium includes generous everyday coaching for personal use. To keep the service fast and fair for everyone, each subscription includes up to ${_n(FairUse.dailyReplies, 'en')} coach replies a day and ${_n(FairUse.monthlyReplies, 'en')} a month, at most ${FairUse.perMinute} a minute and ${FairUse.concurrent} at a time. Typed and spoken messages count the same. You will see a notice in the chat when you are close to the daily or monthly limit. When a limit is reached, chat pauses until the next day (00:00 UTC) or the next month.

# Acceptable use
Don't send content you don't have the right to share, and don't use the service for unlawful purposes.

# Your content
You keep ownership of the content you submit. You grant us permission to process it solely to provide the service.

# Availability
The service may change or be unavailable at times and depends on third-party AI providers.

# Changes
We may update these terms; continued use means you accept the changes.

# Contact
Questions about these terms: support@datewiseai.com
''';

/// Spanish translation of [kPrivacyPolicy] (the English text governs).
final String kPrivacyPolicyEs = '''
$kPrivacyLastUpdatedEs

DateWise AI ("DateWise AI", "nosotros") ofrece una app de coaching de citas con cuatro coaches con inteligencia artificial (IA). Esta política explica qué información maneja la app, cómo se usa y qué opciones tienes. DateWise AI está dirigida únicamente a personas adultas de 18 años o más.

# Información que proporcionas
- Sin cuenta: DateWise AI no tiene inicio de sesión ni cuentas. No recopilamos tu nombre, tu correo electrónico ni contraseñas.
- Tus preferencias de coaching: al configurar la app eliges en qué quieres ayuda, tu idioma y tu coach, y confirmas que tienes 18 años o más. Solo se usan para personalizar el coaching.
- Contenido del coaching: los mensajes que envías a tu coach con IA, escritos o hablados.
- Memoria del coach (opcional, desactivada por defecto): si la activas, una nota breve que escribes se envía con tus mensajes para que tu coach la tenga en cuenta. Puedes verla, editarla o borrarla en Tú › Memoria del coach.

# Información guardada en tu dispositivo
- Tus conversaciones, preferencias, plan semanal, conteos de progreso y la nota de memoria del coach se guardan localmente en tu dispositivo y no se suben a nuestros servidores.
- Voz natural del coach (opcional, iPhone y iPad): si eliges descargar la voz natural de un coach, el archivo de voz (unos 67 a 80 MB, más una lista de palabras de 6 MB para las voces en inglés) se guarda en el almacenamiento propio de DateWise en tu dispositivo y se excluye de las copias de seguridad del dispositivo. Es un modelo de voz público, no tus datos. Quítala en Tú › Voz natural del coach; al borrar la app también se elimina. Tú › Eliminar mis datos no la quita.

# Cómo usamos la información
- Para darte coaching con IA: tus mensajes, tus preferencias de coaching, el país configurado en tu dispositivo (solo si es Estados Unidos, Canadá, México o España, para que el coach te dé las líneas de crisis correctas) y (solo si la memoria del coach está activada) tu nota se envían a nuestro proveedor de procesamiento de IA para generar las respuestas, que se te devuelven.
- Para operar, proteger y mejorar la app.
- No vendemos tu información personal, no usamos tus mensajes para entrenar modelos de IA y la app no contiene publicidad, analítica ni rastreo.

# Tu permiso antes de compartir nada
- Te lo preguntamos primero: antes de enviar tu primer mensaje, la app te pregunta si aceptas compartir tus mensajes (escritos o dichos en voz alta, como texto), tus preferencias de coaching, tu país (solo Estados Unidos, Canadá, México o España, para las líneas de crisis correctas) y, si la Memoria del coach está activada, tu nota con Cloudflare Workers AI, que ejecuta el modelo Llama de Meta, para escribir las respuestas de tu coach. No se envía nada al proveedor de IA hasta que tocas Aceptar. Si tocas Ahora no, no se envía nada y la app te lo vuelve a preguntar la próxima vez que envíes un mensaje.
- Retirar tu permiso: puedes retirarlo en cualquier momento desactivando Tú › Privacidad › Compartir mensajes con el proveedor de IA. No se envía nada más hasta que lo vuelvas a activar, y tus conversaciones se quedan en tu dispositivo. Tú › Eliminar mis datos también lo retira y borra todo lo que DateWise guardó en tu dispositivo. Los mensajes ya procesados no se guardaron en nuestros servidores, así que no hay nada más que debamos eliminar.
- El coach de fotos envía la foto que eliges a Cloudflare Workers AI cuando tocas Enviar para revisión con IA. La app envía los píxeles de la imagen, elimina los metadatos del archivo y conserva las nuevas revisiones solo en la pantalla del coach de fotos mientras está abierta.

# Voz
- El modo de voz usa el reconocimiento de voz de Apple en tu iPhone para convertir en texto lo que dices durante una conversación de voz que inicias tocando el botón para hablar, mientras es tu turno de hablar. Apple puede procesar tu audio cuando tu idioma lo necesita; DateWise nunca recibe ni guarda el audio, y solo el texto resultante se envía a tu coach. Para decir en voz alta la respuesta del coach, el texto de la respuesta (no tu audio) se envía al servicio de voz de DateWise, alojado en Railway, que lo convierte en audio y lo devuelve a tu dispositivo.
- El micrófono solo se usa durante una conversación de voz que inicias con un toque, mientras es tu turno de hablar: nunca mientras habla el coach, y se detiene cuando terminas la conversación, eliges escribir o sales de la app. Las funciones de voz necesitan tu permiso y puedes desactivarlas en la configuración de tu dispositivo.
- Voz natural del coach: cuando has descargado la voz natural de un coach, la respuesta del coach se convierte en voz en tu dispositivo con esa voz. Para esto, el texto de la respuesta y el audio permanecen en tu dispositivo y no se envían a ningún lado; si la voz natural no puede decir una frase, la dice la voz de tu teléfono.

# Cómo se manejan tus mensajes
- Los mensajes se transmiten de forma segura a nuestro proveedor de procesamiento de IA, se procesan para generar una respuesta y la respuesta vuelve a tu dispositivo. Se procesan de forma transitoria y no se guardan en nuestros servidores. No guardamos ningún contenido de tus conversaciones en nuestros servidores.
- Protección contra abusos: un hash unidireccional de tu identificador de red (tu dirección IP o, con IPv6, el bloque de red de la dirección) se usa para limitar la frecuencia de uso y proteger el servicio contra abusos. La dirección IP en sí no se guarda.

# Suscripciones
- DateWise Premium se compra y se administra a través de Apple. Apple procesa el pago; nosotros no recibimos tus datos de pago, tu nombre ni los datos de tu Cuenta de Apple.
- Verificación de la suscripción: con cada mensaje, la app envía a nuestro servidor la prueba firmada por Apple de tu suscripción (la transacción de StoreKit). El servidor la verifica con los certificados de Apple.
- Conteos de uso justo: para aplicar los límites de uso justo de los Términos de uso, el servidor guarda conteos anónimos de respuestas del coach, identificados por un hash unidireccional con sal del ID de transacción de la suscripción. Estos conteos no están vinculados a tu identidad y no contienen nada de tus conversaciones.
- Reembolsos: si Apple informa que una compra se reembolsó o revocó, el servidor guarda ese estado como un hash del ID de transacción, para que la transacción deje de aceptarse.
- Renovaciones y período de gracia de facturación: si Apple informa una renovación o un período de gracia de facturación, el servidor guarda las fechas de fin de la renovación y del período de gracia, con un hash del ID de transacción como clave, para que el chat siga funcionando hasta que el nuevo período llegue a tu dispositivo.

# Proveedores de servicios
- Cloudflare (Workers AI, que ejecuta el modelo Llama de Meta) genera las respuestas de coaching con IA, solo después de que aceptes; los datos se procesan para devolver una respuesta y no se usan para entrenar modelos.
- Apple procesa las suscripciones y ofrece el reconocimiento de voz. En el iPhone, Apple puede procesar el audio cuando tu idioma lo necesita.
- Railway aloja el servicio de voz de DateWise. Para decir en voz alta la respuesta de un coach, el texto de la respuesta se envía a ese servicio para generar el audio; recibe el texto de la respuesta y la prueba de suscripción firmada por Apple (que verifica y no guarda), pero no tu audio ni datos de tu cuenta o identidad.
- GitHub (descargas de versiones, una empresa de Microsoft) entrega los archivos de la voz natural, solo después de que toques Descargar. Tu dispositivo le pide el archivo a GitHub, por lo que GitHub ve tu dirección IP y los datos habituales de conexión, como en cualquier descarga. DateWise no envía con esa solicitud ninguna cuenta, identificador, mensaje ni audio, y cada archivo se comprueba con una suma de verificación fija antes de usarse. La declaración de privacidad de GitHub se aplica a cómo trata la solicitud.
- Buscar mesa (en los planes de primera cita, iPhone y iPad) abre Apple Maps solo cuando lo tocas, con una búsqueda general de restaurantes. DateWise no envía contenido de tus conversaciones ni tu ubicación; Apple Maps usa la configuración de ubicación de tu dispositivo. No hay reservas dentro de la app. La política de privacidad de Apple Maps se aplica a tu búsqueda.
- Estos proveedores procesan datos solo para prestarnos su servicio.

# Conservación y eliminación de datos
- Los datos del dispositivo se conservan hasta que los eliminas: Tú › Eliminar todas las conversaciones, Tú › Eliminar mis datos (borra todo lo que DateWise guardó en el dispositivo) o desinstalando la app. Eliminar tus datos no cancela tu suscripción del App Store; para cancelarla, ve a Configuración › [tu nombre] › Suscripciones.
- Los mensajes enviados para obtener una respuesta no se conservan en nuestros servidores después de procesarse.
- En nuestro servidor: los conteos diarios de respuestas se reinician cada día (00:00 UTC), los mensuales se conservan solo durante el mes en curso y los registros de límite de frecuencia duran poco (alrededor de un minuto). El estado de un reembolso o una revocación se conserva, como hash, solo para que la transacción siga rechazada. Las fechas de fin de la renovación y del período de gracia de facturación se eliminan 35 días después de que termine el período pagado o el período de gracia (si la suscripción venció, 35 días después del último aviso de Apple).

# Seguridad
Todos los datos en tránsito usan conexiones cifradas (HTTPS). Ningún método de transmisión o almacenamiento es 100 % seguro, pero tomamos medidas razonables para proteger tu información.

# Procesamiento internacional
Nuestros proveedores pueden procesar información en servidores ubicados en distintos países. Al usar la app, aceptas este procesamiento.

# Menores de edad
DateWise AI es para personas de 18 años o más. No recopilamos a sabiendas datos de menores de 18 años. Si crees que un menor usó la app, contáctanos.

# Tus opciones
Tus conversaciones y preferencias permanecen en tu dispositivo y puedes eliminarlas en cualquier momento desde la app. Compartir tus mensajes con nuestro proveedor de IA requiere tu permiso, que puedes retirar en cualquier momento en Tú › Privacidad › Compartir mensajes con el proveedor de IA. Nuestro servidor no guarda contenido de tus conversaciones ni nada vinculado a tu identidad. Según dónde vivas, puedes tener derecho a acceder, corregir o eliminar tu información personal; escríbenos a support@datewiseai.com.

# Cambios a esta política
Podemos actualizar esta política de vez en cuando. Cambiaremos la fecha de "Última actualización" de arriba, y los cambios importantes se reflejarán en la app.

# Contacto
Preguntas sobre privacidad o sobre esta política: support@datewiseai.com
Sitio web: https://datewiseai.com
''';

/// Spanish translation of [kTermsOfService] (the English text governs).
final String kTermsOfServiceEs = '''
$kLegalLastUpdatedEs

Al usar DateWise AI aceptas estos términos. DateWise AI es para personas adultas de 18 años o más.

# El servicio
DateWise AI ofrece coaching de citas y de perfil generado por inteligencia artificial, con fines informativos y de entretenimiento.

# No es asesoría profesional
Las sugerencias son automáticas y no sustituyen la asesoría profesional en relaciones, psicología, derecho o medicina. Son opiniones de una IA, no garantías; no se prometen resultados como matches, citas o respuestas.

# Coaches con IA
Ava, Ethan, Sofía y Diego son coaches con IA, no personas. Sus retratos son imágenes generadas por IA de personajes ficticios; no representan a personas reales.

# Suscripción
El chat de coaching requiere DateWise Premium, una suscripción mensual de renovación automática. El precio se muestra en la app antes de comprar. El pago se carga a tu Cuenta de Apple al confirmar la compra. La suscripción se renueva automáticamente cada mes, a menos que la canceles al menos 24 horas antes de que termine el período actual. Puedes administrarla o cancelarla en cualquier momento en Configuración › [tu nombre] › Suscripciones. El chat de coaching solo está disponible con esta suscripción de pago.

# Uso justo
DateWise Premium incluye coaching diario generoso para uso personal. Para que el servicio sea rápido y justo para todos, cada suscripción incluye hasta ${_n(FairUse.dailyReplies, 'es')} respuestas del coach al día y ${_n(FairUse.monthlyReplies, 'es')} al mes, con un máximo de ${FairUse.perMinute} por minuto y ${FairUse.concurrent} a la vez. Los mensajes escritos y hablados cuentan igual. Verás un aviso en el chat cuando estés cerca del límite diario o mensual. Al alcanzar un límite, el chat se pausa hasta el día siguiente (00:00 UTC) o el mes siguiente.

# Uso aceptable
No envíes contenido que no tengas derecho a compartir y no uses el servicio con fines ilegales.

# Tu contenido
Conservas la propiedad del contenido que envías. Nos das permiso para procesarlo únicamente para prestarte el servicio.

# Disponibilidad
El servicio puede cambiar o no estar disponible en ocasiones, y depende de proveedores de IA externos.

# Cambios
Podemos actualizar estos términos; si sigues usando el servicio, aceptas los cambios.

# Contacto
Preguntas sobre estos términos: support@datewiseai.com
''';
