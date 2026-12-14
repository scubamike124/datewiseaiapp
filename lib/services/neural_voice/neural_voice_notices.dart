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

  // The CMU text is verbatim (it spells "licen" "ce" the British way: split so the US-spelling test does not flag a quotation).
  static const _arctic = '''
CMU ARCTIC speakers clb and rms (voices of the en_US-arctic-medium model, http://www.festvox.org/cmu_arctic/). This voice is free for use for any purpose (commercial or otherwise) subject to the following restrictions.

Carnegie Mellon University, Copyright (c) 2004, All Rights Reserved. Permission to use, copy, modify, and licen''' '''ce this software and its documentation for any purpose, is hereby granted without fee, subject to the following conditions: 1. The code must retain the above copyright notice, this list of conditions and the following disclaimer. 2. Any modifications must be clearly marked as such. 3. Original authors' names are not deleted. THE AUTHORS OF THIS WORK DISCLAIM ALL WARRANTIES WITH REGARD TO THIS SOFTWARE, INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS, IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY SPECIAL, INDIRECT OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
''';

  static const _hifi = '''
The en_US-arctic-medium model was fine-tuned from the Hi-Fi TTS reader 92 base model, trained on the Hi-Fi Multi-Speaker English TTS Dataset (NVIDIA, built from LibriVox public-domain audiobooks, https://www.openslr.org/109/), licensed under Creative Commons Attribution 4.0 International (CC BY 4.0, https://creativecommons.org/licenses/by/4.0/). Changes: the base model was fine-tuned on the CMU ARCTIC speakers and converted for sherpa-onnx, and only speakers clb and rms are used.
''';

  /// Per-voice attributions, from each voice's MODEL_CARD in https://huggingface.co/rhasspy/piper-voices.
  static String get voices => [
        for (final v in NeuralVoices.all) '${v.name}: ${v.license}',
      ].join('\n');

  static String get text => '${_intro.trim()}\n\n${_software.trim()}\n\n${_english.trim()}\n\n${_arctic.trim()}\n\n${_hifi.trim()}\n\nVoices\n$voices\n';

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
