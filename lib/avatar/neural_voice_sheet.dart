import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/coach.dart';
import '../services/neural_voice/neural_voice_library.dart';
import '../services/neural_voice/neural_voices.dart';
import '../services/voice_service.dart';
import '../theme/app_theme.dart';
import '../widgets/dw.dart';

/// True when this device can use the on-device neural voice (iPhone with the voice engine created).
bool neuralVoiceAvailable(BuildContext context) {
  final voice = Provider.of<VoiceService?>(context, listen: false);
  return voice is DeviceVoiceService && voice.neural != null;
}

/// The failure reason in the person's language.
String neuralFailureText(AppLocalizations l, NeuralVoiceState state) => switch (state.failure) {
      NeuralFailure.interrupted => l.neuralFailInterrupted,
      NeuralFailure.checksum => l.neuralFailChecksum,
      NeuralFailure.space => l.neuralFailSpace,
      NeuralFailure.server => l.neuralFailServer,
      _ => l.neuralFailInvalid,
    };

/// True while any voice is downloading or unpacking: a second Download waits for nothing silently, it is disabled.
bool neuralAnyBusy(NeuralVoiceLibrary library) => NeuralVoices.all.any((v) => library.stateOf(v.id).busy);

/// Settings › "Natural coach voice": the one-time download card for the free on-device voices.
Future<void> showNeuralVoiceSheet(BuildContext context) {
  final voice = Provider.of<VoiceService?>(context, listen: false);
  final library = voice is DeviceVoiceService ? voice.neural?.library : null;
  if (library == null) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => NeuralVoiceCard(library: library, switchedOff: voice is DeviceVoiceService && voice.neuralSwitchedOff),
  );
}

/// The card: what the voice is, its size, one row per coach with Download / progress / Cancel / Ready / Remove.
class NeuralVoiceCard extends StatelessWidget {
  const NeuralVoiceCard({super.key, required this.library, this.switchedOff = false});

  final NeuralVoiceLibrary library;

  /// The voice stopped working this session (repeated failures): said plainly.
  final bool switchedOff;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return SafeArea(
      child: SingleChildScrollView(
        key: const ValueKey('neural-voice-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text(l.neuralVoiceTitle, style: AppText.name.copyWith(fontSize: 22))),
            const SizedBox(height: 10),
            Text(l.neuralVoiceBody, style: const TextStyle(fontSize: 15, height: 1.45, color: AppColors.text)),
            if (switchedOff) ...[
              const SizedBox(height: 10),
              Text(l.neuralVoiceSwitchedOff,
                  key: const ValueKey('neural-voice-switched-off'),
                  style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.textMuted)),
            ],
            const SizedBox(height: 14),
            ListenableBuilder(
              listenable: library,
              builder: (context, _) => Column(
                children: [for (final coach in Coaches.all) _CoachVoiceRow(coach: coach, library: library)],
              ),
            ),
            const SizedBox(height: 12),
            DwButton(label: l.neuralVoiceDone, expand: true, onPressed: () => Navigator.pop(context)),
          ],
        ),
      ),
    );
  }
}

class _CoachVoiceRow extends StatelessWidget {
  const _CoachVoiceRow({required this.coach, required this.library});

  final Coach coach;
  final NeuralVoiceLibrary library;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final voice = NeuralVoices.ownVoice(coach);
    final state = library.stateOf(voice.id);
    final installed = library.isInstalled(voice);
    final megabytes = (voice.downloadBytes / 1e6).round();
    final title = l.neuralVoiceCoachRow(coach.name, coach.language.label, megabytes);

    final String status;
    final String? action;
    final VoidCallback? onAction;
    if (state.phase == NeuralInstallPhase.downloading) {
      status = l.neuralVoiceDownloading((state.progress * 100).clamp(0, 100).round());
      action = l.neuralVoiceCancel;
      onAction = () => library.cancel(voice.id);
    } else if (state.phase == NeuralInstallPhase.installing) {
      status = l.neuralVoiceInstalling;
      action = null;
      onAction = null;
    } else if (installed) {
      status = l.neuralVoiceReady;
      action = l.neuralVoiceRemove;
      onAction = () => library.remove(voice);
    } else if (state.phase == NeuralInstallPhase.failed) {
      status = l.neuralVoiceFailed(neuralFailureText(l, state));
      action = l.neuralVoiceDownload;
      onAction = neuralAnyBusy(library) ? null : () => library.install(voice);
    } else {
      status = '';
      action = l.neuralVoiceDownload;
      onAction = neuralAnyBusy(library) ? null : () => library.install(voice);
    }

    return Padding(
      key: ValueKey('neural-voice-${voice.id}-${coach.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.text)),
                if (status.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(status, style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.textMuted)),
                  ),
                if (state.phase == NeuralInstallPhase.downloading)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(value: state.progress.clamp(0, 1).toDouble()),
                  ),
              ],
            ),
          ),
          if (action != null)
            TextButton(
              key: ValueKey('neural-voice-action-${coach.id}'),
              onPressed: onAction,
              child: Text(action),
            ),
        ],
      ),
    );
  }
}
