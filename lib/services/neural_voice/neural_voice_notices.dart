import 'package:flutter/foundation.dart';

import 'neural_voices.dart';

/// Third-party notices for the natural voice: shown in the app's licenses page (You › Natural coach voice › or the
/// system "Licenses" page) and mirrored in the repository's NOTICE file (a test keeps them identical).
class NeuralVoiceNotices {
  NeuralVoiceNotices._();

  static const _intro = '''
DateWise's natural coach voice runs on your device with the software and voice data below. No Kokoro model, voice, weights or code is used: the English word list is built from the Misaki word lists (a dictionary project made for Kokoro's text front end), which are data, not a speech model.
''';

  static const _software = '''
sherpa-onnx (Next-gen Kaldi), Apache License 2.0, https://github.com/k2-fsa/sherpa-onnx. Used through the sherpa_onnx Flutter packages; their full license text is in the app's licenses page.

ONNX Runtime, MIT License. Copyright (c) Microsoft Corporation. Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions: The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

Piper (Rhasspy / Open Home Foundation), MIT License, https://github.com/rhasspy/piper: the voice model format and training code the voices below were made with.
''';

  static const _english = '''
English word list (lexicon-en-us.txt, from the sherpa-onnx tts-models release): built from the Misaki English word lists (https://github.com/hexgrad/misaki, Apache License 2.0) and the CMU Pronouncing Dictionary (Copyright Carnegie Mellon University, BSD-style license, http://www.speech.cs.cmu.edu/cgi-bin/cmudict), with pronunciations generated with espeak-ng. The app contains no espeak-ng code. Words added by DateWise: "or", "her", "datewise", "ghosted", "ghosting".
''';

  /// Per-voice attributions, from each voice's MODEL_CARD in https://huggingface.co/rhasspy/piper-voices.
  static String get voices => [
        for (final v in NeuralVoices.all) '${v.name}: ${v.license}',
      ].join('\n');

  static String get text => '${_intro.trim()}\n\n${_software.trim()}\n\n${_english.trim()}\n\nVoices\n$voices\n';

  static bool _registered = false;

  /// Adds the notices to Flutter's licenses page (once).
  static void register() {
    if (_registered) return;
    _registered = true;
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(const ['DateWise natural coach voice'], text);
    });
  }
}
