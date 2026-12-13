import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../services/voice_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/dw.dart';

/// Settings › "More natural coach voices": how to download Apple's free
/// Premium / Enhanced voices, which the voice service then prefers
/// (DeviceVoiceService.pickVoice ranks Premium > Enhanced > default).
Future<void> showPremiumVoiceTip(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final l = ctx.l10n;
      return SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('voice-quality-sheet'),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(l.voiceQualityTitle, style: AppText.name.copyWith(fontSize: 22)),
              ),
              const SizedBox(height: 10),
              Text(l.voiceQualityBody, style: const TextStyle(fontSize: 15, height: 1.45, color: AppColors.text)),
              if (_voiceInUse(ctx) case final inUse?) ...[
                const SizedBox(height: 10),
                Text(inUse,
                    key: const ValueKey('voice-quality-in-use'),
                    style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textMuted)),
              ],
              if (_voiceReport(ctx) case final report?) ...[
                const SizedBox(height: 6),
                TextButton(
                  key: const ValueKey('voice-details-button'),
                  onPressed: () => _showVoiceDetails(ctx, report),
                  child: Text(l.voiceDetailsButton),
                ),
              ],
              const SizedBox(height: 12),
              DwButton(label: l.voiceQualityDone, expand: true, onPressed: () => Navigator.pop(ctx)),
            ],
          ),
        ),
      );
    },
  );
}

/// "Ava's voice on this device: Samantha (Standard)", when the device voice is in use; null elsewhere (web, tests).
String? _voiceInUse(BuildContext context) {
  final voice = Provider.of<VoiceService?>(context, listen: false);
  final state = Provider.of<AppState?>(context, listen: false);
  if (voice is! DeviceVoiceService || state == null) return null;
  final coach = state.selectedCoach;
  final inUse = voice.voiceInUse(coach);
  if (inUse == null) return null;
  final l = context.l10n;
  final label = switch (inUse.quality) {
    >= DeviceVoiceService.qualityPremium => l.voiceQualityLabelPremium,
    DeviceVoiceService.qualityEnhanced => l.voiceQualityLabelEnhanced,
    >= DeviceVoiceService.qualityCompact => l.voiceQualityLabelStandard,
    _ => l.voiceQualityLabelBasic,
  };
  return l.voiceQualityInUse(coach.name, '${inUse.name} ($label)');
}

String? _voiceReport(BuildContext context) {
  final voice = Provider.of<VoiceService?>(context, listen: false);
  return voice is DeviceVoiceService ? voice.voiceReport() : null;
}

/// Every installed English and Spanish voice with its quality, and the voice each coach uses; can be copied.
Future<void> _showVoiceDetails(BuildContext context, String report) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.l10n.voiceDetailsButton),
      content: SingleChildScrollView(
        child: SelectableText(report, key: const ValueKey('voice-details-text'), style: const TextStyle(fontSize: 12.5, height: 1.4)),
      ),
      actions: [
        TextButton(
          key: const ValueKey('voice-details-copy'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: report));
            if (ctx.mounted) {
              ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(ctx.l10n.voiceDetailsCopied)));
            }
          },
          child: Text(ctx.l10n.voiceDetailsCopy),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l10n.voiceQualityDone)),
      ],
    ),
  );
}
