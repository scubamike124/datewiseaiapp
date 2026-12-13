import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../services/coach_kokoro_voices.dart';
import '../services/coach_usage.dart';
import '../services/voice_timing.dart';
import 'bundled_voice_clips.dart';
import 'kokoro_speech.dart';
import 'speech_audio.dart';

typedef _SpeechRequest = ({String text, String? voice, String lang, double speed, String? token});

/// Plays one rendered clip. The app uses a video_player implementation; tests use a fake, so the event order is checked
/// without a device.
abstract class KokoroClipPlayer {
  /// Loads the clip at [audioUrl]. Throws if it cannot be loaded.
  Future<void> load(Uri audioUrl);

  /// Starts playback of the loaded clip.
  Future<void> play();

  /// Stops playback and releases the clip.
  Future<void> stop();

  /// Emits true when playback starts and false when it ends (finished or stopped).
  Stream<bool> get playing;
}

/// The speech-audio path for server-rendered Kokoro speech (tool/tts/kokoro_sentences.py).
///
/// It satisfies the same [SpeechAudioBackend] contract as the native path, so [DeviceVoiceService] and [LipSyncDriver] are
/// unchanged. Order of events for one reply: the measured loudness of every sentence (it arrives before playback), the
/// synthesized marker, then [SpeechAudioStarted] when the clip starts playing and [SpeechAudioDone] when it ends. Only
/// measured loudness is sent: word timings are estimates and are not sent (see kokoro_speech.dart).
///
/// Server contract (to be served by the rendering service; not built yet): POST `{baseUrl}/v1/speech` with JSON
/// `{"text": ..., "voice": ..., "lang": ..., "speed": ...}` returns JSON `{"timeline": <timeline.json>, "audio_url": <url>}`.
class KokoroSpeechAudioBackend implements SpeechAudioBackend {
  KokoroSpeechAudioBackend({required this.baseUrl, required KokoroClipPlayer player, http.Client? client})
      : _player = player,
        _client = client ?? http.Client();

  final Uri baseUrl;
  final KokoroClipPlayer _player;
  final http.Client _client;
  final _events = StreamController<SpeechAudioEvent>.broadcast();
  StreamSubscription<bool>? _playingSub;
  int _generation = 0;
  /// True from speak() until its reply ends, fails or is stopped; a stop before playback still reports interrupted.
  bool _busy = false;

  @override
  Stream<SpeechAudioEvent> get events => _events.stream;

  /// Renders asked for ahead of playback (the next sentence while one plays), by request. At most [maxPrefetched]
  /// are kept: the renderer queues only a few requests.
  final _prefetched = <_SpeechRequest, Future<http.Response?>>{};
  static const maxPrefetched = 2;

  void clearPrefetch() => _prefetched.clear();

  static String _langOf(String language) => language.toLowerCase().startsWith('es') ? 'es' : 'en-us';

  /// Starts rendering [text] now, so a later [speak] of the same text, voice, language and rate plays it without
  /// waiting for the render.
  void prefetch(String text, String voice, String language, double rate) {
    final token = EntitlementToken.current;
    if (token == null || _prefetched.length >= maxPrefetched) return;
    // A sentence with a bundled clip plays from the app itself: nothing to render.
    if (BundledVoiceClips.lookup(voice, text) != null) return;
    final request = (text: text, voice: voice, lang: _langOf(language), speed: speedOf(voice, rate), token: token);
    // This future can finish before playback attaches. Keep failed requests
    // handled and let normal playback report the error.
    _prefetched.putIfAbsent(
        request,
        () => _render(text, voice, request.lang, request.speed, token).then<http.Response?>(
              (response) => response,
              onError: (Object _) => null,
            ));
  }

  /// Asks the renderer to load its model ahead of the first sentence (`POST /v1/warm`; nothing is rendered or
  /// charged). Errors are ignored: the first sentence then simply pays the cold start.
  Future<void> warmUp() async {
    final token = EntitlementToken.current;
    if (token == null) return;
    try {
      await _client
          .post(baseUrl.resolve('/v1/warm'), headers: {'X-DateWise-Entitlement': token})
          .timeout(const Duration(seconds: 10));
      VoiceTiming.mark('kokoro_warm_requested');
    } catch (_) {}
  }

