// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'DateWise AI';

  @override
  String get back => 'Atrás';

  @override
  String get continueAction => 'Continuar';

  @override
  String get cancel => 'Cancelar';

  @override
  String get close => 'Cerrar';

  @override
  String get save => 'Guardar';

  @override
  String get delete => 'Eliminar';

  @override
  String get clear => 'Borrar';

  @override
  String get retry => 'Reintentar';

  @override
  String get languageNameEn => 'Inglés';

  @override
  String get languageNameEs => 'Español';

  @override
  String get coachesForEn => 'Coaches: Ava y Ethan';

  @override
  String get coachesForEs => 'Coaches: Sofía y Diego';

  @override
  String coachChip(String name, String language) {
    return '$name · coach con IA · $language';
  }

  @override
  String coachAiLabel(String language) {
    return 'Coach de citas con IA · $language';
  }

  @override
  String get coachAiLabelShort => 'Coach con IA';

  @override
  String coachPortrait(String name) {
    return 'Retrato de $name, coach con IA';
  }

  @override
  String coachPortraitStill(String name) {
    return '$name, coach con IA (retrato fijo)';
  }

  @override
  String get coachDescAva =>
      'Coach de autoconfianza. Directa, comprensiva y enfocada en resultados.';

  @override
  String get coachDescEthan =>
      'Coach de estrategia. Práctico, moderno y relajado.';

  @override
  String get coachDescSofia => 'Coach de autoconfianza. Cálida y motivadora.';

  @override
  String get coachDescDiego => 'Coach de relaciones. Práctico y honesto.';

  @override
  String chatWith(String name) {
    return 'Chatear con $name';
  }

  @override
  String get yourCoachBadge => 'Tu coach';

  @override
  String get stopPreview => 'Detener vista previa';

  @override
  String hearCoach(String name) {
    return 'Escuchar a $name';
  }

  @override
  String get tabHome => 'Inicio';

  @override
  String get tabCoaches => 'Coaches';

  @override
  String get tabChat => 'Chat';

  @override
  String get tabProgress => 'Progreso';

  @override
  String get tabYou => 'Tú';

  @override
  String tabSemantics(String label) {
    return 'Pestaña $label';
  }

  @override
  String welcomePortrait(String name) {
    return '$name, una coach de citas con IA, sonriendo';
  }

  @override
  String get welcomeTitleLead => 'Conoce a tu\ncoach de citas ';

  @override
  String get welcomeTitleAccent => 'con IA.';

  @override
  String get welcomeBody =>
      'Ayuda honesta con tu perfil, tus mensajes y tu primera cita. Tu coach te escucha.';

  @override
  String get getStarted => 'Comenzar';

  @override
  String get valueConversations => 'Mejores conversaciones';

  @override
  String get valueProfile => 'Ayuda con tu perfil';

  @override
  String get valueDates => 'Planes para la primera cita';

  @override
  String get welcomeFootnote =>
      'Coaches con IA · Solo para mayores de 18 años · English · Español';

  @override
  String stepOf(int step, int total) {
    return 'Paso $step de $total';
  }

  @override
  String get goalsTitle => '¿Con qué te gustaría recibir ayuda?';

  @override
  String get goalsSubtitle => 'Elige hasta tres. Serán tu plan de la semana.';

  @override
  String get goalConversations => 'Mejores conversaciones';

  @override
  String get goalProfile => 'Un perfil más atractivo';

  @override
  String get goalDates => 'Primeras citas geniales';

  @override
  String get goalConfidence => 'Más confianza';

  @override
  String get goalRelationship => 'Una relación más sana';

  @override
  String get languageTitle => 'Elige tu idioma';

  @override
  String get languageSubtitle =>
      'La app y tus coaches lo usarán. Puedes cambiarlo cuando quieras en la pestaña Tú.';

  @override
  String get ageTitle => 'DateWise es solo para adultos.';

  @override
  String get ageSubtitle => 'Confirma tu edad para continuar.';

  @override
  String get ageConfirm => 'Tengo 18 años o más';

  @override
  String get ageUnder => 'Tengo menos de 18 años';

  @override
  String get underageTitle => 'Lo sentimos, DateWise es solo para adultos.';

  @override
  String get underageBody =>
      'Necesitas tener 18 años o más para usar DateWise AI.';

  @override
  String get underageClose => 'Ya puedes cerrar la app.';

  @override
  String get chooseCoachTitle => 'Elige a tu coach de citas';

  @override
  String get chooseCoachSubtitle =>
      'Los cuatro son coaches con IA. Elige un estilo y cámbialo cuando quieras.';

  @override
  String get coachesEyebrow => 'Coaches de citas con IA';

  @override
  String get greetingMorning => 'Buenos días.';

  @override
  String get greetingAfternoon => 'Buenas tardes.';

  @override
  String get greetingEvening => 'Buenas noches.';

  @override
  String homeReady(String name, String gender) {
    String _temp0 = intl.Intl.selectLogic(gender, {
      'female': 'lista',
      'other': 'listo',
    });
    return '$name está $_temp0 para cuando tú quieras. Tu coach con IA, a cualquier hora.';
  }

  @override
  String homeResume(String name, String gender, String title) {
    String _temp0 = intl.Intl.selectLogic(gender, {
      'female': 'lista',
      'other': 'listo',
    });
    return '$name está $_temp0 para cuando tú quieras. Retoma donde lo dejaste: “$title”';
  }

  @override
  String talkTo(String name) {
    return 'Hablar con $name';
  }

  @override
  String voiceChatWith(String name) {
    return 'Hablar por voz con $name';
  }

  @override
  String get planThisWeek => 'Tu plan de esta semana';

  @override
  String get planDone => 'Hecho';

  @override
  String get planNext => 'Siguiente';

  @override
  String get planNotYet => 'Pendiente';

  @override
  String planItemConversations(String name) {
    return 'Practica un primer mensaje con $name';
  }

  @override
  String planItemProfile(String name) {
    return 'Reescribe tu bio con $name';
  }

  @override
  String get planItemDates => 'Planea una primera cita';

  @override
  String get planItemConfidence => 'Habla de lo que te genera nervios';

  @override
  String get planItemRelationship => 'Practica decir lo que sientes';

  @override
  String get planPromptConversations =>
      'Ayúdame a practicar un primer mensaje para alguien con quien hice match.';

  @override
  String get planPromptProfile => 'Reescribe la bio de mi perfil de citas.';

  @override
  String get planPromptDates => 'Ayúdame a planear una buena primera cita.';

  @override
  String get planPromptConfidence =>
      'Me dan nervios antes de una cita. ¿Me ayudas?';

  @override
  String get planPromptRelationship =>
      'Ayúdame a decirle a mi pareja cómo me siento.';

  @override
  String get quickPractice => 'Practicar una conversación';

  @override
  String get quickPracticePrompt =>
      'Practiquemos una conversación. Tú eres mi match y yo te respondo.';

  @override
  String get quickProfile => 'Mejorar mi perfil';

  @override
  String get quickProfilePrompt => 'Ayúdame a mejorar mi perfil de citas.';

  @override
  String get quickDate => 'Prepararme para una cita';

  @override
  String get quickDatePrompt => 'Ayúdame a prepararme para una cita.';

  @override
  String get quickReply => 'Ayúdame a responder';

  @override
  String get quickReplyPrompt => 'Ayúdame a responder un mensaje.';

  @override
  String get voicePermissionNeeded =>
      'Activa el micrófono y el reconocimiento de voz para DateWise en Configuración.';

  @override
  String voiceUnavailableNote(String name) {
    return 'La voz no está disponible en este dispositivo. Puedes escribirle a $name.';
  }

  @override
  String get newConversation => 'Nueva conversación';

  @override
  String pastConversationsWith(String name) {
    return 'Conversaciones anteriores con $name';
  }

  @override
  String get switchCoach => 'Cambiar de coach';

  @override
  String get noSavedConversations => 'Aún no tienes conversaciones guardadas.';

  @override
  String conversationsWith(String name) {
    return 'Conversaciones con $name';
  }

  @override
  String get deleteConversation => 'Eliminar conversación';

  @override
  String get conversationOptions => 'Opciones de la conversación';

  @override
  String voiceSession(String elapsed) {
    return 'Sesión de voz · $elapsed';
  }

  @override
  String get hideCaptions => 'Ocultar subtítulos';

  @override
  String get showCaptions => 'Mostrar subtítulos';

  @override
  String get hideAvatar => 'Ocultar avatar';

  @override
  String get showAvatar => 'Mostrar avatar';

  @override
  String coachTyping(String name) {
    return '$name está escribiendo';
  }

  @override
  String coachSays(String name, String text) {
    return '$name: $text';
  }

  @override
  String youSaid(String text) {
    return 'Tú: $text';
  }

  @override
  String copyReply(String label, String text) {
    return 'Copiar respuesta $label: $text';
  }

  @override
  String get copiedReply => 'Copiado. Pégalo en tu app de citas.';

  @override
  String messageHint(String name) {
    return 'Escríbele a $name…';
  }

  @override
  String get voiceMode => 'Modo de voz';

  @override
  String get send => 'Enviar';

  @override
  String get voiceRecognitionLanguage => 'Idioma del micrófono';

  @override
  String get voiceLanguageAutomatic => 'Automático';

  @override
  String get voiceStop => 'Detener';

  @override
  String get stopReply => 'Detener respuesta';

  @override
  String get listening => 'Grabando…';

  @override
  String get voiceRecordingIncomplete =>
      'No se pudo finalizar la grabación. Revisa tu mensaje e inténtalo de nuevo.';

  @override
  String get typeInstead => 'Escribir en lugar de hablar';

  @override
  String get stopReadingAloud => 'Dejar de leer las respuestas en voz alta';

  @override
  String get readAloud => 'Leer las respuestas en voz alta';

  @override
  String tapToTalkFooter(String name, String gender) {
    String _temp0 = intl.Intl.selectLogic(gender, {
      'female': 'una',
      'other': 'un',
    });
    return 'Toca para hablar · $name es $_temp0 coach con IA';
  }

  @override
  String get premiumEyebrow => 'DateWise Premium';

  @override
  String lockedTitle(String name) {
    return 'El chat con $name forma parte de DateWise Premium.';
  }

  @override
  String get lockedBody =>
      'Suscríbete para hablar con los cuatro coaches con IA. Tus conversaciones se quedan en este dispositivo.';

  @override
  String get seePremium => 'Ver DateWise Premium';

  @override
  String get chatErrorUnavailable =>
      'No se pudo conectar con tu coach. Revisa tu conexión e inténtalo de nuevo. Tu mensaje está guardado.';

  @override
  String get chatErrorBusy =>
      'Tu coach está recibiendo muchos mensajes ahora mismo. Inténtalo de nuevo en un momento. Tu mensaje está guardado.';

  @override
  String get chatErrorOffline =>
      'Parece que no tienes conexión. Revisa tu conexión e inténtalo de nuevo. Tu mensaje está guardado.';

  @override
  String get chatErrorServer =>
      'El coaching no está disponible por ahora. Inténtalo de nuevo en unos minutos. Tu mensaje está guardado.';

  @override
  String get chatErrorStopped =>
      'La respuesta se detuvo. Tu mensaje está guardado.';

  @override
  String paywallHeadline(String name) {
    return 'Coaching diario con $name y todo el equipo.';
  }

  @override
  String get benefitCoaches =>
      'Chatea con los cuatro coaches con IA, en inglés y en español';

  @override
  String get benefitVoice =>
      'Práctica por voz: habla con tu coach y escucha sus respuestas';

  @override
  String get benefitPlan =>
      'Tu plan semanal y tu progreso, guardados en tu dispositivo';

  @override
  String get monthlyAutoRenews => 'Mensual · renovación automática';

  @override
  String get perMonth => 'al mes';

  @override
  String pricePerMonth(String price) {
    return '$price/mes';
  }

  @override
  String subscribeFor(String price) {
    return 'Suscribirme por $price/mes';
  }

  @override
  String get paywallWebOnly =>
      'Suscríbete desde la app en tu iPhone o iPad. Las compras no están disponibles en la web.';

  @override
  String get purchasePending =>
      'Tu compra está pendiente de aprobación. El chat se desbloquea en cuanto se apruebe.';

  @override
  String get purchaseFailed =>
      'No se pudo completar la compra. Inténtalo de nuevo.';

  @override
  String get purchasesUnavailable =>
      'Las compras no están disponibles en este momento.';

  @override
  String get storeUnavailable =>
      'El App Store no está disponible en este momento.';

  @override
  String get storeUnreachable => 'No se pudo conectar con el App Store.';

  @override
  String get productUnavailable =>
      'DateWise Premium aún no está disponible en la tienda.';

  @override
  String get restoreFailed => 'No se pudieron restaurar las compras.';

  @override
  String get noSubscriptionForAppleId =>
      'No se encontró una suscripción activa a DateWise Premium para esta Cuenta de Apple.';

  @override
  String get reviewBuildNote =>
      'Versión de revisión: las compras son simuladas y no se cobra nada.';

  @override
  String paywallDisclosure(String perMonth, String price) {
    return '$perMonth. El pago se carga a tu Cuenta de Apple al confirmar la compra. La suscripción se renueva automáticamente cada mes por $price, salvo que la canceles al menos 24 horas antes de que termine el período actual. Cancela cuando quieras en Configuración › [tu nombre] › Suscripciones.';
  }

  @override
  String get priceFromAppStore => 'Precio indicado por el App Store';

  @override
  String get subscribe => 'Suscribirme';

  @override
  String paywallFairUse(
    String daily,
    String monthly,
    String perMinute,
    String concurrent,
  ) {
    return 'Uso justo: hasta $daily respuestas del coach al día y $monthly al mes, con un máximo de $perMinute por minuto y $concurrent a la vez. Los mensajes escritos y hablados cuentan igual. Verás un aviso cerca de un límite; al alcanzarlo, el chat se pausa hasta el día siguiente (00:00 UTC) o el mes siguiente.';
  }

  @override
  String get paywallDisclosureNoPrice =>
      'Suscripción mensual al precio indicado por el App Store. El pago se carga a tu Cuenta de Apple al confirmar la compra. La suscripción se renueva automáticamente cada mes a ese precio, salvo que la canceles al menos 24 horas antes de que termine el período actual. Cancela cuando quieras en Configuración › [tu nombre] › Suscripciones.';

  @override
  String get tapToTalk => 'Toca para hablar';

  @override
  String get tapToSend => 'Detener y enviar';

  @override
  String get tapToTalkHint =>
      'Toca dos veces para empezar a hablar y vuelve a tocar dos veces para enviar';

  @override
  String get coachPlaybackUnavailable =>
      'El audio del coach no está disponible en este momento. Puedes leer la respuesta aquí.';

  @override
  String get coachDuplicateRetry =>
      'Esa respuesta aún no llegó. Toca Reintentar en un momento.';

  @override
  String get coachVoiceTrialLimit =>
      'Se alcanzó el límite de la prueba de voz, así que el coach no puede hablar ahora. Puedes leer la respuesta aquí.';

  @override
  String get voiceRecognitionUnavailable =>
      'El reconocimiento de voz no está disponible en este dispositivo por ahora. Puedes escribir tu mensaje.';

  @override
  String get voiceLanguageUnsupported =>
      'La voz no está disponible para este idioma en este dispositivo. Descárgalo en Configuración > General > Teclado > Idiomas de dictado, o escribe tu mensaje.';

  @override
  String get photoNoLongerAvailable =>
      'Foto de una versión anterior (ya no disponible)';

  @override
  String get restorePurchases => 'Restaurar compras';

  @override
  String get termsOfUse => 'Términos de uso';

  @override
  String get privacyPolicy => 'Política de privacidad';

  @override
  String get privacyShort => 'Privacidad';

  @override
  String get progressTitle => 'Progreso';

  @override
  String get progressSubtitle =>
      'Calculado en este dispositivo a partir de lo que realmente hiciste.';

  @override
  String statConversations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'conversaciones',
      one: 'conversación',
    );
    return '$_temp0';
  }

  @override
  String statStreak(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'días de racha',
      one: 'día de racha',
    );
    return '$_temp0';
  }

  @override
  String statDaysUsed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'días con un coach',
      one: 'día con un coach',
    );
    return '$_temp0';
  }

  @override
  String statPlanDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'pasos completados esta semana',
      one: 'paso completado esta semana',
    );
    return '$_temp0';
  }

  @override
  String noDaysYet(String name) {
    return 'Aún no tienes días de coaching. Envíale un mensaje a $name para empezar tu racha.';
  }

  @override
  String daysTotal(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count días',
      one: '1 día',
    );
    return 'En total, hablaste con un coach $_temp0.';
  }

  @override
  String get weekPlanTitle => 'El plan de esta semana';

  @override
  String planCount(int done, int total) {
    return '$done de $total completados';
  }

  @override
  String get progressFootnote =>
      'Marca los pendientes del plan en Inicio. Se desmarcan cada lunes.';

  @override
  String get youTitle => 'Tú';

  @override
  String get sectionCoaching => 'Coaching';

  @override
  String get languageRow => 'Idioma';

  @override
  String get yourCoachRow => 'Tu coach';

  @override
  String get sectionMemory => 'Memoria del coach';

  @override
  String get memoryTitle => 'Memoria del coach';

  @override
  String get memoryOn => 'Activada: tu nota se envía con cada mensaje.';

  @override
  String get memoryOff =>
      'Desactivada: no se guarda ninguna nota (al desactivarla se borra) y los coaches solo ven la conversación actual.';

  @override
  String get writeNote => 'Escribe tu nota';

  @override
  String get yourNote => 'Tu nota';

  @override
  String get clearMemory => 'Borrar memoria';

  @override
  String get clearMemoryTitle => '¿Borrar la memoria del coach?';

  @override
  String get clearMemoryBody => 'Tu nota se eliminará de este dispositivo.';

  @override
  String get memoryOffTitle => '¿Desactivar la memoria del coach?';

  @override
  String get memoryOffBody =>
      'Tu nota se eliminará de este dispositivo y los coaches solo verán la conversación actual.';

  @override
  String get memoryTurnOnTitle => '¿Activar la memoria del coach?';

  @override
  String get memoryTurnOnBody =>
      'Tu nota solo se guarda mientras la memoria del coach está activada. Mientras esté activada, se enviará a tu coach con cada mensaje.';

  @override
  String get memoryTurnOnAction => 'Activar y guardar';

  @override
  String get memoryOffAction => 'Desactivar y borrar';

  @override
  String get memorySheetBody =>
      'Una nota breve que tus coaches ven con cada mensaje mientras la memoria del coach está activada. Escribe solo lo que quieras compartir.';

  @override
  String get memoryHint =>
      'p. ej.: Tengo 31 años, me cuesta abrirme al principio, uso Hinge y busco algo serio.';

  @override
  String get sectionSubscription => 'Suscripción';

  @override
  String get subActive => 'Activa';

  @override
  String get subNone => 'Sin suscripción';

  @override
  String get manageSubscription => 'Administrar suscripción';

  @override
  String get restorePurchasesRow => 'Restaurar compras';

  @override
  String get restoreOk => 'DateWise Premium está activa.';

  @override
  String get restoreNone => 'No se encontró una suscripción activa.';

  @override
  String get sectionData => 'Tus datos';

  @override
  String get deleteAllConversations => 'Eliminar todas las conversaciones';

  @override
  String get deleteAllConversationsTitle =>
      '¿Eliminar todas las conversaciones?';

  @override
  String get deleteAllConversationsBody =>
      'Todas las conversaciones con todos los coaches se eliminarán de este dispositivo.';

  @override
  String get deleteMyData => 'Eliminar mis datos';

  @override
  String get deleteMyDataNote =>
      'No cancela tu suscripción. Cancélala en la configuración de Apple.';

  @override
  String get deleteMyDataTitle => '¿Eliminar todos tus datos?';

  @override
  String get deleteMyDataBody =>
      'Las conversaciones, el plan, el progreso, la memoria del coach y tus preferencias se borrarán de este dispositivo, y la app empezará de nuevo.\n\nTu suscripción la administra Apple y sigue activa: eliminar tus datos no la cancela. Para cancelarla, ve a Configuración › [tu nombre] › Suscripciones.';

  @override
  String get deleteEverything => 'Eliminar todo';

  @override
  String get sectionAbout => 'Acerca de';

  @override
  String get support => 'Soporte';

  @override
  String couldNotOpen(String url) {
    return 'No se pudo abrir $url';
  }

  @override
  String get findTable => 'Buscar mesa';

  @override
  String get findTableSemantics =>
      'Buscar mesa. Abre un planificador de búsqueda de restaurantes.';

  @override
  String get planTableTitle => 'Planea tu mesa';

  @override
  String get planTableHonest =>
      'DateWise no puede ver la disponibilidad ni reservar. La página de OpenTable muestra las mesas disponibles y ahí reservas. Solo se envía lo que indiques aquí, cuando tocas una búsqueda.';

  @override
  String get planTableArea => 'Zona o ciudad';

  @override
  String get planTableAreaHint => 'p. ej. Polanco, Ciudad de México';

  @override
  String get planTableCuisine => 'Tipo de comida (opcional)';

  @override
  String get planTableCuisineHint => 'p. ej. italianos';

  @override
  String get planTableBudget => 'Presupuesto (opcional)';

  @override
  String planTableBudgetLevel(String level) {
    String _temp0 = intl.Intl.selectLogic(level, {
      '1': 'Económico',
      '2': 'Moderado',
      '3': 'Elegante',
      'other': 'Alta cocina',
    });
    return '$_temp0';
  }

  @override
  String planTableBudgetQuery(String level) {
    String _temp0 = intl.Intl.selectLogic(level, {
      '1': 'económicos',
      '2': 'de precio medio',
      '3': 'elegantes',
      'other': 'de alta cocina',
    });
    return '$_temp0';
  }

  @override
  String get planTableDate => 'Fecha';

  @override
  String get planTableTime => 'Hora';

  @override
  String get planTableParty => 'Número de personas';

  @override
  String planTablePeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personas',
      one: '1 persona',
    );
    return '$_temp0';
  }

  @override
  String get planTableFewer => 'Menos personas';

  @override
  String get planTableMore => 'Más personas';

  @override
  String get planTableSearchOn => 'Buscar en';

  @override
  String get planTableOpenTable => 'OpenTable';

  @override
  String get planTableGoogleMaps => 'Google Maps';

  @override
  String get planTableAppleMaps => 'Apple Maps';

  @override
  String planTableOpensOutside(String site) {
    return 'Buscar en $site. Abre $site fuera de DateWise.';
  }

  @override
  String planTableMapsWhat(String budget, String cuisine) {
    return 'restaurantes $cuisine $budget';
  }

  @override
  String planTableMapsWhere(String what, String area) {
    return '$what en $area';
  }

  @override
  String get settingsFootnote =>
      'Tus coaches son IA. Las conversaciones se guardan en este dispositivo.';

  @override
  String appVersion(String version) {
    return 'DateWise AI $version';
  }

  @override
  String get legalTranslationNote =>
      'Esta es una traducción para tu comodidad. Si difiere de la versión en inglés, prevalece la versión en inglés.';

  @override
  String get coachLimitDaily =>
      'Llegaste al límite de coaching de hoy. Se restablece a la medianoche (UTC).';

  @override
  String get coachLimitMonthly =>
      'Llegaste al límite de uso justo de este mes. Se restablece el día 1.';

  @override
  String get coachLimitSlowDown =>
      'Estás enviando mensajes muy rápido. Espera un momento e inténtalo de nuevo.';

  @override
  String get coachLimitBusy =>
      'Hay mucha demanda de coaching en este momento. Inténtalo más tarde.';

  @override
  String coachLimitBudgetUsedUpAt(String hour, String time) {
    String _temp0 = intl.Intl.selectLogic(hour, {
      'one':
          'Se agotó el cupo de coaching de hoy. Tu coach volverá a la $time.',
      'other':
          'Se agotó el cupo de coaching de hoy. Tu coach volverá a las $time.',
    });
    return '$_temp0';
  }

  @override
  String get coachLimitBudgetUsedUp =>
      'Se agotó el cupo de coaching de hoy. Inténtalo más tarde.';

  @override
  String get coachLimitServiceProblem =>
      'El servicio de tu coach tiene un problema en este momento. Ya estamos trabajando en ello. Inténtalo de nuevo en un minuto.';

  @override
  String get coachLimitSubscriptionInactive =>
      'Tu suscripción a DateWise Premium no está activa. Renuévala para seguir chateando.';

  @override
  String get coachLimitRevoked =>
      'Esta compra fue reembolsada o revocada, así que el coaching está bloqueado.';

  @override
  String get coachLimitVerify =>
      'No pudimos confirmar tu suscripción. Toca Restaurar compras.';

  @override
  String get coachLimitUpdateApp =>
      'Actualiza DateWise a la última versión para seguir chateando con tu coach.';

  @override
  String get coachUsageNoticeDaily =>
      'Te estás acercando al límite de uso justo de hoy.';

  @override
  String get coachUsageNoticeMonthly =>
      'Te estás acercando al límite de uso justo de este mes.';

  @override
  String get chatErrorInterrupted =>
      'La respuesta se interrumpió al cerrarse la app. Tu mensaje está guardado.';

  @override
  String get conversationDeleted => 'Conversación eliminada.';

  @override
  String get undo => 'Deshacer';

  @override
  String get ageUnderConfirmTitle => '¿Tienes menos de 18 años?';

  @override
  String get ageUnderConfirmBody =>
      'DateWise es solo para adultos. Si lo confirmas, la app quedará bloqueada en este dispositivo.';

  @override
  String get ageUnderConfirmAction => 'Sí, tengo menos de 18';

  @override
  String voicePermissionDeniedNote(String name) {
    return 'El acceso al micrófono o al reconocimiento de voz está desactivado para DateWise. Permítelo en Configuración para hablar con $name, o escríbele.';
  }

  @override
  String get openSettings => 'Abrir Configuración';

  @override
  String get voiceNoSpeech =>
      'No te escuché. Toca el micrófono e inténtalo de nuevo.';

  @override
  String get voiceNoSpeechListening => 'No te escuché. Adelante, te escucho.';

  @override
  String get voiceIdleEnd => 'Aquí estaré cuando quieras seguir.';

  @override
  String get voiceThinking => 'Pensando…';

  @override
  String get voiceSpeakingHint => 'Toca el micrófono para interrumpir';

  @override
  String get voiceEndConversation => 'Terminar conversación';

  @override
  String get voicePausedHint => 'Toca el micrófono para seguir hablando';

  @override
  String get voiceListeningInterrupted =>
      'Se dejó de escuchar porque cambió el audio. Toca el micrófono para intentarlo de nuevo.';

  @override
  String get voiceQualityTip =>
      'Para una voz más natural, descarga una voz Premium de Apple (sin costo).';

  @override
  String get voiceQualityHow => 'Cómo';

  @override
  String get voiceQualityLabelPremium => 'Premium';

  @override
  String get voiceQualityLabelEnhanced => 'Mejorada';

  @override
  String get voiceQualityLabelStandard => 'Estándar';

  @override
  String get voiceQualityLabelBasic => 'Básica';

  @override
  String voiceQualityInUse(String name, String voice) {
    return 'Voz de $name en este dispositivo: $voice';
  }

  @override
  String get voiceKeptInComposer =>
      'Tu coach todavía está respondiendo. Lo que dijiste está en el cuadro de mensaje.';

  @override
  String avatarAnimated(String name) {
    return 'Retrato animado de $name, coach con IA';
  }

  @override
  String avatarSpeaking(String name) {
    return 'Retrato animado de $name, coach con IA, hablando';
  }

  @override
  String avatarListening(String name) {
    return 'Retrato animado de $name, coach con IA, escuchando';
  }

  @override
  String avatarThinking(String name) {
    return 'Retrato animado de $name, coach con IA, pensando';
  }

  @override
  String get voiceQualityRow => 'Voces más naturales para tu coach';

  @override
  String get voiceQualityTitle => 'Consigue voces más naturales';

  @override
  String get voiceQualityBody =>
      'Para un sonido más natural, descarga una voz Premium o Mejorada de Apple (sin costo): Configuración › Accesibilidad › Contenido leído › Voces › Español (Inglés para Ava y Ethan), toca una voz como Paulina o Mónica (Premium o Mejorada) y toca Descargar (Inglés: Ava o Zoe). Al terminar la descarga, vuelve a DateWise: usa la nueva voz automáticamente.';

  @override
  String get voiceQualityDone => 'Entendido';

  @override
  String get aiConsentTitle =>
      '¿Compartir tus mensajes con nuestro proveedor de IA?';

  @override
  String get aiConsentBody =>
      'Para escribir las respuestas de tu coach, DateWise envía tus mensajes (escritos o dichos en voz alta, como texto), tus preferencias de coaching, tu país (solo Estados Unidos, Canadá, México o España, para las líneas de crisis correctas) y, si la Memoria del coach está activada, tu nota a Cloudflare Workers AI, que ejecuta el modelo Llama de Meta. Solo se procesan para escribir la respuesta: no se guardan en nuestros servidores, no se usan para entrenar modelos de IA y no se vinculan con tu identidad. Consulta nuestra Política de privacidad para más detalles.';

  @override
  String get aiConsentAgree => 'Aceptar';

  @override
  String get aiConsentNotNow => 'Ahora no';

  @override
  String get copyFailed => 'No se pudo copiar. Inténtalo de nuevo.';

  @override
  String get coachLimitTooLong =>
      'Ese mensaje es demasiado largo para tu coach. Acórtalo y vuelve a intentarlo, o empieza una conversación nueva.';

  @override
  String lockedHistoryNote(String name) {
    return 'Tus conversaciones están guardadas. Suscríbete para seguir chateando con $name.';
  }

  @override
  String get sectionPrivacy => 'Privacidad';

  @override
  String get aiSharingTitle => 'Compartir mensajes con el proveedor de IA';

  @override
  String get aiSharingOn =>
      'Activado. Tus mensajes van a Cloudflare Workers AI solo para escribir cada respuesta.';

  @override
  String get aiSharingOff =>
      'Desactivado. No se envía nada y tu coach no puede responder. Tus conversaciones se quedan en este dispositivo.';

  @override
  String get sectionSafety => 'Seguridad';

  @override
  String get getHelpNow => 'Ayuda inmediata';

  @override
  String get getHelpSubtitle => 'Líneas de crisis y emergencia';

  @override
  String get getHelpIntro =>
      'Si tú u otra persona están en peligro, llama ahora al número de emergencias. Estas líneas oficiales son confidenciales y atienden las 24 horas. DateWise no es un servicio de crisis.';

  @override
  String get helpCountryUS => 'Estados Unidos';

  @override
  String get helpCountryCA => 'Canadá';

  @override
  String get helpCountryMX => 'México';

  @override
  String get helpCountryES => 'España';

  @override
  String get helpEmergency => 'Emergencias';

  @override
  String get helpUsSuicide =>
      '988 Suicide & Crisis Lifeline: llama o envía un mensaje (gratuita, las 24 horas, en español)';

  @override
  String get helpUsAbuse =>
      'Línea Nacional contra la Violencia Doméstica (gratuita, las 24 horas)';

  @override
  String get helpUsAbuseText => 'Violencia doméstica: envía START al 88788';

  @override
  String get helpCaSuicide =>
      '9-8-8 Suicide Crisis Helpline: llama o envía un mensaje (las 24 horas, en inglés o francés)';

  @override
  String get helpCaAbuse =>
      'Violencia familiar o de género: llama a la línea de crisis de tu provincia o territorio, o al 9-1-1 en una emergencia.';

  @override
  String get helpMxSuicide => 'Línea de la Vida (gratuita, las 24 horas)';

  @override
  String get helpMxWomen =>
      'Línea de las Mujeres, violencia de género: marca 079 y elige la opción 1 (gratuita, las 24 horas)';

  @override
  String get helpEsSuicide =>
      '024, línea de atención a la conducta suicida (gratuita, confidencial, las 24 horas)';

  @override
  String get helpEsAbuse =>
      '016, violencia machista (gratuito, las 24 horas, no aparece en la factura)';

  @override
  String get helpEsWhatsApp => '016 por WhatsApp';

  @override
  String get helpFootnote =>
      'Números verificados en los sitios oficiales en noviembre de 2026. En otro país, llama al número de emergencias local.';

  @override
  String lockedPreviewLabel(String name) {
    return 'Así empieza $name una conversación';
  }

  @override
  String get storeStatusTitle => 'Estado de la tienda';

  @override
  String get storeStatusCopy => 'Copiar';

  @override
  String get storeStatusQueryAgain => 'Consultar de nuevo';

  @override
  String get storeStatusQuerying => 'Consultando…';

  @override
  String get storeStatusStore => 'Tienda';

  @override
  String storeStatusNoStoreKit(String store) {
    return '$store (sin StoreKit en esta versión)';
  }

  @override
  String get storeStatusProductId => 'Id del producto consultado';

  @override
  String get storeStatusQueries => 'Consultas realizadas';

  @override
  String get storeStatusLastQuery => 'Última consulta';

  @override
  String get storeStatusProductsReturned => 'Productos recibidos';

  @override
  String get storeStatusReturnedIds => 'Ids recibidos';

  @override
  String get storeStatusNotFoundIds => 'notFoundIDs (no encontrados)';

  @override
  String get storeStatusErrorCode => 'Código de error';

  @override
  String get storeStatusErrorMessage => 'Mensaje de error';

  @override
  String get storeStatusCanMakePayments => 'Puede hacer pagos';

  @override
  String get storeStatusStorefront => 'País de la tienda';

  @override
  String get storeStatusStoreKit2 => 'StoreKit 2';

  @override
  String get storeStatusPrice => 'Precio de la tienda';

  @override
  String get storeStatusSubscribed => 'Suscrito';

  @override
  String get storeStatusStatusRead => 'Estado leído';

  @override
  String get storeStatusPaywallError => 'Error en la pantalla de suscripción';

  @override
  String get storeStatusNotYet => 'todavía no';

  @override
  String get storeStatusUnknown => 'desconocido';

  @override
  String get storeStatusNotApplicable => 'no aplica';

  @override
  String get storeStatusUnavailable => 'no disponible';

  @override
  String get storeStatusYes => 'sí';

  @override
  String get storeStatusNo => 'no';

  @override
  String get coachClipPlay => 'Reproducir clip';

  @override
  String get coachClipPause => 'Pausar clip';

  @override
  String get coachClipUnavailable =>
      'Este clip no se pudo reproducir en este dispositivo.';

  @override
  String get coachClipReference => 'Referencia';

  @override
  String get coachClipOpening => 'Frase de inicio';

  @override
  String get neuralVoiceRow => 'Voz natural del coach (en tu teléfono)';

  @override
  String get neuralVoiceTitle => 'Una voz más natural para tu coach';

  @override
  String get neuralVoiceBody =>
      'Esta voz se genera en tu teléfono: funciona sin conexión y no se envía ningún audio de voz a ningún lado. Descárgala una vez (unos 70 a 80 MB por voz de coach; mejor con Wi-Fi). Mientras una voz no esté lista, o si alguna vez falla, el coach usa la voz estándar de tu teléfono, frase por frase. La voz de Sofía también lee en español para Ava, y la de Diego para Ethan.';

  @override
  String get neuralVoiceDownload => 'Descargar';

  @override
  String neuralVoiceDownloading(int percent) {
    return 'Descargando $percent%';
  }

  @override
  String get neuralVoiceInstalling => 'Preparando…';

  @override
  String get neuralVoiceCancel => 'Cancelar';

  @override
  String get neuralVoiceReady => 'Lista';

  @override
  String get neuralVoiceRemove => 'Quitar';

  @override
  String neuralVoiceFailed(String reason) {
    return 'No se pudo descargar: $reason. Toca para reintentar.';
  }

  @override
  String neuralVoiceCoachRow(String coach, String language, int size) {
    return '$coach · $language · $size MB';
  }

  @override
  String get neuralVoiceDone => 'Listo';

  @override
  String get voiceDetailsButton => 'Detalles de voces';

  @override
  String get voiceDetailsCopy => 'Copiar';

  @override
  String get voiceDetailsCopied => 'Copiado';

  @override
  String neuralOfferTitle(String coach) {
    return '$coach puede sonar más natural';
  }

  @override
  String neuralOfferBody(String coach, int size) {
    return 'Descarga una vez la voz natural de $coach ($size MB; mejor con Wi-Fi). Se genera en tu teléfono y funciona sin conexión. Puedes seguir conversando mientras se descarga: hasta que esté lista, $coach usa la voz estándar de tu teléfono.';
  }

  @override
  String neuralOfferMobileData(int size) {
    return 'No estás con Wi-Fi: esta descarga usa unos $size MB de datos móviles.';
  }

  @override
  String get neuralOfferNotNow => 'Ahora no';

  @override
  String get neuralVoiceSwitchedOff =>
      'La voz natural se desactivó en esta sesión tras varios problemas; se usa la voz de tu teléfono. Reinicia la app para probarla de nuevo.';

  @override
  String get neuralFailInterrupted => 'se interrumpió la conexión';

  @override
  String get neuralFailChecksum =>
      'el archivo no coincidía con su suma de verificación y se descartó';

  @override
  String get neuralFailSpace =>
      'no hay espacio libre suficiente en el teléfono';

  @override
  String get neuralFailServer => 'el servidor de descarga no respondió';

  @override
  String get neuralFailInvalid => 'el archivo no era el esperado';

  @override
  String get copyDraft => 'Copiar';

  @override
  String get copyDraftHint =>
      'Copiar este texto para pegarlo en tu app de citas';
}
