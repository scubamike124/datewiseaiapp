import 'dart:io';

import 'package:path/path.dart' as p;

import 'neural_voice_library.dart';
import 'neural_voices.dart';

/// The natural voices that ship inside the app (assets/voices, put there at build time by tool/voices/fetch_voices.py, which
/// checks the pack against the SHA-256 pinned in [NeuralPack]). Nothing is downloaded: the voices are ready from the first
/// launch. Layout under [root]: `supertonic-3/<file>` for each file in [NeuralPack.files]; the four coaches share it.
class BundledVoices implements NeuralVoiceLibrary {
  const BundledVoices(this.root);

  /// The folder that holds the voice folder (`.../flutter_assets/assets/voices` inside the app).
  final String root;

  /// Where Flutter puts the assets inside the installed iOS app: next to the executable
  /// (`Runner.app/Frameworks/App.framework/flutter_assets`), as real files that sherpa-onnx can open.
  static String appAssetsRoot() => p.join(
      File(Platform.resolvedExecutable).parent.path, 'Frameworks', 'App.framework', 'flutter_assets', 'assets', 'voices');

  @override
  bool isInstalled(NeuralVoice voice) => pathsOf(voice) != null;

  @override
  NeuralVoicePaths? pathsOf(NeuralVoice voice) {
    final paths = NeuralVoicePaths.inFolder(p.join(root, NeuralPack.folder));
    for (final f in paths.all) {
      final file = File(f);
      if (!file.existsSync() || file.lengthSync() == 0) return null;
    }
    return paths;
  }
}
