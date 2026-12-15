import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../avatar/coach_stage_avatar.dart';
import '../avatar/lip_sync.dart';
import '../models/chat_message.dart';
import '../models/coach.dart';
import '../models/reply_options.dart';
import '../services/coach_limit_messages.dart';
import '../services/ai_config.dart';
import '../services/barge_in.dart';
import '../services/backend_ai_service.dart' show BackendAIService;
import '../services/coach_usage.dart';
import '../services/reply_language.dart';
import '../services/speech_service.dart';
import '../services/store_service.dart';
import '../services/voice_diagnostics.dart';
import '../services/voice_service.dart';
import '../services/voice_timing.dart';
import '../services/coach_intents.dart';
import '../services/voice_turns.dart';
import '../state/app_state.dart';
import '../avatar/premium_voice_tip.dart';
import '../theme/app_theme.dart';
import '../widgets/coach_text.dart';
import '../widgets/dw.dart';
import '../widgets/find_table_link.dart';
import '../widgets/subtitle_chunk.dart';
import 'get_help_screen.dart';
import 'paywall_screen.dart';
import 'photo_coach_screen.dart';
import 'shell.dart';
import '../l10n/l10n.dart';

/// Chat with the selected coach: real AI replies streamed from the backend,
/// saved on the device per coach. Voice mode reads replies aloud and
/// uses the same conversation as the text composer.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.active = true});

  /// Whether the Chat tab is on screen (voice sessions end when it is not).
  final bool active;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _focus = FocusNode();

  /// The conversation list (reversed: offset 0 is the newest message).
  final _scroll = ScrollController();

  /// How long a send or the microphone waits for the speech engine to report that it stopped. On iPhone the engine
  /// can fail to report it; an unbounded wait left the send button, the keyboard Send and the talk button dead.
  static const stopWait = Duration(milliseconds: 1500);

  /// Stops the coach's voice, waiting at most [stopWait].
  Future<void> _stopVoice() => _voice.stop().timeout(stopWait, onTimeout: () {});

  /// Brings the newest message into view (just above the composer and the keyboard).
  void _showNewest() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  bool _voiceMode = false;
  bool _listening = false;
  String _partial = '';
  bool _segmentEnded = false;
  final _recordedSegments = <String>[];
  String _recordedText([String last = '']) =>
      [..._recordedSegments, if (last.trim().isNotEmpty) last.trim()].join(' ');
  CoachLanguage? _micLanguage;
  Future<void>? _captureCancellation;

  /// True for [stopGuard] after a message is accepted: the gold button turns into Stop at once, and the second tap of
  /// a quick double tap on Send must not stop the reply it just asked for.
  bool _justSent = false;
  Timer? _justSentTimer;
  static const stopGuard = Duration(milliseconds: 600);

  void _stopReply() {
    if (_justSent) return;
    _state.cancelReply();
  }
  bool _wasResponding = false;

  /// [AppState.duplicateTurnsDropped] as last seen: a reply dropped as a duplicate turn is neither shown nor said.
  int _duplicatesSeen = 0;

  /// False after a second tap, including while recognition is still starting.
  bool _keepListening = false;

  /// True while recognition is starting (its result not back yet).
  bool _starting = false;

  /// Bumped on every start/stop so a late start result is ignored.
  int _listenGen = 0;

  /// Hands-free conversation (voice first): while on, the microphone re-opens by itself after the coach has spoken,
  /// the user's turn ends on a natural pause ([VoiceTurns]) and every notice is said aloud. Needs the device voice;
  /// without it (web, tests without a voice) the tap-to-talk dock works as before.
  bool _handsFree = false;
  bool get _canHandsFree => _voice.available;
  Timer? _endOfTurnTimer;
  Timer? _idleTimer;

  /// The duplex listener (iPhone, AI LIVE): the microphone stays open while the coach speaks, the turn ends on silence
  /// (native voice activity) and speaking interrupts the coach. Null on Android/web/tests with a plain recognizer, and
  /// outside the hands-free conversation; the one-turn flow below then works as before.
  DuplexSpeech? get _duplex {
    final Object speech = _speech; // Object: SpeechService and DuplexSpeech are unrelated, so only Object promotes
    return speech is DuplexSpeech && speech.duplexActive && _handsFree ? speech : null;
  }

  /// The native turn number of the reply being fetched or spoken (null when none): it goes back to the listener with
  /// [DuplexSpeech.replyStarted] / [DuplexSpeech.replyFinished] so it knows when the coach talks.
  int? _duplexTurn;
  bool _duplexStarted = false;

  /// The last native turn number that was sent: the same turn delivered twice is sent once.
  int _lastDuplexTurn = -1;

  /// The coach is paused because the user may have started to speak: the reply is kept until words confirm it.
  bool _bargeHeld = false;

  /// Words confirmed the interruption: the old reply is gone and the next final is the user's new turn.
  bool _bargeConfirmed = false;

  /// Ends the pause (the coach goes on) when no words came within [BargeIn.window].
  Timer? _bargeTimer;

  /// A pause found no words: the native listener now takes the coach for silent and reports a loud moment as a plain
  /// turn start, not as a barge-in. Until the next final those count too.
  bool _bargeRejected = false;

  /// Active for [BargeIn.cooldown] after a pause that found no words: the same noise does not pause her again.
  Timer? _bargeQuiet;

  /// A reply is being fetched, spoken or paused (so what the microphone hears may be her own voice).
  bool get _coachActive =>
      !_bargeConfirmed && (_state.isResponding || _voice.speaking.value || _duplexTurn != null || _bargeHeld);

  /// A notice the coach says aloud ([_say]) and is still saying; it is what her voice sounds like then.
  String? _saying;

  /// What the coach is saying (the spoken part of her latest message, or the notice), to tell her own voice coming
  /// back from the user.
  String get _coachText {
    final saying = _saying;
    if (saying != null) return saying;
    final messages = _state.activeThread?.messages ?? const <ChatMessage>[];
    for (var i = messages.length - 1; i >= 0; i--) {
      // Only what is spoken: a quote block (a draft shown on screen) is not, so it is not her voice coming back.
      if (!messages[i].isUser) return CoachIntents.spoken(parseReply(messages[i].text).body, messages);
    }
    return '';
  }

  /// The user's voice began ([interrupted]: over the coach). The loudness alone cannot tell the user from a cough,
  /// room noise or the coach's own voice, so the coach is only PAUSED at once (she is silent the moment the user
  /// really speaks) and the reply is kept. Recognized words confirm the interruption ([_bargeWords]); with none within
  /// [BargeIn.window] she goes on by herself from the sentence she was saying.
  void _onDuplexTurnStart(bool interrupted) {
    VoiceDiagnostics.log('dart: turnStart interrupted=$interrupted ${_diagState()}');
    if (!mounted || !_listening || _duplex == null || !_coachActive || _bargeTimer != null) return;
    // After a pause that found no words, the native listener no longer treats the coach as speaking and reports every
    // loud moment as a plain turn start: those count as one, after a cool-down (words always stop her).
    if (!interrupted && (!_bargeRejected || (_bargeQuiet?.isActive ?? false))) return;
    VoiceTiming.mark('barge_in_pause');
    _bargeHeld = true;
    unawaited(_voice.pause());
    _bargeTimer = Timer(BargeIn.window, () {
      _bargeTimer = null;
      _bargeEnd();
    });
  }

  /// Drops a pause without resuming: listening ended (stop, lifecycle, deleted data, a lost microphone, leaving the
  /// chat), so a paused reply is not spoken any more. Only [_bargeEnd] resumes her.
  void _bargeCancel() {
    _bargeTimer?.cancel();
    _bargeTimer = null;
    if (!_bargeHeld) return;
    _bargeHeld = false;
    unawaited(_voice.stop());
  }

  /// No words came: the coach goes on from where she stopped, the microphone never closed. A first partial that is
  /// slower than [BargeIn.window] lets her talk over the user until words arrive; they then stop her for good.
  void _bargeEnd() {
    _bargeTimer?.cancel();
    _bargeTimer = null;
    if (!_bargeHeld) return;
    _bargeHeld = false;
    _bargeRejected = true;
    VoiceDiagnostics.log('dart: no words after the pause, the coach goes on ${_diagState()}');
    _bargeQuiet?.cancel();
    _bargeQuiet = Timer(BargeIn.cooldown, () {});
    unawaited(_voice.resume());
  }

  /// Words heard while the coach is active (partial transcript): when they are the user's, not noise or her own voice,
  /// the coach stops for good and the old reply is canceled.
  void _bargeWords(String heard) {
    if (!mounted || _duplex == null || !_coachActive || !BargeIn.confirms(heard, _coachText, speakingNow: _voice.speakingNow)) return;
    VoiceTiming.mark('barge_in');
    VoiceDiagnostics.log('dart: words confirm the interruption: stop the coach, cancel the reply ${_diagState()}');
    _bargeTimer?.cancel();
    _bargeTimer = null;
    _bargeHeld = false;
    _bargeConfirmed = true;
    unawaited(_stopVoice());
    unawaited(_state.cancelReply());
  }

  /// The user's turn ended on silence with [text]. The microphone stays open; the reply is spoken as usual.
  Future<void> _onDuplexFinal(String text, int turn, bool interrupted) async {
    VoiceDiagnostics.log('dart: final turn=$turn ${text.trim().length} chars interrupted=$interrupted ${_diagState()}');
    if (!mounted || !_listening || _duplex == null) return;
    final words = text.trim();
    if (words.isEmpty || turn == _lastDuplexTurn) return;
    _lastDuplexTurn = turn;
    _bargeRejected = false;
    final duplex = _duplex!;
    if (_coachActive && !BargeIn.confirms(words, _coachText, speakingNow: _voice.speakingNow)) {
      // The coach's own voice (or a stray sound) recognized as a turn: not sent. She goes on, and the listener hears
      // that she is speaking again, so its stricter rule for her voice applies. Only three or more words that line up
      // with her text count as her voice, so a short real "no" or "wait" is never dropped here. The native turn counter
      // already moved past the old reply, so an old turn's replyFinished would be ignored there: the new number
      // replaces it.
      VoiceDiagnostics.log('dart: final is the coach\'s own voice or noise, ignored ${_diagState()}');
      _bargeEnd();
      _duplexTurn = turn;
      if (_state.isResponding) {
        _duplexStarted = false;
      } else {
        _duplexStarted = true;
        unawaited(duplex.replyStarted(turn));
        _duplexReplyEnded(spoken: _voice.whenDone());
      }
      return;
    }
    VoiceTiming.mark('end_of_turn');
    final stopCoach = _coachActive;
    _bargeTimer?.cancel();
    _bargeTimer = null;
    _bargeHeld = false;
    _bargeConfirmed = false;
    if (stopCoach) unawaited(_stopVoice());
    // The interrupted reply is stopped first, so its end is not taken for the end of this turn's reply.
    if (_state.isResponding) await _state.cancelReply();
    if (!mounted || !_listening) return;
    _duplexTurn = turn;
    _duplexStarted = false;
    setState(() => _partial = '');
    await _send(words, fromVoice: true);
    // Not accepted (paywall, consent declined, still replying): no reply will come, so the listener must not wait.
    if (mounted && _duplexTurn == turn && !_state.isResponding) _duplexReplyEnded();
  }

  /// The reply to the current turn is over (or never started): tells the listener once the coach has stopped speaking.
  void _duplexReplyEnded({Future<bool>? spoken}) {
    final turn = _duplexTurn;
    final duplex = _duplex ?? (_speech is DuplexSpeech ? _speech as DuplexSpeech : null);
    if (turn == null || duplex == null) return;
    _duplexTurn = null;
    final gen = _listenGen;
    VoiceDiagnostics.log('dart: reply of turn $turn is over, waiting for the coach to finish speaking');
    unawaited((spoken ?? Future<bool>.value(true)).whenComplete(() {
      VoiceDiagnostics.log('dart: coach finished speaking turn $turn: telling the listener ${_diagState()}');
      unawaited(duplex.replyFinished(turn));
      if (mounted && gen == _listenGen && _listening) _armIdle(gen);
    }));
  }

  /// The app is inactive or in the background: nothing listens or speaks until the user returns and resumes.
  bool _suspended = false;

  /// The composer / talk dock, so snackbars float above it, not over it.
  final _dockKey = GlobalKey();

  late final AppState _state;

  /// The [AppState.dataEpoch] the composer was last checked against.
  late int _dataEpoch;
  late final AppLifecycleListener _lifecycle;
  late final VoiceService _voice;
  late final SpeechService _speech;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state = context.read<AppState>();
    _duplicatesSeen = _state.duplicateTurnsDropped.value;
    _voice = context.read<VoiceService>();
    _speech = context.read<SpeechService>();
    final deviceVoice = _voice;
    if (deviceVoice is DeviceVoiceService) deviceVoice.voiceUnavailable.addListener(_onVoiceUnavailable);
    _dataEpoch = _state.dataEpoch;
    _state.addListener(_onState);
    // Opening the keyboard shows the newest message right above it.
    _focus.addListener(() {
      if (_focus.hasFocus) _showNewest();
    });
    // Back from the paywall that interrupted the chat: what the user was
    // typing or saying is in the composer again (never sent by itself).
    final draft = _state.takeDraft();
    if (draft != null) {
      _input.text = draft;
      _input.selection = TextSelection.collapsed(offset: draft.length);
    }
    // Back from Settings after denying the microphone: check again, so the
    // voice button returns once access is allowed.
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle, onResume: () async {
      // Back from Settings, perhaps with a newly downloaded Premium voice.
      final voice = _voice;
      if (voice is DeviceVoiceService) unawaited(voice.refreshVoices());
      await _speech.recheckPermission();
      if (mounted) setState(() {});
    });
    if (widget.active) WidgetsBinding.instance.addPostFrameCallback((_) => _consumePending());
  }

  @override
  void didUpdateWidget(ChatScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _consumePending());
    }
    if (!widget.active && old.active) {
      // Chat snackbars (Undo, Open Settings, voice notes) do not follow the
      // user to other tabs. After the frame: this runs during build.
      final messenger = ScaffoldMessenger.maybeOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) => messenger?.clearSnackBars());
      if (_voiceMode) _exitVoice();
      // Leaving the chat stops a reply that is still streaming (the HTTP
      // stream is closed); the message is kept and can be retried.
      _state.cancelReply();
    }
  }

  // The keyboard opening or closing: the Scaffold hides it from the body's
  // MediaQuery, so the dock and usage notice are rebuilt here.
  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final deviceVoice = _voice;
    if (deviceVoice is DeviceVoiceService) deviceVoice.voiceUnavailable.removeListener(_onVoiceUnavailable);
    WidgetsBinding.instance.removeObserver(this);
    // A lapsed subscription swapped the tabs for the paywall: keep what was
    // typed, plus whatever was recognized so far, for when the chat reopens.
    // Listening stops below (the microphone is released). Not after "Delete
    // my data" (no longer onboarded), which must leave nothing behind.
    if (_state.onboarded && !_state.canChat) {
      final draft = _input.text.trimRight();
      final words = _listening ? _recordedText(_partial) : '';
      _state.keepDraft(draft.isEmpty || words.isEmpty ? '$draft$words' : '$draft $words');
    }
    _state.cancelReply();
    _state.removeListener(_onState);
    _lifecycle.dispose();
    _justSentTimer?.cancel();
    _clearTurnTimers();
    _listenGen++;
    _voice.stop();
    _cancelCapture();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Reads a finished reply aloud during a voice session; clears the
  /// composer (a restored draft too) after "Delete all conversations" or
  /// "Delete my data".
  void _onState() {
    if (_state.dataEpoch != _dataEpoch) {
      _dataEpoch = _state.dataEpoch;
      _input.clear();
      // A transcript in progress belongs to the deleted data too: stop
      // recognition (a late result of this session is ignored) and drop
      // what was heard so far.
      final wasListening = _listening || _starting;
      _listenGen++;
      _keepListening = false;
      _handsFree = false;
      _clearTurnTimers();
      if (wasListening) _cancelCapture();
      _partial = '';
      if (_listening && mounted) setState(() => _listening = false);
    }
    final responding = _state.isResponding;
    if (responding && _voiceMode && !_suspended) {
      final messages = _state.activeThread?.messages ?? const <ChatMessage>[];
      final last = messages.lastOrNull;
      // Only the reply to the user's message: a new conversation's greeting (added while the send starts) is never
      // read aloud in front of the reply.
      final isReply = messages.length >= 2 && messages[messages.length - 2].isUser;
      if (last != null && isReply && !last.isUser && last.status == MessageStatus.ok && last.text.trim().isNotEmpty) {
        VoiceTiming.mark('ai_first_text');
        // Sentence by sentence as the reply arrives: the coach starts talking after its first sentence instead of
        // after the whole reply (build 55319 waited for the whole reply before the first sound).
        _voice.speakStreaming(CoachIntents.spoken(last.text, messages), _state.selectedCoach, done: false, key: last.id);
        final turn = _duplexTurn;
        if (turn != null && !_duplexStarted && _duplex != null) {
          _duplexStarted = true;
          VoiceDiagnostics.log('dart: reply text started for turn $turn');
          unawaited(_duplex!.replyStarted(turn));
        }
      }
    }
    final duplicates = _state.duplicateTurnsDropped.value;
    final droppedDuplicate = duplicates != _duplicatesSeen;
    _duplicatesSeen = duplicates;
    if (_wasResponding && !responding && droppedDuplicate) {
      // 409 DUPLICATE_REQUEST: the first reply to this turn stands. Nothing is said again; hands-free listens again.
      if (_voiceMode && !_suspended) _listenAfterSpeaking(Future<bool>.value(true));
    } else if (_wasResponding && !responding && _voiceMode && !_suspended) {
      final last = _state.activeThread?.messages.lastOrNull;
      // Only a complete reply is read to the end, never a failed or stopped one.
      if (last != null && !last.isUser && last.status == MessageStatus.ok && last.text.trim().isNotEmpty) {
        VoiceTiming.mark('ai_reply_ready');
        _voice.speakStreaming(CoachIntents.spoken(parseReply(last.text).body, _state.activeThread?.messages ?? const []), _state.selectedCoach,
            done: true, key: last.id);
        _listenAfterSpeaking(_voice.whenDone());
      } else if (last != null && !last.isUser && last.status == MessageStatus.failed && mounted) {
        // A limit, guard, service or network notice is said aloud, exactly as shown under the reply. A used-up
        // allowance (or a subscription problem) ends the hands-free conversation; a passing failure listens again.
        _say(
          replyFailureNotice(context.l10n,
              status: last.status, failure: last.failure, code: last.failedCode, retryAt: last.failedRetryAt),
          thenListen: !VoiceTurns.failureEndsConversation(last.failedCode),
        );
      } else if (last != null && !last.isUser) {
        _voice.stop();
      }
    }
    if (_wasResponding && !responding && _duplexTurn != null) _duplexReplyEnded(spoken: _voice.whenDone());
    _wasResponding = responding;
  }

  // --- Hands-free conversation --------------------------------------------

  /// Says [text] in the coach's voice during a voice session (the device's built-in voice; no server, no AI).
  /// [thenListen]: the microphone re-opens once it has been said to the end (hands-free); otherwise the hands-free
  /// conversation pauses until the user taps the microphone.
  void _say(String text, {bool thenListen = false}) {
    if (!thenListen) _handsFree = false;
    if (!_voiceMode || _suspended || !_voice.available || text.trim().isEmpty) return;
    unawaited(_voice.speak(text, _state.selectedCoach));
    final spoken = _voice.whenDone();
    _saying = text;
    unawaited(spoken.whenComplete(() {
      if (_saying == text) _saying = null;
    }));
    if (thenListen) _listenAfterSpeaking(spoken);
  }

  /// Hands-free: listens again once the coach has finished speaking (never while she speaks, so the microphone
  /// cannot hear her). A stopped or interrupted speech does not re-open it.
  void _listenAfterSpeaking(Future<bool> spoken) {
    if (!_handsFree) return;
    unawaited(spoken.then((toTheEnd) {
      if (!toTheEnd || !mounted || !_handsFree || !_voiceMode || _suspended || !widget.active) return;
      if (_listening || _starting || _captureCancellation != null || _state.isResponding) return;
      _startListening();
    }));
  }

  void _clearTurnTimers() {
    _bargeCancel(); // listening ends: a paused reply is dropped, never resumed
    _bargeQuiet?.cancel();
    _bargeQuiet = null;
    _bargeConfirmed = false;
    _bargeRejected = false;
    _endOfTurnTimer?.cancel();
    _endOfTurnTimer = null;
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  /// Hands-free: the user's turn ends after a natural pause in what they say (longer when the words so far stop
  /// mid-sentence). Restarted by every new partial result.
  void _armEndOfTurn(int gen) {
    if (!_handsFree || _duplex != null) return; // duplex: the native voice activity detector ends the turn
    final words = _recordedText(_partial);
    if (words.isEmpty) return;
    _idleTimer?.cancel();
    _idleTimer = null;
    _endOfTurnTimer?.cancel();
    _endOfTurnTimer = Timer(VoiceTurns.endOfTurnPause(words), () {
      _endOfTurnTimer = null;
      if (!mounted || gen != _listenGen || !_listening || !_keepListening || !_handsFree) return;
      VoiceTiming.mark('end_of_turn');
      _keepListening = false;
      // Sent at once: no fixed delay between the end of the turn and the request.
      if (!_starting) unawaited(_finishListening(gen));
    });
  }

  /// Hands-free: nothing heard for [VoiceTurns.idleTimeout] ends listening; the coach says she will be there.
  void _armIdle(int gen) {
    if (!_handsFree) return;
    _idleTimer?.cancel();
    _idleTimer = Timer(VoiceTurns.idleTimeout, () async {
      _idleTimer = null;
      if (!mounted || gen != _listenGen || !_listening) return;
      if (_duplex != null && (_duplexTurn != null || _state.isResponding || _voice.speaking.value || _recordedText(_partial).isNotEmpty)) {
        // The microphone stays open through a reply: only a quiet conversation ends.
        _armIdle(gen);
        return;
      }
      if (_recordedText(_partial).isNotEmpty) return;
      VoiceDiagnostics.log('dart: idle timeout (${VoiceTurns.idleTimeout.inSeconds}s of quiet): ending the conversation');
      _listenGen++;
      _keepListening = false;
      _recordedSegments.clear();
      setState(() {
        _listening = false;
        _partial = '';
      });
      // The microphone is released before the coach speaks.
      await _cancelCapture();
      if (!mounted) return;
      _say(_speechNotice.voiceIdleEnd);
    });
  }

  /// Privacy: the app went inactive (screen lock, Control Center, a call or Siri) or to the background. Listening
  /// stops at once (the recognizer is canceled, which releases the microphone and the audio session and keeps no
  /// audio), the coach stops speaking, and nothing resumes by itself: the user taps the microphone on return.
  void _onLifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _suspended = false;
      return;
    }
    if (state == AppLifecycleState.detached || _suspended) return;
    _suspended = true;
    if (!_voiceMode && !_listening && !_starting) return;
    final cancelCapture = _listening || _starting;
    _handsFree = false;
    _clearTurnTimers();
    _listenGen++;
    _keepListening = false;
    _recordedSegments.clear();
    if (cancelCapture) _cancelCapture();
    unawaited(_stopVoice());
    if (mounted) {
      setState(() {
        _listening = false;
        _partial = '';
      });
    }
  }

  void _consumePending() {
    if (!mounted) return;
    final shell = context.read<ShellController>();
    final prompt = shell.takePrompt();
    final voice = shell.takeVoice();
    if (!_state.canChat) {
      if (prompt != null || voice) showPaywall(context);
      return;
    }
    if (voice && _speech.available) _enterVoice();
    if (prompt != null) _send(prompt);
  }

  /// Sends [text]. From the composer ([fromComposer]), the field is cleared
  /// only once the message is accepted: while a reply is still streaming
  /// nothing is sent and the text stays in the field. A voice transcript
  /// ([fromVoice]) that cannot be sent is put in the composer instead of
  /// being dropped.
  Future<void> _send(String text, {bool fromComposer = false, bool fromVoice = false}) async {
    if (text.trim().isEmpty) return;
    if (!_state.canChat) {
      // A lapsed subscription: what was said waits in the composer.
      if (fromVoice) _keepTranscript(text, note: false);
      showPaywall(context);
      return;
    }
    if (_state.isResponding) {
      if (fromVoice) _keepTranscript(text);
      return;
    }
    if (!_state.aiConsentGiven && !await _askAiConsent()) {
      // "Not now": nothing is sent; what was said waits in the composer.
      if (fromVoice) _keepTranscript(text, note: false);
      return;
    }
    // The speech engine can fail to report that it stopped (seen on iPhone): never let that block a send. The wait is
    // only for a coach who is still speaking; otherwise the message goes at once.
    if (_voice.speaking.value) {
      await _stopVoice();
    } else {
      unawaited(_stopVoice());
    }
    // Left the chat while waiting: leaving stops a reply, so nothing is sent. Typed text is still in the composer; what
    // was said is put there too.
    if (!mounted || !widget.active) {
      if (mounted && fromVoice) _keepTranscript(text, note: false);
      return;
    }
    if (fromVoice) VoiceTiming.mark('coach_send');
    final sent = await _state.sendMessage(text, spoken: fromVoice, onAccepted: () {
      if (fromComposer && mounted && _input.text == text) _input.clear();
      _justSent = true;
      _justSentTimer?.cancel();
      _justSentTimer = Timer(stopGuard, () => _justSent = false);
      // The user's message and the reply appear at the bottom: show them even if the list was scrolled up.
      if (mounted) _showNewest();
    });
    if (!sent && fromVoice && mounted) _keepTranscript(text, note: _state.canChat);
  }

  /// "Try again": like sending, it first asks for the AI data-sharing
  /// consent when that was withdrawn (You › Privacy); "Not now" sends
  /// nothing (re-test R2).
  Future<void> _retry() async {
    if (_state.isResponding) return;
    if (!_state.aiConsentGiven && !await _askAiConsent()) return;
    await _state.retryLastReply();
  }

  /// Asks once, before anything is sent, for permission to share the user's
  /// messages with the third-party AI provider (App Store Guideline
  /// 5.1.2(i)). True (and stored) when the user agreed.
  Future<bool> _askAiConsent() async {
    final l = context.l10n;
    final ok = await showConfirmDialog(context, l.aiConsentTitle, l.aiConsentBody, l.aiConsentAgree,
        actionColor: AppColors.gold, cancelLabel: l.aiConsentNotNow);
    if (!ok || !mounted) return false;
    await _state.giveAiConsent();
    return true;
  }

  /// Puts a voice transcript that could not be sent into the composer (after
  /// any draft already there), so what the user said is never lost. [note]
  /// says so ("still replying"); not when the paywall explains instead.
  void _keepTranscript(String text, {bool note = true}) {
    if (!mounted) return;
    final words = text.trim();
    final draft = _input.text.trimRight();
    _input.text = draft.isEmpty ? words : '$draft $words';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    if (!note) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: const ValueKey('voice-kept-in-composer'),
      behavior: SnackBarBehavior.floating,
      margin: _aboveDock(),
      content: Text(context.l10n.voiceKeptInComposer),
    ));
  }

  /// The coach's own voice could not read a sentence. Nothing else reads it: the reply stays on screen and this says
  /// so, once, until the voice is heard again.
  void _onVoiceUnavailable() {
    final voice = _voice;
    if (!mounted || !widget.active || voice is! DeviceVoiceService || !voice.voiceUnavailable.value) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: const ValueKey('voice-unavailable'),
      duration: snackBarDuration,
      behavior: SnackBarBehavior.floating,
      margin: _aboveDock(),
      content: Text(context.l10n.voiceUnavailableNotice),
    ));
  }

  /// How long a chat snackbar with an action stays up. It never persists:
  /// SnackBars with an action do by default, covering the composer.
  static const snackBarDuration = Duration(seconds: 5);

  /// A floating snackbar's margin that keeps it above the composer (or the
  /// talk dock) instead of over it; at most a third of the screen up.
  EdgeInsets _aboveDock() {
    final box = _dockKey.currentContext?.findRenderObject() as RenderBox?;
    final dock = box != null && box.hasSize ? box.size.height : 0.0;
    final lift = dock.clamp(0.0, MediaQuery.sizeOf(context).height / 3);
    return EdgeInsets.fromLTRB(15, 5, 15, 10 + lift);
  }

  // Voice notices follow the language being recognized, including when a
  // Spanish coach is selected in an English interface.
  AppLocalizations get _speechNotice => lookupAppLocalizations(AppLocales.of(
        ReplyLanguage.forMic(_state.selectedCoach, _state.activeThread?.messages ?? const []),
      ));

  /// "I didn't catch that": listening ended with nothing heard.
  void _showNoSpeech() {
    final text = _handsFree ? _speechNotice.voiceNoSpeechListening : _speechNotice.voiceNoSpeech;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: const ValueKey('voice-no-speech'),
      behavior: SnackBarBehavior.floating,
      margin: _aboveDock(),
      content: Text(text),
    ));
    _say(text, thenListen: _handsFree);
  }

  // --- Voice session ------------------------------------------------------

  Future<void> _enterVoice({bool record = false}) async {
    VoiceDiagnostics.log('dart: voice mode entered (record=$record)');
    if (!await _speech.ensureReady()) {
      if (mounted) {
        setState(() {});
        // Still "available" means permission is fine but the recognizer is
        // not (e.g. Siri & Dictation off): say so, not "permission needed".
        if (_speech.available) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_speechNotice.voiceRecognitionUnavailable)));
        } else {
          _showPermissionNeeded();
        }
      }
      return;
    }
    if (!mounted || !widget.active || !_state.canChat) return;
    _focus.unfocus();
    _voice.warmUp();
    _handsFree = _canHandsFree;
    setState(() => _voiceMode = true);
    if (record) await _startListening();
  }

  /// Once, when a voice conversation ends: if the coach only has a basic system voice on this device, a short,
  /// dismissible tip says a Premium voice sounds more natural ("How" opens the steps). Never while the mic listens.
  void _maybeShowVoiceTip() {
    final voice = _voice;
    if (!mounted || voice is! DeviceVoiceService || !voice.appleVoiceBackup || _state.voiceTipShown) return;
    if (voice.hasNaturalVoice(_state.selectedCoach)) return;
    unawaited(_state.markVoiceTipShown());
    final l = context.l10n;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: const ValueKey('voice-quality-tip'),
      persist: false,
      duration: snackBarDuration,
      behavior: SnackBarBehavior.floating,
      margin: _aboveDock(),
      content: Text(l.voiceQualityTip),
      action: SnackBarAction(label: l.voiceQualityHow, onPressed: () => showPremiumVoiceTip(context)),
    ));
  }

  void _exitVoice() {
    VoiceDiagnostics.log('dart: voice mode exit ${_diagState()}');
    _voice.stop();
    _handsFree = false;
    _clearTurnTimers();
    _listenGen++;
    _keepListening = false;
    if (_listening) _cancelCapture();
    setState(() {
      _voiceMode = false;
      _listening = false;
      _partial = '';
    });
  }

  /// "Type instead": the voice conversation ends from the dock (not from a tab switch, which runs during build).
  void _typeInstead() {
    _exitVoice();
    _maybeShowVoiceTip();
  }

  /// Starts recording on a tap. A second tap during startup requests the
  /// transcript as soon as recognition starts.
  Future<void> _startListening() async {
    if (_listening || _starting || _captureCancellation != null || _state.isResponding || !_state.canChat) return;
    final gen = ++_listenGen;
    _keepListening = true;
    _recordedSegments.clear();
    setState(() {
      _listening = true;
      _partial = '';
    });
    HapticFeedback.lightImpact();
    // A short sound says "your turn" (before the microphone opens, so it is not recorded).
    if (_handsFree) unawaited(SystemSound.play(SystemSoundType.click));
    // Stop any spoken reply before starting recognition so the microphone
    // does not hear the coach.
    _starting = true;
    if (_voice.speaking.value) {
      await _stopVoice();
    } else {
      unawaited(_stopVoice());
    }
    if (!mounted || gen != _listenGen) {
      _starting = false;
      return;
    }
    _starting = false;
    VoiceTiming.start();
    _voice.warmUp();
    await _recognizeSegment(gen);
    if (mounted && gen == _listenGen && _listening && _keepListening && _recordedText(_partial).isEmpty) _armIdle(gen);
  }

  Future<void> _recognizeSegment(int gen) async {
    if (!mounted || gen != _listenGen) return;
    _starting = true;
    _segmentEnded = false;
    // The coach's language, or the other one if the user's last message was
    // in it; each with its regional fallbacks (es-MX → es-US → es-ES → es).
    final micLanguage = _micLanguage ?? ReplyLanguage.forMic(_state.selectedCoach, _state.activeThread?.messages ?? const []);
    final locales = SpeechService.localesFor(micLanguage);
    final Object speechObject = _speech;
    VoiceDiagnostics.log('dart: listening starts. duplex selected=${_duplex != null} '
        '(speech is DuplexSpeech=${speechObject is DuplexSpeech}, '
        'duplexActive=${speechObject is DuplexSpeech && speechObject.duplexActive}, handsFree=$_handsFree) ${_diagState()}');
    final ended = Completer<String>();
    _duplexTurn = null;
    _duplexStarted = false;
    _duplex?.listenDuplex(onTurnStart: _onDuplexTurnStart, onFinal: (t, n, i) => unawaited(_onDuplexFinal(t, n, i)));
    final result = await _speech.start(
      localeId: locales.first,
      fallbackLocales: locales.sublist(1),
      onWords: (w) {
        if (w.isNotEmpty && gen == _listenGen) VoiceTiming.mark('transcription_first_partial');
        if (gen == _listenGen) _bargeWords(w);
        if (mounted && gen == _listenGen && !ended.isCompleted) {
          setState(() => _partial = w);
          _armEndOfTurn(gen);
        }
      },
      onUnsupported: () {
        if (!mounted || gen != _listenGen) return;
        // On iPhone this also comes when the audio route is lost mid-recording (a call, AirPods taken out): that is
        // an interruption, not an unsupported language.
        final speech = _speech;
        _listenFailed(SpeechStart.unsupported, interrupted: speech is DeviceSpeechService && speech.interrupted);
      },
      onEnded: (words) {
        if (!mounted || gen != _listenGen || ended.isCompleted) return;
        if (_speech.permissionDenied) {
          _listenFailed(SpeechStart.denied);
        } else {
          ended.complete(words);
        }
      },
    );
    if (!mounted || gen != _listenGen) {
      // Hold off another start until the abandoned recognizer is released.
      if (result == SpeechStart.started) {
        await _captureCancellation;
        await _cancelCapture();
      }
      _starting = false;
      return;
    }
    _starting = false;
    VoiceDiagnostics.log('dart: speech start result=$result');
    if (result != SpeechStart.started) {
      final speech = _speech;
      // A native start that was canceled (a stop came first) is an interruption, not an unsupported language.
      _listenFailed(result, interrupted: speech is DeviceSpeechService && speech.interrupted);
      return;
    }
    if (!_keepListening) {
      await _finishListening(gen);
      return;
    }
    unawaited(ended.future.then((words) async {
      if (!mounted || gen != _listenGen || !_keepListening) return;
      _segmentEnded = true;
      if (words.trim().isNotEmpty) _recordedSegments.add(words.trim());
      setState(() => _partial = '');
      // The platform may end a dictation segment during a pause. A
      // recognizer boundary does not end or submit the user's recording.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (_keepListening) await _recognizeSegment(gen);
    }));
  }

  void _listenFailed(SpeechStart why, {bool interrupted = false}) {
    VoiceDiagnostics.log('dart: listening failed why=$why interrupted=$interrupted ${_diagState()}');
    final draft = _recordedText(_partial);
    final gen = ++_listenGen;
    _keepListening = false;
    _clearTurnTimers();
    final released = _cancelCapture();
    _recordedSegments.clear();
    if (draft.isNotEmpty) _keepTranscript(draft, note: false);
    setState(() {
      _listening = false;
      _partial = '';
      if (draft.isNotEmpty) _voiceMode = false;
    });
    final String notice;
    if (why == SpeechStart.denied) {
      notice = _speechNotice.voicePermissionNeeded;
      _showPermissionNeeded();
    } else {
      notice = draft.isNotEmpty
          ? _speechNotice.voiceRecordingIncomplete
          : interrupted
              ? _speechNotice.voiceListeningInterrupted
              : _speechNotice.voiceLanguageUnsupported;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(notice)));
    }
    // Said aloud too, once the microphone is released; the hands-free conversation pauses. Not after End
    // conversation, a new turn or the app leaving the foreground meanwhile (each moves _listenGen on).
    _handsFree = false;
    unawaited(released.whenComplete(() {
      if (!mounted || gen != _listenGen) return;
      _say(notice);
    }));
    // The temporary diagnostic log opens by itself after a failed hands-free start (not after a denied permission).
    final Object speech = _speech;
    if (kVoiceDiagnosticsEnabled && why != SpeechStart.denied && speech is DuplexSpeech && speech.duplexActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(showVoiceDiagnostics(context));
      });
    }
  }

  /// Microphone or speech permission denied: says so, with "Open Settings"
  /// where the system allows it.
  void _showPermissionNeeded() {
    final l = _speechNotice;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: const ValueKey('voice-permission-snackbar'),
      persist: false,
      duration: snackBarDuration,
      behavior: SnackBarBehavior.floating,
      margin: _aboveDock(),
      content: Text(l.voicePermissionNeeded),
      action: _speech.canOpenSettings
          ? SnackBarAction(key: const ValueKey('voice-open-settings'), label: l.openSettings, onPressed: _speech.openSettings)
          : null,
    ));
  }

  /// A compact view of the voice state for the diagnostic log.
  String _diagState() => '[voiceMode=$_voiceMode listening=$_listening starting=$_starting handsFree=$_handsFree '
      'duplexTurn=$_duplexTurn responding=${_state.isResponding} speaking=${_voice.speaking.value}]';

  Future<void> _toggleListening() async {
    VoiceDiagnostics.log('dart: mic tapped ${_diagState()}');
    if (_listening) {
      if (!_keepListening) return;
      _keepListening = false;
      if (!_starting) await _finishListening(_listenGen);
    } else {
      // Tapping the microphone (also to interrupt the coach) starts or resumes the hands-free conversation.
      _handsFree = _canHandsFree;
      // Interrupting the coach while her reply is still arriving stops that reply (it can be retried).
      if (_state.isResponding && _voice.speaking.value) await _state.cancelReply();
      if (!mounted) return;
      await _startListening();
    }
  }

  Future<void> _finishListening(int gen) async {
    if (!_listening || gen != _listenGen) return;
    _clearTurnTimers();
    final mine = ++_listenGen;
    VoiceTiming.mark('speech_released');
    String? words;
    try {
      words = _segmentEnded ? '' : await _speech.stop().timeout(stopWait);
    } catch (_) {
      if (mine == _listenGen) unawaited(_cancelCapture());
    }
    if (!mounted || mine != _listenGen) return;
    VoiceTiming.mark('transcription_ready');
    final text = _recordedText(words ?? _partial);
    _recordedSegments.clear();
    if (words == null && text.isNotEmpty) _keepTranscript(text, note: false);
    setState(() {
      _listening = false;
      _partial = '';
      if (words == null && text.isNotEmpty) _voiceMode = false;
    });
    if (words == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_speechNotice.voiceRecordingIncomplete)),
      );
      _say(_speechNotice.voiceRecordingIncomplete);
    } else if (text.isNotEmpty) {
      await _send(text, fromVoice: true);
    } else if (_duplex != null) {
      // Tapped to stop with nothing said: the conversation pauses (no "I didn't catch that"); the coach stops too.
      _handsFree = false;
      _duplexTurn = null;
      unawaited(_state.cancelReply());
      unawaited(_stopVoice());
    } else {
      _showNoSpeech();
    }
  }

  Future<void> _cancelCapture() => _captureCancellation ??= Future<void>.sync(_speech.cancel)
      .whenComplete(() => _captureCancellation = null);

  void _stopVoiceTurn() {
    VoiceDiagnostics.log('dart: stop/end conversation tapped ${_diagState()}');
    final cancelCapture = _listening || _starting;
    _handsFree = false;
    _clearTurnTimers();
    _listenGen++;
    _keepListening = false;
    if (cancelCapture) _cancelCapture();
    _state.cancelReply();
    unawaited(_stopVoice());
    setState(() {
      _listening = false;
      _partial = '';
    });
    // End conversation.
    _maybeShowVoiceTip();
  }

  // --- UI -----------------------------------------------------------------

  void _openMicLanguage() {
    final l = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (language, label) in <(CoachLanguage?, String)>[
              (null, l.voiceLanguageAutomatic),
              (CoachLanguage.en, l.languageNameEn),
              (CoachLanguage.es, l.languageNameEs),
            ])
              ListTile(
                title: Text(label),
                selected: _micLanguage == language,
                onTap: () {
                  setState(() => _micLanguage = language);
                  Navigator.pop(sheet);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _openMenu() {
    final coach = _state.selectedCoach;
    final l = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
         child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_state.canChat)
            _SheetTile(
              key: const ValueKey('menu-new'),
              icon: Icons.add_comment_outlined,
              label: l.newConversation,
              onTap: () {
                Navigator.pop(ctx);
                _state.createThread();
              },
            ),
            if (_state.canChat && AIConfig.hasCoachBackend)
              _SheetTile(
                key: const ValueKey('menu-photo-coach'),
                icon: Icons.photo_outlined,
                label: Localizations.localeOf(context).languageCode == 'es' ? 'Coach de fotos' : 'Photo coach',
                onTap: () async {
                  Navigator.pop(ctx);
                  if (!_state.aiConsentGiven && !await _askAiConsent()) return;
                  if (!mounted || !_state.canChat) return;
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => PhotoCoachScreen(
                      backend: BackendAIService(endpoint: AIConfig.coachBackendUrl),
                      canSend: () => mounted && _state.canChat && _state.aiConsentGiven,
                    ),
                  ));
                },
              ),
            if (_voiceMode && _state.canChat)
              _SheetTile(
                key: const ValueKey('menu-mic-language'),
                icon: Icons.language_rounded,
                label: l.voiceRecognitionLanguage,
                onTap: () {
                  Navigator.pop(ctx);
                  _openMicLanguage();
                },
              ),
            if (kVoiceDiagnosticsEnabled && _speech is DuplexSpeech && (_speech as DuplexSpeech).duplexActive)
              _SheetTile(
                key: const ValueKey('menu-voice-diagnostics'),
                icon: Icons.bug_report_outlined,
                label: 'Voice diagnostics (temporary)',
                onTap: () {
                  Navigator.pop(ctx);
                  showVoiceDiagnostics(context);
                },
              ),
            _SheetTile(
              key: const ValueKey('menu-history'),
              icon: Icons.history_rounded,
              label: l.pastConversationsWith(coach.name),
              onTap: () {
                Navigator.pop(ctx);
                _openHistory();
              },
            ),
            _SheetTile(
              key: const ValueKey('menu-switch'),
              icon: Icons.swap_horiz_rounded,
              label: l.switchCoach,
              onTap: () {
                Navigator.pop(ctx);
                context.read<ShellController>().go(AppTab.coaches);
              },
            ),
            _SheetTile(
              key: const ValueKey('menu-get-help'),
              icon: Icons.health_and_safety_outlined,
              label: l.getHelpNow,
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(GetHelpScreen.route(firstCountry: _state.deviceCountry));
              },
            ),
            if (!_speech.available)
              Padding(
                key: const ValueKey('voice-unavailable'),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.mic_off_outlined, size: 20, color: AppColors.faint),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // A denied permission is not "not available on
                          // this device": it can be allowed again in Settings.
                          Text(
                            _speech.permissionDenied ? l.voicePermissionDeniedNote(coach.name) : l.voiceUnavailableNote(coach.name),
                            key: const ValueKey('voice-unavailable-note'),
                            style: AppText.small,
                          ),
                          if (_speech.permissionDenied && _speech.canOpenSettings)
                            TextButton(
                              key: const ValueKey('menu-open-settings'),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(44, 44),
                                foregroundColor: AppColors.gold,
                              ),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _speech.openSettings();
                              },
                              child: Text(l.openSettings),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
         ),
        ),
      ),
    );
  }

  void _openHistory() {
    final coach = _state.selectedCoach;
    final l = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final threads = _state.threadsFor(coach);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
            child: threads.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(l.noSavedConversations, style: AppText.body),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Text(l.conversationsWith(coach.name), style: AppText.name.copyWith(fontSize: 22)),
                      ),
                      for (final t in threads)
                        ListTile(
                          minTileHeight: 56,
                          title: Text(AppState.threadTitle(t.title, l), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.label),
                          // Plain text: no markdown markers or OPTIONS line,
                          // on screen or in what VoiceOver reads.
                          subtitle: Text(plainPreview(t.preview),
                              key: ValueKey('history-preview-${t.id}'),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.small),
                          trailing: IconButton(
                            key: ValueKey('history-delete-${t.id}'),
                            tooltip: l.deleteConversation,
                            // 48x48 on every platform (desktop/web density
                            // would shrink it to 40x40).
                            visualDensity: VisualDensity.standard,
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.faint),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _deleteWithUndo(t.id);
                            },
                          ),
                          onTap: () {
                            _state.openThread(t.id);
                            Navigator.pop(ctx);
                          },
                        ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  /// Deletes a conversation from Past conversations at once, with Undo in a
  /// SnackBar (Undo saves it back).
  Future<void> _deleteWithUndo(String id) async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final wasOpen = _state.activeThread?.id == id;
    final margin = _aboveDock();
    final removed = await _state.deleteThread(id);
    if (removed == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: const ValueKey('conversation-deleted'),
        // Closes by itself and floats above the composer; Undo is refused
        // after "Delete all conversations" or "Delete my data".
        persist: false,
        duration: snackBarDuration,
        behavior: SnackBarBehavior.floating,
        margin: margin,
        // Whole words at large text ("Conversación eliminada." never breaks
        // inside a word).
        content: WholeWordsText(l.conversationDeleted, key: const ValueKey('conversation-deleted-text')),
        action: SnackBarAction(
          key: const ValueKey('undo-delete'),
          label: l.undo,
          onPressed: () => _state.restoreThread(removed, reopen: wasOpen),
        ),
      ));
  }

  /// Whether the avatar is hidden in the voice conversation: the user's saved
  /// choice, else by screen. A small phone (iPhone SE, 12 mini), a short
  /// (landscape) screen and large text start with the avatar hidden, so the
  /// conversation always has room; tall screens start with it shown.
  static bool avatarCollapsed(BuildContext context, bool? saved) {
    if (saved != null) return saved;
    final size = MediaQuery.sizeOf(context);
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return large || size.width <= kSmallPhoneWidth || size.height < kTallScreenHeight;
  }

  /// Widest phone treated as small (iPhone SE and 12 mini are 375 pt).
  static const double kSmallPhoneWidth = 380;

  /// Screens shorter than this start with the avatar hidden.
  static const double kTallScreenHeight = 800;

  /// Tallest the voice stage may be: with the keyboard up the controls row
  /// and a peek of the subtitle; otherwise half the screen (it scrolls
  /// beyond that, so the talk dock is never pushed off screen).
  double _stageCap(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (_keyboardOpen(context)) {
      final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
      return large ? _Stage.controlsHeight + _Stage.bottomMargin : math.max(size.height * 0.18, _Stage.controlsHeight + _Stage.bottomMargin + 8);
    }
    return size.height * 0.5;
  }

  /// The on-screen keyboard is up. The Scaffold hides its inset from the body's
  /// MediaQuery, so this asks the view itself.
  static bool _keyboardOpen(BuildContext context) => MediaQueryData.fromView(View.of(context)).viewInsets.bottom > 0;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // Rebuild when the subscription changes; AppState.canChat reads it.
    context.watch<StoreService>();
    final coach = state.selectedCoach;
    final entitled = state.canChat;
    // A lapsed subscription locks the composer, but the user's own saved
    // conversations stay readable, and the menu (Past conversations, delete
    // one) stays usable (QA M-1).
    final readOnly = !entitled && state.threadsFor(coach).any((t) => t.messages.any((m) => m.isUser));
    final showStage = _voiceMode && entitled && _voice is LipSyncSource;
    final avatarHidden = avatarCollapsed(context, state.voiceAvatarCollapsed);
    final top = MediaQuery.paddingOf(context).top;

    return ValueListenableBuilder<bool>(
      valueListenable: _voice.speaking,
      builder: (context, speaking, _) {
        return Column(
          children: [
            // Opaque espresso header with a hairline: the thread scrolls
            // cleanly beneath it instead of showing through.
            DecoratedBox(
              key: const ValueKey('chat-header'),
              decoration: const BoxDecoration(
                color: AppColors.background,
                border: Border(bottom: BorderSide(color: AppColors.line)),
              ),
              child: Column(
                children: [
                  SizedBox(height: top),
                  ContentWidth(
                    child: _Header(
                      coach: coach,
                      speaking: speaking,
                      showPortrait: !_voiceMode || showStage,
                      onMenu: entitled || readOnly ? _openMenu : null,
                    ),
                  ),
                ],
              ),
            ),
            if (showStage)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: _stageCap(context)),
                child: SingleChildScrollView(
                  key: const ValueKey('voice-stage-scroll'),
                  child: ContentWidth(
                    child: _Stage(
                      coach: coach,
                      speaking: speaking,
                      mood: CoachStageAvatar.moodFor(
                        speaking: speaking,
                        listening: _listening && !state.isResponding,
                        responding: state.isResponding,
                      ),
                      lipSync: (_voice as LipSyncSource).lipSync,
                      replyText: _latestReplyText(state),
                      responding: state.isResponding,
                      avatarHidden: avatarHidden,
                      onToggleAvatar: () => state.setVoiceAvatarCollapsed(!avatarHidden),
                      compact: _keyboardOpen(context),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: entitled || readOnly
                  ? _MessageList(
                      controller: _scroll,
                      coach: coach,
                      onStarter: _send,
                      onRetry: _retry,
                      showIntro: !_voiceMode,
                      readOnly: !entitled,
                    )
                  : _Locked(coach: coach),
            ),
            if (readOnly) ContentWidth(child: _LockedBar(coach: coach)),
            // With the keyboard up at large text the room is needed for the
            // conversation and the controls; the notice returns with it closed.
            if (entitled &&
                MediaQuery.sizeOf(context).height >= 500 &&
                !(_keyboardOpen(context) && MediaQuery.textScalerOf(context).scale(1) > 1.3))
              const ContentWidth(child: _UsageNotice()),
            if (entitled)
              ContentWidth(
                key: _dockKey,
                child: _voiceMode
                    ? _VoiceDock(
                        // With the duplex microphone open through the reply, the dock shows whose turn it is.
                        listening: _listening && !(_duplex != null && (speaking || state.isResponding)),
                        speaking: speaking,
                        endsConversation: _canHandsFree,
                        partial: _recordedText(_partial),
                        busy: state.isResponding,
                        canStop: _listening || speaking || state.isResponding,
                        onToggle: _toggleListening,
                        onKeyboard: _typeInstead,
                        onStop: _stopVoiceTurn,
                      )
                    : _Composer(
                        controller: _input,
                        focus: _focus,
                        hint: context.l10n.messageHint(coach.name),
                        busy: state.isResponding,
                        onSend: () => _send(_input.text, fromComposer: true),
                        onStop: _stopReply,
                        onVoice: _speech.available && !state.isResponding ? () => _enterVoice(record: true) : null,
                      ),
              ),
          ],
        );
      },
    );
  }

  /// The text of the coach's latest reply (or the greeting): the source of
  /// the live subtitle. The reply itself is shown in the message list only.
  String _latestReplyText(AppState state) {
    final msgs = state.activeThread?.messages ?? const <ChatMessage>[];
    for (var i = msgs.length - 1; i >= 0; i--) {
      if (!msgs[i].isUser) return parseReply(msgs[i].text).body.replaceAll('**', '');
    }
    return state.selectedCoach.greeting.replaceAll('**', '');
  }
}

