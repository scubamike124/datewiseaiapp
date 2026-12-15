import 'package:flutter/foundation.dart';

import 'neural_voices.dart';
import 'supertonic_model_license.dart';

/// Third-party notices for the natural voice: shown in the app's licenses page (You › Natural coach voice › or the
/// system "Licenses" page) and mirrored in the repository's NOTICE file (a test keeps them identical).
class NeuralVoiceNotices {
  NeuralVoiceNotices._();

  static const _intro = '''
DateWise's natural coach voice runs on your device with the software and the voice model below. Nothing is sent to a speech service.
''';

  static const _software = '''
sherpa-onnx (Next-gen Kaldi), Apache License 2.0, https://github.com/k2-fsa/sherpa-onnx. Used through the sherpa_onnx Flutter packages; their full license text is in the app's licenses page.

ONNX Runtime, MIT License. Copyright (c) Microsoft Corporation. Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions: The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

Supertonic (the program the voice model was published with), https://github.com/supertone-inc/supertonic.

MIT License

Copyright (c) 2025 Supertone Inc.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
''';

  static const _model = '''
Supertonic 3 voice model and its built-in voices, Supertone Inc., https://huggingface.co/Supertone/supertonic-3, used unchanged in the form packaged by the sherpa-onnx project (the two largest parts are stored as 8-bit numbers). The model is licensed under the BigScience Open RAIL-M License below; its use restrictions (Attachment A) apply to everyone who uses the model or what it produces.
''';

  /// The coach voices, by the publisher's name of each built-in voice.
  static String get voices => [
        for (final v in NeuralVoices.all) '${v.id}: ${v.name}',
      ].join('\n');

  static String get text =>
      '${_intro.trim()}\n\n${_software.trim()}\n\n${_model.trim()}\n\nVoices\n$voices\n\n${supertonicModelLicense.trim()}\n';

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
