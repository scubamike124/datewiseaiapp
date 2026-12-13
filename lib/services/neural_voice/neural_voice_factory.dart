// The native pieces (files, isolates, sherpa-onnx) are imported only where dart:io exists, so the web build is
// unaffected.
export 'neural_voice_factory_stub.dart' if (dart.library.io) 'neural_voice_factory_io.dart';
