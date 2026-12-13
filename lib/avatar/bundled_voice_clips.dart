import 'package:flutter/foundation.dart';

import 'bundled_voice_clips_data.dart';

/// One pre-rendered sentence bundled with the app.
@immutable
class BundledVoiceClip {
  const BundledVoiceClip(this.asset, this.duration, this.mouth);

  /// Asset path (`assets/voice_clips/<coach>/<n>.m4a`).
  final String asset;

  /// Seconds of audio.
  final double duration;

  /// Mouth opening per frame at [BundledVoiceClips.fps], from the clip's own loudness (as the speech service sends).
  final List<double> mouth;
}

/// Sentences of the fixed notices (allowance, limits, errors, "voice unavailable"), pre-rendered per coach with the
/// identical Kokoro engine, model, voice and settings as live speech (tool/tts/render_bundled_clips.py). Playing one
/// needs no request and costs nothing, and works when the speech service cannot be reached.
class BundledVoiceClips {
  BundledVoiceClips._();

  static const double fps = 25;

  /// The clip of exactly [text] (one spoken sentence, as the app cuts it) in [voice], or null.
  static BundledVoiceClip? lookup(String? voice, String text) => voice == null ? null : bundledClipData['$voice|$text'];

  /// The sentences of the "voice unavailable" notice in [voice], in order (empty when none is bundled).
  static List<String> unavailableNotice(String voice) => bundledUnavailableNotice[voice] ?? const [];
}