  Future<http.Response> _render(String text, String? voice, String lang, double speed, String? token) async {
    VoiceTiming.mark('kokoro_requested');
    final response = await _client.post(
      baseUrl.resolve('/v1/speech'),
      headers: {
        'content-type': 'application/json',
        if (token != null) 'X-DateWise-Entitlement': token,
      },
      body: jsonEncode({'text': text, 'voice': voice, 'lang': lang, 'speed': speed}),
    );
    VoiceTiming.mark(response.statusCode == 200 ? 'kokoro_rendered' : 'kokoro_http_${response.statusCode}');
    return response;
  }

  /// The server's allowance answer (HTTP 429 with `{"error":"speech_limit"}`, backend/kokoro/server.mjs): the trial's
  /// overall character cap or its daily budget is used up. Other 429s (`warm_limit`) are plain busy answers.
  static bool _isSpeechLimit(http.Response response) {
    if (response.statusCode != 429) return false;
    try {
      final body = jsonDecode(response.body);
      return body is Map && body['error'] == 'speech_limit';
    } catch (_) {
      return false;
    }
  }

  /// Renders [text] and plays it. A later [speak] or [stop] ends this one (its events are not sent).
  @override
  Future<void> speak({required String text, String? voice, required String language, required double rate, required double pitch}) async {
    _superseded();
    final gen = ++_generation;
    final superseded = _supersede = Completer<void>();
    _busy = true;
    final String lang = _langOf(language);
    final token = EntitlementToken.current;
    final speed = speedOf(voice, rate);
    final bundled = BundledVoiceClips.lookup(voice, text);
    if (bundled != null) {
      // Pre-rendered with the identical engine and voice (assets/voice_clips): no request, no cost, works offline.
      await _playingSub?.cancel();
      _playingSub = null;
      await _playLoaded(gen, Uri(scheme: 'asset', path: bundled.asset),
          [KokoroSentence(text: text, start: 0, duration: bundled.duration, mouth: bundled.mouth)],
          fps: BundledVoiceClips.fps, source: 'bundled');
      return;
    }
    // The request goes out before anything is awaited, so a sentence asked for ahead of time right after this call is
    // rendered after this one (the renderer works in arrival order).
    final key = (text: text, voice: voice, lang: lang, speed: speed, token: token);
    Future<http.Response?> renderNow() =>
        _render(text, voice, lang, speed, token).then<http.Response?>((r) => r, onError: (Object _) => null);
    final prefetched = _prefetched.remove(key);
    // A prefetch that failed (no answer, or not 200: busy, budget, timeout) is asked for again, not played as is.
    final pending = prefetched == null
        ? renderNow()
        : prefetched.then((r) => r != null && r.statusCode == 200 ? Future.value(r) : renderNow());
    await _playingSub?.cancel();
    _playingSub = null;
    try {
      // A stop or a newer speak ends this one at once, even while its render is still pending (a dead host can take a
      // minute to time out), so the caller is never left waiting on it.
      final response = await Future.any([pending, superseded.future.then<http.Response?>((_) => null)]);
      if (gen != _generation) return;
      if (response == null) throw StateError('Kokoro request failed');
      if (response.statusCode != 200) {
        _busy = false;
        _events.add(SpeechAudioError('speech service answered ${response.statusCode}', trialLimit: _isSpeechLimit(response)));
        return;
      }
      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic> || body['timeline'] is! Map<String, dynamic> || body['audio_url'] is! String) {
        _busy = false;
        _events.add(const SpeechAudioError('speech service reply is not a timeline and audio url'));
        return;
      }
      final timeline = KokoroTimeline.fromJson(body['timeline'] as Map<String, dynamic>);
      // The audio must come from the same origin as the speech service, over the same scheme. A reply that points
      // elsewhere is refused, so the app never loads media from a host the server did not name.
      final audio = baseUrl.resolve(body['audio_url'] as String);
      if (audio.scheme != baseUrl.scheme || audio.host != baseUrl.host || audio.port != baseUrl.port) {
        _busy = false;
        _events.add(const SpeechAudioError('speech service audio must come from the speech service itself'));
        return;
      }
      await _playLoaded(gen, audio, timeline.sentences, fps: timeline.fps, source: 'rendered');
    } on FormatException catch (e) {
      if (gen == _generation) {
        _busy = false;
        _events.add(SpeechAudioError('speech service reply was not valid: ${e.message}'));
      }
    } catch (e) {
      if (gen == _generation) {
        _busy = false;
        _events.add(SpeechAudioError('speech could not be played (${e.runtimeType})'));
      }
    }
  }

  Completer<void>? _supersede;
  void _superseded() {
    final c = _supersede;
    _supersede = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  /// Where the clips this backend played came from, in order ('rendered' by the speech service, or 'bundled' with the
  /// app). Read by tests and the simulator E2E; never contains text.
  final List<String> playedSources = [];

  /// Sends the measured loudness, then loads and plays [audio], reporting started and done at the audio's own times.
  Future<void> _playLoaded(int gen, Uri audio, List<KokoroSentence> sentences, {required num fps, required String source}) async {
    if (gen != _generation) return;
    try {
      final hop = 1 / fps;
      for (final s in sentences) {
        if (s.mouth.isNotEmpty) _events.add(SpeechAudioLevels(s.start, hop, s.mouth));
      }
      _events.add(const SpeechAudioSynthesized());
      await _player.load(audio);
      if (gen != _generation) return;
      VoiceTiming.mark('kokoro_clip_loaded');
      var started = false;
      _playingSub = _player.playing.listen((isPlaying) {
        if (gen != _generation) return;
        if (isPlaying && !started) {
          started = true;
          playedSources.add(source);
          VoiceTiming.mark('kokoro_playback_started');
          _events.add(const SpeechAudioStarted());
        } else if (!isPlaying && started) {
          _busy = false;
          _events.add(const SpeechAudioDone());
          _playingSub?.cancel();
          _playingSub = null;
        }
      }, onError: (Object _) {
        if (gen != _generation || !_busy) return;
        _busy = false;
        _events.add(SpeechAudioError('Kokoro clip playback failed', started: started));
      });
      await _player.play();
    } catch (e) {
      if (gen == _generation) {
        _busy = false;
        _events.add(SpeechAudioError('speech could not be played (${e.runtimeType})'));
      }
    }
  }

  /// Stops the current reply. Listeners get a [SpeechAudioDone] marked interrupted.
  @override
  Future<void> stop() async {
    _superseded();
    final wasSpeaking = _busy;
    _busy = false;
    _generation++;
    await _playingSub?.cancel();
    _playingSub = null;
    await _player.stop();
    if (wasSpeaking) _events.add(const SpeechAudioDone(interrupted: true));
  }

  /// Kokoro speed for a coach's flutter_tts rate. The map is linear, like the device voice's rate (SpeechPace treats
  /// 0.5 as about 170 wpm, 3 wpm per 0.01), so each coach keeps the same pace ratio on both paths. The constant 0.95 is
  /// the assumed Kokoro speed for rate 0.5; it is not measured yet, so it is a tuning point. The coach rates 0.44-0.455
  /// (CoachVoiceProfile) therefore give speeds of about 0.84-0.87. The clamp is a safety bound for a bad rate only.
  @visibleForTesting
  static double speedFor(double rate) => (0.95 * (rate / 0.5)).clamp(0.6, 1.3).toDouble();

  /// The Kokoro speed sent for [voice]: the coach's fixed speed from the voice map (Ava 1.0, Ethan 1.0, Sofía 0.9,
  /// Diego 0.9), else the rate-derived [speedFor] (a voice outside the map).
  static double speedOf(String? voice, double rate) => CoachKokoroVoices.speedOfVoice(voice) ?? speedFor(rate);

  Future<void> dispose() async {
    _generation++;
    _busy = false;
    await _playingSub?.cancel();
    await _player.stop();
    await _events.close();
    _client.close();
  }
}
