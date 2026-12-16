import 'app_localizations_en.dart';
import 'app_localizations_es.dart';

class PlayEnglish extends AppLocalizationsEn {
  @override
  String get storeUnavailable => 'Google Play is unavailable right now.';
  @override
  String get storeUnreachable => 'Could not reach Google Play.';
  @override
  String get noSubscriptionForAppleId =>
      'No active DateWise Premium subscription was found for this Google Play account.';
  @override
  String get priceFromAppStore => 'Price shown by Google Play';
  @override
  String paywallDisclosure(String perMonth, String price) =>
      '$perMonth. Google Play charges your account when you confirm. Your subscription automatically renews every month at $price until you cancel. Manage or cancel in Google Play under Payments & subscriptions.';
  @override
  String get paywallDisclosureNoPrice =>
      'Monthly subscription at the price shown by Google Play. Renews automatically until canceled in Google Play under Payments & subscriptions.';
  @override
  String get deleteMyDataNote =>
      'Deleting data does not cancel your Google Play subscription.';
  @override
  String get deleteMyDataBody =>
      'This erases your conversations, plan, progress, coach memory and settings on this device. DateWise will start again. Your subscription stays active until you cancel it in Google Play.';
  @override
  String get voiceQualityTip => 'Coach voices are included with DateWise.';
  @override
  String get voiceQualityBody =>
      'The four Supertonic 3 coach voices run on your device. No additional voice downloads are needed.';
}

class PlaySpanish extends AppLocalizationsEs {
  @override
  String get storeUnavailable =>
      'Google Play no está disponible en este momento.';
  @override
  String get storeUnreachable => 'No se pudo conectar con Google Play.';
  @override
  String get noSubscriptionForAppleId =>
      'No se encontró una suscripción activa a DateWise Premium en esta cuenta de Google Play.';
  @override
  String get priceFromAppStore => 'Precio indicado en Google Play';
  @override
  String paywallDisclosure(String perMonth, String price) =>
      '$perMonth. Google Play cobrará el importe al confirmar la compra. La suscripción se renueva automáticamente cada mes por $price hasta que la canceles. Adminístrala o cancélala en Pagos y suscripciones de Google Play.';
  @override
  String get paywallDisclosureNoPrice =>
      'Suscripción mensual al precio indicado en Google Play. Se renueva automáticamente hasta que la canceles en Pagos y suscripciones de Google Play.';
  @override
  String get deleteMyDataNote =>
      'Borrar tus datos no cancela tu suscripción de Google Play.';
  @override
  String get deleteMyDataBody =>
      'Se borrarán tus conversaciones, plan, progreso, memoria del coach y ajustes en este dispositivo. DateWise volverá a empezar. La suscripción seguirá activa hasta que la canceles en Google Play.';
  @override
  String get voiceQualityTip => 'DateWise incluye las voces de los coaches.';
  @override
  String get voiceQualityBody =>
      'Las cuatro voces Supertonic 3 funcionan en tu dispositivo. No necesitas descargar otras voces.';
}