class _SheetTile extends StatelessWidget {
  const _SheetTile({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        minTileHeight: 52,
        leading: Icon(icon, color: AppColors.gold),
        title: Text(label, style: AppText.label),
        onTap: onTap,
      );
}

/// Largest text scale for the chat header's "AI dating coach · English" line.
const double kHeaderSubtitleMaxScale = 1.4;

class _Header extends StatelessWidget {
  const _Header({required this.coach, required this.speaking, required this.showPortrait, required this.onMenu});
  final Coach coach;
  final bool speaking;
  final bool showPortrait;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Row(
        children: [
          if (showPortrait) ...[
            CoachAvatar(coach: coach, size: 40, speaking: speaking, semanticLabel: l.coachPortrait(coach.name)),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(coach.name,
                      style: const TextStyle(fontFamily: AppFonts.serif, fontSize: 21, fontWeight: FontWeight.w500, color: AppColors.text, height: 1.15)),
                ),
                // One line at any text size: the size is capped for this
                // subtitle only, and an ellipsis catches what is left (VoiceOver
                // still reads it in full). "AI" comes first, so it always shows.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: kHeaderSubtitleMaxScale,
                  child: Text(l.aiLabelShort,
                      key: const ValueKey('ai-label'),
                      semanticsLabel: l.aiLabel(coach),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                ),
              ],
            ),
          ),
          if (onMenu != null)
            CircleIconButton(
              key: const ValueKey('chat-menu'),
              icon: Icons.more_horiz_rounded,
              tooltip: l.conversationOptions,
              onPressed: onMenu,
            ),
        ],
      ),
    );
  }
}

