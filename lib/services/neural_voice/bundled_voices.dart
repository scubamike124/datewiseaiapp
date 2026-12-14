import 'dart:io';

import 'package:path/path.dart' as p;

import 'neural_voice_library.dart';
import 'neural_voices.dart';

/// The natural voices that ship inside the app (assets/voices, put there at build time by tool/voices/fetch_voices.py, which
/// checks every file against the SHA-256 pinned in [NeuralVoices]). Nothing is downloaded: a voice is ready from the first
/// launch. Layout under [root]: `<pack name>/model.onnx`, `<pack name>/tokens.txt` and, for English, `lexicon/<file>`.
/// Ava and Ethan share one pack (`en_US-arctic-medium`, two speaker ids).
class BundledVoices implements NeuralVoiceLibrary {
  const BundledVoices(this.root);

  /// The folder that holds the voice folders (`.../flutter_assets/assets/voices` inside the app).
  final String root;

  /// Where Flutter puts the assets inside the installed iOS app: next to the executable
  /// (`Runner.app/Frameworks/App.framework/flutter_assets`), as real files that sherpa-onnx can open.
  static String appAssetsRoot() => p.join(
      File(Platform.resolvedExecutable).parent.path, 'Frameworks', 'App.framework', 'flutter_assets', 'assets', 'voices');

  @override
  bool isInstalled(NeuralVoice voice) => pathsOf(voice) != null;

  @override
  NeuralVoicePaths? pathsOf(NeuralVoice voice) {
    final model = p.join(root, voice.name, 'model.onnx');
    final tokens = p.join(root, voice.name, 'tokens.txt');
    final lexicon = voice.lexicon == null ? null : p.join(root, 'lexicon', voice.lexicon!.fileName);
    for (final f in [model, tokens, if (lexicon != null) lexicon]) {
      final file = File(f);
      if (!file.existsSync() || file.lengthSync() == 0) return null;
    }
    return NeuralVoicePaths(model: model, tokens: tokens, lexicon: lexicon);
  }
}
