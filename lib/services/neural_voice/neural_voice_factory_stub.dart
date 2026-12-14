import 'neural_speech_audio_backend.dart';

/// The web has no on-device neural voice: Apple/browser voices only.
Future<NeuralSpeechAudioBackend?> createNeuralBackend({required bool Function() keepSession}) async => null;
