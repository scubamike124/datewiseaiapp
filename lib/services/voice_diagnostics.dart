import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// TEMPORARY on-device log of the hands-free voice conversation, for finding why it stops on a real iPhone. It is
/// shown by a long press on the microphone button (and after a failed start), and can be copied. Nothing is sent
/// anywhere: it lives in memory, holds no audio and no transcript text (only lengths), and is gone when the app closes.
/// TEMPORARY. The single switch for the whole voice diagnostic feature (the log, the chat-menu entry and the
/// automatic sheet after a failed start). Set to false, or delete this file and its uses, before any public build.
const bool kVoiceDiagnosticsEnabled = true;

class VoiceDiagnostics {
  VoiceDiagnostics._();

  static const _limit = 500;
  static final _lines = <String>[];

  /// Bumped on every new line, so the sheet repaints.
  static final revision = ValueNotifier<int>(0);

  /// Replaced in tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static void log(String line) {
    if (!kVoiceDiagnosticsEnabled) return;
    final t = clock();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.${t.millisecond.toString().padLeft(3, '0')}';
    _lines.add('$stamp $line');
    if (_lines.length > _limit) _lines.removeRange(0, _lines.length - _limit);
    revision.value++;
  }

  static String get text => _lines.join('\n');
  static int get length => _lines.length;

  static void clear() {
    _lines.clear();
    revision.value++;
  }
}

/// The diagnostic log as a bottom sheet with Copy and Clear.
Future<void> showVoiceDiagnostics(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _VoiceDiagnosticsSheet(),
  );
}

class _VoiceDiagnosticsSheet extends StatelessWidget {
  const _VoiceDiagnosticsSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Voice diagnostics (temporary)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 4),
              const Text('Stays on this phone. Copy it and send it to the developer if hands-free stops.',
                  style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: VoiceDiagnostics.revision,
                  builder: (_, __, ___) => SingleChildScrollView(
                    reverse: true,
                    child: SelectableText(
                      VoiceDiagnostics.length == 0 ? '(nothing logged yet)' : VoiceDiagnostics.text,
                      key: const ValueKey('voice-diagnostics-text'),
                      style: const TextStyle(fontFamily: 'Courier', fontSize: 11),
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const ValueKey('voice-diagnostics-copy'),
                    onPressed: () => Clipboard.setData(ClipboardData(text: VoiceDiagnostics.text)),
                    child: const Text('Copy'),
                  ),
                  TextButton(
                    key: const ValueKey('voice-diagnostics-clear'),
                    onPressed: VoiceDiagnostics.clear,
                    child: const Text('Clear'),
                  ),
                  TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