/// Voice-mode stage: the coach as an animated portrait (lib/avatar/:
/// on-device frame compositing with lip-sync to the device's speech; the
/// still portrait under Reduce Motion), a soft glow while speaking, the
/// session timer and a short live subtitle. Not video. The avatar can be
/// hidden ([avatarHidden]): the stage is then only the controls row and the
/// subtitle, and the coach stays as the circle in the header.
class _Stage extends StatefulWidget {
  const _Stage({
    required this.coach,
    required this.speaking,
    required this.mood,
    required this.lipSync,
    required this.replyText,
    required this.responding,
    required this.avatarHidden,
    required this.onToggleAvatar,
    this.compact = false,
  });

  /// With the keyboard open the portrait is dropped (the controls row and
  /// subtitle stay), so the talk dock stays above the keyboard.
  final bool compact;
  static const double bottomMargin = 8;
  static const double controlsHeight = 44;

  final Coach coach;
  final bool speaking;
  final AvatarMood mood;
  final LipSyncDriver? lipSync;

  /// The coach's latest reply: the subtitle shows one sentence of it.
  final String replyText;
  final bool responding;
  final bool avatarHidden;
  final VoidCallback onToggleAvatar;

  @override
  State<_Stage> createState() => _StageState();
}

class _StageState extends State<_Stage> {
  // Keep the transcript as the only copy by default. Captions are optional.
  bool captions = false;
  final _voiceStarted = DateTime.now();
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get elapsed {
    final d = DateTime.now().difference(_voiceStarted);
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final _Stage(:coach, :speaking, :mood, :lipSync, :replyText, :responding, :avatarHidden, :onToggleAvatar, :compact) = widget;
    const controlsHeight = _Stage.controlsHeight;
    const bottomMargin = _Stage.bottomMargin;
    void onToggleCaptions() => setState(() => captions = !captions);
    final l = context.l10n;
    final showPortrait = !compact && !avatarHidden;
    final controls = SizedBox(
      height: controlsHeight,
      child: Row(
        key: const ValueKey('voice-stage-controls'),
        children: [
          Expanded(
            // One line, scaled down to fit, so the row is always as tall as
            // the buttons at any text size.
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: GlassChip(key: const ValueKey('voice-timer'), label: l.voiceSession(elapsed)),
              ),
            ),
          ),
          CircleIconButton(
            key: const ValueKey('toggle-captions'),
            icon: captions ? Icons.closed_caption_rounded : Icons.closed_caption_off_outlined,
            tooltip: captions ? l.hideCaptions : l.showCaptions,
            onPressed: onToggleCaptions,
            filled: true,
            size: controlsHeight,
          ),
          const SizedBox(width: 4),
          CircleIconButton(
            key: const ValueKey('toggle-avatar'),
            icon: avatarHidden ? Icons.face_rounded : Icons.expand_less_rounded,
            tooltip: avatarHidden ? l.showAvatar : l.hideAvatar,
            onPressed: onToggleAvatar,
            filled: true,
            size: controlsHeight,
          ),
        ],
      ),
    );
    // A short (landscape) screen keeps its room for the conversation: no subtitle.
    final short = MediaQuery.sizeOf(context).height < 500;
    final subtitle = captions && !short
        ? Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _Subtitle(
              key: const ValueKey('voice-subtitle'),
              speaking: speaking,
              responding: responding,
              lipSync: lipSync,
              replyText: replyText,
            ),
          )
        : const SizedBox.shrink();
    return AnimatedContainer(
      // The speaking glow fades in, unless Reduce Motion is on.
      duration: motion(context, const Duration(milliseconds: 400)),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, bottomMargin),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: speaking ? const Color(0x99DDB67F) : AppColors.line),
        boxShadow: speaking ? const [BoxShadow(color: Color(0x40DDB67F), blurRadius: 28, spreadRadius: 1)] : const [],
      ),
      clipBehavior: Clip.antiAlias,
      child: showPortrait
          // The avatar window on the left (the whole face, from the hair to
          // the chin; nothing is drawn over it), the timer, buttons and the
          // live subtitle beside it.
          ? LayoutBuilder(builder: (context, box) {
              final win = CoachStageAvatar.windowSize(box.maxWidth, screenHeight: MediaQuery.sizeOf(context).height);
              return Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      key: const ValueKey('avatar-window'),
                      width: win.width,
                      height: win.height,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.line2),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: CoachStageAvatar(coach: coach, mood: mood, lipSync: lipSync),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          controls,
                          Padding(padding: const EdgeInsets.only(right: 8), child: subtitle),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            })
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(12, 0, 6, 0), child: controls),
                if (captions && !short) Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 10), child: subtitle),
              ],
            ),
    );
  }
}

