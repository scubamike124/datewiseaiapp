import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/coach.dart';
import '../services/neural_voice/neural_voice_library.dart';
import '../services/neural_voice/neural_voices.dart';
import '../services/neural_voice/pcm_player.dart';
import '../services/voice_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'neural_voice_sheet.dart';

/// The chat's consent card for the coach's natural voice: shown when the coach's voice (in the coach's language) is not
/// on the phone and the person has not said "Not now". Nothing downloads without the tap on Download. The conversation
/// is never held up: until the voice is ready every sentence is spoken by the phone's voice, and the neural voice takes
/// over sentence by sentence once the pack is installed. Only this coach's voice is downloaded, never all four.
class NeuralVoiceOffer extends StatefulWidget {
  const NeuralVoiceOffer({super.key, required this.coach});

  final Coach coach;

  @override
  State<NeuralVoiceOffer> createState() => _NeuralVoiceOfferState();
}

class _NeuralVoiceOfferState extends State<NeuralVoiceOffer> {
  bool? _mobileData;
  bool _startedHere = false;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    networkIsExpensive().then((v) {
      if (mounted) setState(() => _mobileData = v);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _warmIfInstalled());
  }

  @override
  void didUpdateWidget(NeuralVoiceOffer old) {
    super.didUpdateWidget(old);
    if (old.coach.id != widget.coach.id) {
      _startedHere = false;
      _dismissed = false;
      _warmIfInstalled();
    }
  }

  /// The conversation screen is open: if this coach's voice is on the phone, load it now in the background so the first
  /// sentence is already neural (never blocks anything).
  void _warmIfInstalled() {
    if (!mounted) return;
    final voice = Provider.of<VoiceService?>(context, listen: false);
    final backend = voice is DeviceVoiceService ? voice.neural : null;
    final v = NeuralVoices.ownVoice(widget.coach);
    if (backend != null && backend.library.isInstalled(v)) {
      backend.warmInBackground(v.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final voice = Provider.of<VoiceService?>(context, listen: false);
    final backend = voice is DeviceVoiceService ? voice.neural : null;
    // With the keyboard open the room is for typing: the card comes back when it closes.
    if (backend == null || MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final library = backend.library;
    final neuralVoice = NeuralVoices.ownVoice(widget.coach);
    final app = context.watch<AppState>();
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final state = library.stateOf(neuralVoice.id);
        if (library.isInstalled(neuralVoice) || _dismissed) {
          return const SizedBox.shrink();
        }
        final failed = state.phase == NeuralInstallPhase.failed && _startedHere;
        if (!state.busy && !failed && app.neuralVoiceDeclined) {
          return const SizedBox.shrink();
        }
        return _card(
          context,
          library,
          backend.warmUp,
          neuralVoice,
          state,
          failed,
          app,
        );
      },
    );
  }

  Widget _card(
    BuildContext context,
    NeuralVoiceLibrary library,
    Future<void> Function() warmUp,
    NeuralVoice v,
    NeuralVoiceState state,
    bool failed,
    AppState app,
  ) {
    final l = context.l10n;
    final name = widget.coach.name;
    final mb = (v.downloadBytes / 1e6).round();
    final body =
        state.busy
            ? (state.phase == NeuralInstallPhase.installing
                ? l.neuralVoiceInstalling
                : l.neuralVoiceDownloading(
                  (state.progress * 100).clamp(0, 100).round(),
                ))
            : failed
            ? l.neuralVoiceFailed(neuralFailureText(l, state))
            : l.neuralOfferBody(name, mb);
    return Container(
      key: const ValueKey('neural-voice-offer'),
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              l.neuralOfferTitle(name),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppColors.textMuted,
            ),
          ),
          if (!state.busy && _mobileData == true)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l.neuralOfferMobileData(mb),
                key: const ValueKey('neural-offer-mobile-data'),
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
            ),
          if (state.busy)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: LinearProgressIndicator(
                key: const ValueKey('neural-offer-progress'),
                value:
                    state.phase == NeuralInstallPhase.installing
                        ? null
                        : state.progress.clamp(0, 1).toDouble(),
              ),
            ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (state.busy && state.phase == NeuralInstallPhase.downloading)
                TextButton(
                  key: const ValueKey('neural-offer-cancel'),
                  onPressed: () => library.cancel(v.id),
                  child: Text(l.neuralVoiceCancel),
                )
              else if (!state.busy) ...[
                TextButton(
                  key: const ValueKey('neural-offer-not-now'),
                  onPressed: () {
                    setState(
                      () => _dismissed = true,
                    ); // also after a failed download: retry stays in Settings
                    app.declineNeuralVoice();
                  },
                  child: Text(l.neuralOfferNotNow),
                ),
                TextButton(
                  key: const ValueKey('neural-offer-download'),
                  onPressed:
                      neuralAnyBusy(library)
                          ? null
                          : () {
                            setState(() => _startedHere = true);
                            library.install(v).then((ok) {
                              if (ok) warmUp();
                            });
                          },
                  child: Text(
                    l.neuralVoiceDownload,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