/// The live subtitle: the sentence being spoken, at most three lines, never
/// the whole reply (that is in the message list). It follows the speech
/// through the lip-sync timeline's word that is being said; before and
/// between speech it shows the first sentence of the latest reply, and
/// nothing while the coach is still writing. Its text size stops growing at
/// 1.3x so it stays short.
class _Subtitle extends StatefulWidget {
  const _Subtitle({super.key, required this.speaking, required this.responding, required this.lipSync, required this.replyText});
  final bool speaking;
  final bool responding;
  final LipSyncDriver? lipSync;
  final String replyText;

  static const double fontSize = 13.5;
  static const double lineHeight = 1.35;
  static const double maxTextScale = 1.3;
  static const int maxLines = 3;

  @override
  State<_Subtitle> createState() => _SubtitleState();
}

class _SubtitleState extends State<_Subtitle> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Subtitle old) {
    super.didUpdateWidget(old);
    _sync();
  }

  /// Polls the speech position, only while something is being spoken.
  void _sync() {
    if (widget.speaking && _poll == null) {
      _poll = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (mounted) setState(() {});
      });
    } else if (!widget.speaking) {
      _poll?.cancel();
      _poll = null;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  String _text(int maxChars) {
    if (widget.responding) return '';
    final d = widget.lipSync;
    final tl = d?.timeline;
    if (widget.speaking && d != null && tl != null && d.active) {
      final t = d.planTime();
      if (t != null && tl.words.isNotEmpty) {
        var k = 0;
        for (var i = 0; i < tl.words.length; i++) {
          if (tl.words[i].start <= t) k = i;
        }
        return subtitleAt(tl.text, tl.words[k].charStart, maxChars: maxChars);
      }
    }
    return firstSubtitle(widget.replyText, maxChars: maxChars);
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _Subtitle.maxTextScale);
    final size = scaler.scale(_Subtitle.fontSize);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _Subtitle.maxTextScale,
      child: LayoutBuilder(builder: (context, box) {
        // About how many characters three lines hold here, so a chunk fits.
        final perLine = box.maxWidth / (size * 0.5);
        final maxChars = (perLine * _Subtitle.maxLines * 0.85).floor().clamp(24, 120);
        return ConstrainedBox(
          // Reserves two lines, so the stage does not jump between sentences.
          constraints: BoxConstraints(minHeight: size * _Subtitle.lineHeight * 2),
          child: Text(_text(maxChars),
              key: const ValueKey('voice-caption'),
              textAlign: TextAlign.start,
              maxLines: _Subtitle.maxLines,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: _Subtitle.fontSize, height: _Subtitle.lineHeight, color: AppColors.text)),
        );
      }),
    );
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.controller,
    required this.coach,
    required this.onStarter,
    required this.onRetry,
    required this.showIntro,
    this.readOnly = false,
  });

  final ScrollController controller;
  final Coach coach;
  final ValueChanged<String> onStarter;

  /// "Try again" under a failed, stopped or interrupted reply.
  final VoidCallback onRetry;
  final bool showIntro;

  /// Saved conversations shown without a subscription: no starters and no
  /// "Try again" (nothing can be sent).
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final thread = state.activeThread;
    final messages = thread?.messages ??
        [ChatMessage(id: 'greeting', role: MessageRole.coach, text: coach.greeting, createdAt: DateTime(2026))];
    final hasUser = messages.any((m) => m.isUser);
    // Date plans and restaurant questions: "Find a table" under the coach's
    // latest reply (text chat and voice, every platform).
    final datePlan = FindTableLink.wantsTable(messages);

    final items = <Widget>[
      if (showIntro) _IntroCard(coach: coach),
      for (var i = 0; i < messages.length; i++)
        _Bubble(
          key: ValueKey('msg-${messages[i].id}'),
          message: messages[i],
          coach: coach,
          showOptions: true,
          showPortrait: showIntro,
          showPaywallAction: i == messages.length - 1,
          showFindTable: datePlan && i == messages.length - 1,
          onRetry: !readOnly && i == messages.length - 1 && state.canRetry ? onRetry : null,
          onContinue: !readOnly && i == messages.length - 1 && !state.isResponding
              ? () => onStarter(coach.language == CoachLanguage.es ? 'Continúa' : 'Please continue')
              : null,
        ),
      if (showIntro && !hasUser && !readOnly) _Starters(coach: coach, onTap: onStarter),
    ];

    // Newest at the bottom (reversed list), but a short conversation starts
    // right under the header instead of leaving a gap above it.
    return ContentWidth(
      child: Align(
        alignment: Alignment.topCenter,
        // Long-press selects and copies any part of a reply (SelectionArea),
        // and the list scrolls, so a long reply is never cut off.
        child: SelectionArea(
          child: ListView.builder(
            key: ValueKey('messages-${coach.id}'),
            controller: controller,
            reverse: true,
            shrinkWrap: true,
            // Dragging the conversation lowers the keyboard, so a reply is never stuck behind it.
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            itemCount: items.length,
            itemBuilder: (_, i) => items[items.length - 1 - i],
          ),
        ),
      ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.coach});
  final Coach coach;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return Container(
      margin: const EdgeInsets.only(bottom: 16, top: 4),
      constraints: BoxConstraints(minHeight: large ? 240 : 190),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(child: CoachImage(coach: coach, semanticLabel: l.coachPortrait(coach.name))),
          const Positioned.fill(child: FadeToBackground(stops: [0.35, 1], color: Color(0xF2150C10))),
          Padding(
            padding: EdgeInsets.fromLTRB(16, large ? 90 : 110, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassChip(label: l.chip(coach)),
                const SizedBox(height: 8),
                Text(l.coachDescription(coach),
                    style: const TextStyle(fontSize: 14, height: 1.35, color: AppColors.text)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.message,
    required this.coach,
    required this.showOptions,
    this.showPortrait = true,
    this.showFindTable = false,
    this.showPaywallAction = false,
    this.onRetry,
    this.onContinue,
  });
  final ChatMessage message;
  final Coach coach;
  final bool showOptions;
  final bool showPortrait;
  final bool showPaywallAction;
  final bool showFindTable;
  final VoidCallback? onRetry;

  /// "Continue" under a reply that ran into the output cap (see [ChatMessage.truncated]).
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final maxW = MediaQuery.sizeOf(context).width.clamp(0, kContentMaxWidth) * 0.8;
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(maxWidth: maxW.toDouble()),
          margin: const EdgeInsets.only(bottom: 10, left: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: AppColors.userBubble,
            border: Border.all(color: const Color(0x59DDB67F)),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: message.isPhotoOnly
              ? Text(context.l10n.photoNoLongerAvailable,
                  key: const ValueKey('photo-placeholder'),
                  style: const TextStyle(fontSize: 14, height: 1.45, fontStyle: FontStyle.italic, color: Color(0xCCF6E6D2)))
              : Text(message.text, style: const TextStyle(fontSize: 15, height: 1.45, color: Color(0xFFF6E6D2))),
        ),
      );
    }
    final l = context.l10n;
    final parsed = parseReply(message.text);
    final waiting = message.isStreaming && parsed.body.isEmpty;
    final failed = message.status != MessageStatus.ok;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (showPortrait) ...[
                CoachAvatar(coach: coach, size: 30),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Container(
                  constraints: BoxConstraints(maxWidth: maxW.toDouble()),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surface2,
                    border: Border.all(color: AppColors.line),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(18),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(6),
                      bottomRight: Radius.circular(18),
                    ),
                  ),
                  child: waiting
                      ? Semantics(
                          label: l.coachTyping(coach.name),
                          child: const Text('•••', style: TextStyle(color: AppColors.faint, letterSpacing: 2)),
                        )
                      : failed
                          ? _FailedReply(
                              partial: parsed.body,
                              status: message.status,
                              failure: message.failure,
                              code: message.failedCode,
                              retryAt: message.failedRetryAt,
                              onRetry: onRetry,
                              showPaywallAction: showPaywallAction,
                            )
                          : message.isPhotoOnly
                              ? Text(l.photoNoLongerAvailable,
                                  key: const ValueKey('photo-placeholder'),
                                  style: const TextStyle(fontSize: 14, height: 1.45, fontStyle: FontStyle.italic, color: AppColors.textMuted))
                              : CoachText(
                                  parsed.body,
                                  onCopy: message.isStreaming ? null : (t) => _ReplyOptions._copy(context, t),
                                ),
                ),
              ),
            ],
          ),
          if (onContinue != null && message.truncated && !message.isStreaming && !failed)
            Padding(
              padding: const EdgeInsets.only(left: 38, top: 4),
              child: TextButton.icon(
                key: const ValueKey('continue-reply'),
                onPressed: onContinue,
                icon: const Icon(Icons.more_horiz_rounded, size: 18),
                label: Text(l.continueAction),
                style: TextButton.styleFrom(foregroundColor: AppColors.accent, minimumSize: const Size(48, 44)),
              ),
            ),
          if (showOptions && !message.isStreaming && !failed && parsed.options.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 38, top: 8),
              child: _ReplyOptions(options: parsed.options),
            ),
          if (showFindTable && !message.isStreaming && !failed && !message.isPhotoOnly && parsed.body.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(left: 38, top: 8),
              child: FindTableLink(),
            ),
        ],
      ),
    );
  }
}

/// Reply suggestions, shown only when the coach's reply provided them.
/// Tapping one copies it, ready to paste into the dating app.
class _ReplyOptions extends StatelessWidget {
  const _ReplyOptions({required this.options});
  final List<ReplyOption> options;

  /// Copies [text] and says "Copied" only when the copy worked (QA m-1); a
  /// failure says so instead. The snackbar floats above the composer, like
  /// the other chat snackbars.
  static Future<void> _copy(BuildContext context, String text) async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final margin = context.findAncestorStateOfType<_ChatScreenState>()?._aboveDock() ??
        const EdgeInsets.fromLTRB(15, 5, 15, 10);
    var ok = true;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      ok = false;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: ValueKey(ok ? 'copy-ok' : 'copy-failed'),
        behavior: SnackBarBehavior.floating,
        margin: margin,
        content: WholeWordsText(ok ? l.copiedReply : l.copyFailed),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          Semantics(
            button: true,
            label: context.l10n.copyReply(o.label, o.text),
            excludeSemantics: true,
            child: InkWell(
              key: ValueKey('option-${o.label}'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => _copy(context, o.text),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44, maxWidth: 240),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xB3DDB67F)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (o.label.isNotEmpty)
                          Flexible(child: Text(o.label.toUpperCase(), style: AppText.eyebrow.copyWith(fontSize: 10.5, letterSpacing: 1.2))),
                        if (o.label.isNotEmpty) const SizedBox(width: 6),
                        const Icon(Icons.copy_rounded, size: 12, color: AppColors.accent),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('“${o.text}”', style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.textMuted)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Starters extends StatelessWidget {
  const _Starters({required this.coach, required this.onTap});
  final Coach coach;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 38, top: 2),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          // Stadium buttons whose label wraps (an ActionChip label is one
          // line and cuts words off at large text). Wrap gives each one the
          // full row width at most, so a long starter fills it and wraps.
          for (final s in coach.starters)
            OutlinedButton(
              key: ValueKey('starter-$s'),
              onPressed: () => onTap(s),
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0x0DFFFFFF),
                foregroundColor: AppColors.text,
                side: const BorderSide(color: AppColors.line2),
                shape: const StadiumBorder(),
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                tapTargetSize: MaterialTapTargetSize.padded,
                alignment: AlignmentDirectional.centerStart,
              ),
              child: Text(
                s,
                softWrap: true,
                style: const TextStyle(fontSize: 13.5, height: 1.3, color: AppColors.text, fontWeight: FontWeight.w400),
              ),
            ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.hint,
    required this.busy,
    required this.onSend,
    required this.onStop,
    required this.onVoice,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String hint;
  final bool busy;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback? onVoice;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.line2),
              ),
              child: TextField(
                key: const ValueKey('composer'),
                controller: controller,
                focusNode: focus,
                minLines: 1,
                // Three lines at large text, so the conversation keeps room above the keyboard.
                maxLines: MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 3 : 5,
                // The Worker reads at most this much per message (code review m3); the
                // counter appears only near the limit.
                maxLength: BackendAIService.maxMessageChars,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                    maxLength != null && currentLength > maxLength - 500
                        ? Text('$currentLength/$maxLength',
                            key: const ValueKey('composer-counter'), style: AppText.small)
                        : null,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                // While a reply streams, Enter does nothing: the text and the
                // keyboard stay, ready to send once the reply is done.
                onSubmitted: (_) {
                  if (!busy) onSend();
                },
                onEditingComplete: busy ? () {} : null,
                style: const TextStyle(fontSize: 15.5, color: AppColors.text, height: 1.35),
                decoration: InputDecoration(
                  hintText: hint,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
          ),
          if (onVoice != null) ...[
            const SizedBox(width: 8),
            CircleIconButton(
              key: const ValueKey('voice-mode'),
              icon: Icons.mic_none_rounded,
              tooltip: l.tapToTalk,
              size: 48,
              onPressed: onVoice,
            ),
          ],
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: busy ? l.stopReply : l.send,
            excludeSemantics: true,
            child: Material(
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: Ink(
                decoration: const BoxDecoration(gradient: AppColors.goldGradient, shape: BoxShape.circle),
                child: InkWell(
                  key: ValueKey(busy ? 'stop' : 'send'),
                  onTap: busy ? onStop : onSend,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: busy
                        ? const Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.goldInk),
                              ),
                              Icon(Icons.stop_rounded, size: 14, color: AppColors.goldInk),
                            ],
                          )
                        : const Icon(Icons.arrow_upward_rounded, color: AppColors.goldInk),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VoiceDock extends StatelessWidget {
  const _VoiceDock({
    required this.listening,
    this.speaking = false,
    this.endsConversation = false,
    required this.partial,
    required this.busy,
    required this.canStop,
    required this.onToggle,
    required this.onKeyboard,
    required this.onStop,
  });

  final bool listening;

  /// The coach is speaking (tapping the microphone interrupts her and listens).
  final bool speaking;

  /// Hands-free: Stop ends the conversation (it does not listen again by itself).
  final bool endsConversation;
  final String partial;
  final bool busy;
  final bool canStop;
  final VoidCallback onToggle;
  final VoidCallback onKeyboard;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (listening)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                children: [
                  Text(l.listening, style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (partial.isNotEmpty)
                    Text(partial, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis),
                ],
              ),
            )
          else if (speaking || busy)
            // Thinking, then speaking: one short line, so the user knows whose turn it is.
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                speaking ? l.voiceSpeakingHint : l.voiceThinking,
                key: const ValueKey('voice-turn-cue'),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textMuted),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleIconButton(icon: Icons.keyboard_alt_outlined, tooltip: l.typeInstead, onPressed: onKeyboard),
              const SizedBox(width: 20),
              CircleIconButton(
                key: const ValueKey('voice-mic'),
                icon: listening ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                tooltip: listening ? l.tapToSend : l.tapToTalk,
                onPressed: busy && !listening && !speaking ? null : onToggle,
                size: 64,
                iconSize: 30,
                filled: true,
              ),
              const SizedBox(width: 20),
              CircleIconButton(
                key: const ValueKey('voice-stop'),
                icon: Icons.stop_rounded,
                tooltip: endsConversation ? l.voiceEndConversation : l.voiceStop,
                onPressed: canStop ? onStop : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Locked extends StatelessWidget {
  const _Locked({required this.coach});
  final Coach coach;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: ContentWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _IntroCard(coach: coach),
            DwCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.premiumEyebrow.toUpperCase(), style: AppText.eyebrow),
                  const SizedBox(height: 8),
                  Text(l.lockedTitle(coach.name), style: AppText.name.copyWith(fontSize: 24)),
                  const SizedBox(height: 8),
                  Text(l.lockedBody, style: AppText.body),
                  const SizedBox(height: 16),
                  DwButton(
                    key: const ValueKey('locked-subscribe'),
                    label: l.seePremium,
                    expand: true,
                    onPressed: () => showPaywall(context),
                  ),
                ],
              ),
            ),
            // A read-only preview of how the coach talks, below the premium
            // card so See Premium stays where it was: the built-in greeting,
            // rendered locally. No composer, no send, no AI call.
            const SizedBox(height: 20),
            Text(l.lockedPreviewLabel(coach.name).toUpperCase(),
                key: const ValueKey('locked-preview-label'), style: AppText.eyebrow),
            const SizedBox(height: 10),
            KeyedSubtree(
              key: const ValueKey('locked-preview-greeting'),
              child: _Bubble(
                message: ChatMessage(
                    id: 'preview-greeting', role: MessageRole.coach, text: coach.greeting, createdAt: DateTime(2026)),
                coach: coach,
                showOptions: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The premium card above the locked composer while saved conversations are
/// shown read-only (QA M-1).
class _LockedBar extends StatelessWidget {
  const _LockedBar({required this.coach});
  final Coach coach;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      key: const ValueKey('locked-bar'),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: DwCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.premiumEyebrow.toUpperCase(), style: AppText.eyebrow),
            const SizedBox(height: 6),
            WholeWordsText(l.lockedHistoryNote(coach.name), key: const ValueKey('locked-history-note'), style: AppText.body),
            const SizedBox(height: 10),
            DwButton(
              key: const ValueKey('locked-subscribe'),
              label: l.seePremium,
              expand: true,
              onPressed: () => showPaywall(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// A reply that could not be delivered: the friendly notice (localized), any
/// text that arrived before the failure, "Try again", and for a subscription
/// refusal (see [CoachLimitCode.paywallAction]) a button that opens the
/// paywall with Subscribe and Restore purchases.
class _FailedReply extends StatelessWidget {
  const _FailedReply(
      {required this.partial,
      required this.status,
      required this.onRetry,
      this.failure,
      this.code,
      this.retryAt,
      this.showPaywallAction = false});
  final String partial;

  /// Failed, stopped (by the user) or interrupted (the app restarted).
  final MessageStatus status;
  final ReplyFailure? failure;

  /// The backend's refusal code (chat-v7); a known one shows its limit notice.
  final String? code;

  /// When the refusal ends, if the backend said (see [coachLimitMessage]).
  final DateTime? retryAt;
  final VoidCallback? onRetry;

  /// Only on the newest reply, like "Try again".
  final bool showPaywallAction;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final paywall = showPaywallAction && status == MessageStatus.failed && CoachLimitCode.paywallAction.contains(code);
    return Column(
      key: const ValueKey('reply-failed'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (partial.trim().isNotEmpty) ...[
          CoachText(partial),
          const SizedBox(height: 8),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.error_outline_rounded, size: 18, color: AppColors.rose),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                replyFailureNotice(l, status: status, failure: failure, code: code, retryAt: retryAt),
                key: const ValueKey('reply-failed-notice'),
                style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.text),
              ),
            ),
          ],
        ),
        if (onRetry != null || paywall) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (paywall)
                DwButton(
                  key: const ValueKey('reply-paywall'),
                  // "Restore purchases" where the notice says to tap it;
                  // otherwise the paywall (Subscribe, Restore purchases).
                  label: code == CoachLimitCode.subscriptionInvalid ? l.restorePurchases : l.seePremium,
                  leading: Icons.workspace_premium_outlined,
                  onPressed: () => showPaywall(context),
                  style: DwButtonStyle.ghost,
                  height: 44,
                  fontSize: 14,
                  padding: 16,
                ),
              if (onRetry != null)
                DwButton(
                  key: const ValueKey('retry'),
                  label: l.retry,
                  leading: Icons.refresh_rounded,
                  onPressed: onRetry,
                  style: DwButtonStyle.ghost,
                  height: 44,
                  fontSize: 14,
                  padding: 16,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The soft fair-use notice ("You're close to today's fair-use limit") the
/// backend sends with a reply: a small line above the composer. Nothing is
/// shown when there is no notice.
class _UsageNotice extends StatelessWidget {
  const _UsageNotice();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CoachUsageState?>(
      valueListenable: CoachUsage.state,
      builder: (context, usage, _) {
        final text = coachUsageNotice(context.l10n, usage?.notice);
        if (text == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: Row(
              key: const ValueKey('usage-notice'),
              children: [
                const ExcludeSemantics(child: Icon(Icons.info_outline_rounded, size: 15, color: AppColors.faint)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.textMuted)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
