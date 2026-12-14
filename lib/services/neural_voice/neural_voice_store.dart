import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'neural_voice_library.dart';
import 'neural_voices.dart';

/// Unpacks [archivePath] (a sherpa-onnx voice pack, tar.bz2) into [outDir], keeping only `model.onnx` (the
/// `<modelName>` file), `tokens.txt` and `MODEL_CARD`: the espeak-ng-data folder in the pack is GPL data the app
/// does not use and is dropped.
typedef NeuralPackExtractor = Future<void> Function(String archivePath, String outDir, String modelName);

/// Downloads, verifies and unpacks the neural voice packs.
///
/// Every file is fetched over HTTPS and compared with the SHA-256 pinned in [NeuralVoices] before anything is
/// unpacked; a mismatch deletes the download and installs nothing. A voice is unpacked into a temporary folder and
/// renamed into place only when complete, so an interrupted install never leaves a half voice that looks ready.
class NeuralVoiceStore extends ChangeNotifier implements NeuralVoiceLibrary {
  NeuralVoiceStore({required this.root, http.Client? client, NeuralPackExtractor? extractor})
      : _client = client ?? http.Client(),
        _extract = extractor ?? extractPack;

  final Directory root;
  final http.Client _client;
  final NeuralPackExtractor _extract;
  final _states = <String, NeuralVoiceState>{};
  final _canceled = <String>{};
  Future<void>? _running;

  /// A stalled connection is dropped after this long without data.
  @visibleForTesting
  static Duration idleTimeout = const Duration(seconds: 30);

  @override
  NeuralVoiceState stateOf(String id) => _states[id] ?? const NeuralVoiceState(NeuralInstallPhase.none);

  /// True when [voice] is complete on the device (a quick check: no hashing).
  @override
  bool isInstalled(NeuralVoice voice) => pathsOf(voice) != null;

  /// A voice folder left by an earlier catalog entry (another model under the same voice id) is not this voice: it is
  /// offered for download again, so a coach never keeps speaking with a replaced model.
  static bool _isThisPack(File ready, NeuralVoice voice) {
    if (!ready.existsSync()) return false;
    try {
      final sha = (jsonDecode(ready.readAsStringSync()) as Map)['archiveSha256'];
      return sha == null || sha == voice.archiveSha256;
    } catch (_) {
      return false;
    }
  }

  @override
  NeuralVoicePaths? pathsOf(NeuralVoice voice) {
    final dir = p.join(root.path, voice.id);
    final model = p.join(dir, 'model.onnx');
    final tokens = p.join(dir, 'tokens.txt');
    final lexicon = voice.lexicon == null ? null : p.join(root.path, voice.lexicon!.fileName);
    final ok = _isThisPack(File(p.join(dir, 'ready.json')), voice) &&
        File(model).existsSync() &&
        File(tokens).existsSync() &&
        (lexicon == null || File('$lexicon.ok').existsSync() && File(lexicon).existsSync());
    return ok ? NeuralVoicePaths(model: model, tokens: tokens, lexicon: lexicon) : null;
  }

  /// Marks voices already on disk as ready (call once at start).
  Future<void> refresh() async {
    for (final v in NeuralVoices.all) {
      if (_states[v.id]?.busy ?? false) continue;
      if (isInstalled(v)) _states[v.id] = const NeuralVoiceState(NeuralInstallPhase.ready);
    }
    notifyListeners();
  }

  /// Downloads and installs [voice] (and the English lexicon the first time). Returns true when it is ready.
  /// One install runs at a time; a second request waits for the first.
  @override
  Future<bool> install(NeuralVoice voice) async {
    while (_running != null) {
      await _running;
    }
    if (isInstalled(voice)) {
      _set(voice.id, const NeuralVoiceState(NeuralInstallPhase.ready));
      return true;
    }
    final done = Completer<void>();
    _running = done.future;
    _canceled.remove(voice.id);
    try {
      await root.create(recursive: true);
      _set(voice.id, const NeuralVoiceState(NeuralInstallPhase.downloading));
      final lexicon = voice.lexicon;
      final total = voice.downloadBytes;
      var done0 = 0;
      void progress(int bytes) => _set(voice.id, NeuralVoiceState(NeuralInstallPhase.downloading, progress: (done0 + bytes) / total));

      if (lexicon != null && !File('${p.join(root.path, lexicon.fileName)}.ok').existsSync()) {
        final file = File(p.join(root.path, lexicon.fileName));
        await _download(voice.id, lexicon.url, file, lexicon.sha256, lexicon.bytes, progress);
        // The checksum covers the file as published; the words it lacks are added after it has been verified.
        await file.writeAsString(NeuralVoices.englishLexiconSupplement, mode: FileMode.append);
        await File('${file.path}.ok').writeAsString(lexicon.sha256);
      }
      done0 = lexicon?.bytes ?? 0;
      final archive = File(p.join(root.path, '${voice.id}.tar.bz2.part'));
      await _download(voice.id, voice.archiveUrl, archive, voice.archiveSha256, voice.archiveBytes, progress);

      _set(voice.id, const NeuralVoiceState(NeuralInstallPhase.installing, progress: 1));
      final tmp = Directory(p.join(root.path, '${voice.id}.installing'));
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      await tmp.create(recursive: true);
      await _extract(archive.path, tmp.path, voice.modelName);
      for (final f in ['model.onnx', 'tokens.txt']) {
        final file = File(p.join(tmp.path, f));
        if (!file.existsSync() || file.lengthSync() == 0) throw StateError('the voice pack has no $f');
      }
      await File(p.join(tmp.path, 'ready.json')).writeAsString(jsonEncode({
        'voice': voice.name,
        'archiveSha256': voice.archiveSha256,
        'lexiconSha256': voice.lexicon?.sha256,
      }));
      final finalDir = Directory(p.join(root.path, voice.id));
      if (finalDir.existsSync()) finalDir.deleteSync(recursive: true);
      await tmp.rename(finalDir.path);
      if (archive.existsSync()) archive.deleteSync();
      _set(voice.id, const NeuralVoiceState(NeuralInstallPhase.ready));
      return true;
    } catch (e) {
      _cleanup(voice);
      final canceled = _canceled.remove(voice.id);
      _set(voice.id, canceled ? const NeuralVoiceState(NeuralInstallPhase.none) : NeuralVoiceState(NeuralInstallPhase.failed, error: _reason(e), failure: _kind(e)));
      return false;
    } finally {
      _running = null;
      done.complete();
    }
  }

  /// Stops a download in progress; the partial file is deleted.
  @override
  void cancel(String id) {
    if (stateOf(id).busy) _canceled.add(id);
  }

  /// Deletes an installed voice (the shared English lexicon stays: the other English voice uses it).
  @override
  Future<void> remove(NeuralVoice voice) async {
    final dir = Directory(p.join(root.path, voice.id));
    if (dir.existsSync()) await dir.delete(recursive: true);
    _set(voice.id, const NeuralVoiceState(NeuralInstallPhase.none));
  }

  void _cleanup(NeuralVoice voice) {
    for (final path in [p.join(root.path, '${voice.id}.tar.bz2.part'), p.join(root.path, '${voice.id}.installing')]) {
      try {
        if (FileSystemEntity.isDirectorySync(path)) {
          Directory(path).deleteSync(recursive: true);
        } else if (File(path).existsSync()) {
          File(path).deleteSync();
        }
      } catch (_) {}
    }
    final lexicon = voice.lexicon;
    if (lexicon != null && !File('${p.join(root.path, lexicon.fileName)}.ok').existsSync()) {
      try {
        File(p.join(root.path, lexicon.fileName)).deleteSync();
      } catch (_) {}
    }
  }

  NeuralFailure _kind(Object e) {
    if (e is _Verification) return e.kind;
    if (e is FileSystemException) return NeuralFailure.space;
    if (e is TimeoutException || e is SocketException || e is http.ClientException) return NeuralFailure.interrupted;
    return NeuralFailure.invalid;
  }

  String _reason(Object e) {
    if (e is _Verification) return e.message;
    if (e is FileSystemException) return 'could not write the voice (is the phone out of space?)';
    if (e is TimeoutException || e is SocketException || e is http.ClientException) return 'the download was interrupted';
    return '$e';
  }

  void _set(String id, NeuralVoiceState s) {
    _states[id] = s;
    notifyListeners();
  }

  Future<void> _download(
      String id, String url, File dest, String expectedSha256, int expectedBytes, void Function(int bytes) onProgress) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https') throw _Verification('refusing a non-HTTPS download');
    if (dest.existsSync()) dest.deleteSync();
    final response = await _open(uri);
    final sink = dest.openWrite();
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    var received = 0;
    try {
      await for (final chunk in response.stream.timeout(idleTimeout)) {
        if (_canceled.contains(id)) throw _Verification('canceled');
        received += chunk.length;
        // A host that sends far more than the pinned size is not the file we pinned.
        if (received > expectedBytes + (1 << 20)) throw _Verification('the download is larger than expected');
        hasher.add(chunk);
        sink.add(chunk);
        onProgress(received);
      }
      hasher.close();
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (digest.value.toString() != expectedSha256) {
      if (dest.existsSync()) dest.deleteSync();
      throw _Verification('the downloaded voice did not match its checksum and was discarded', NeuralFailure.checksum);
    }
  }

  /// GET [uri], following at most [maxRedirects] redirects by hand so that every hop must be HTTPS (GitHub release assets
  /// redirect to its CDN). The checksum is the real protection; this keeps a downgrade to HTTP from ever being tried.
  static const maxRedirects = 4;
  Future<http.StreamedResponse> _open(Uri uri) async {
    var current = uri;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (current.scheme != 'https') throw _Verification('refusing a non-HTTPS download');
      final request = http.Request('GET', current)..followRedirects = false;
      final response = await _client.send(request).timeout(idleTimeout);
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        final location = response.headers['location'];
        unawaited(response.stream.drain<void>().catchError((Object _) {}));
        if (location == null) throw _Verification('the download server sent a bad redirect');
        current = current.resolve(location);
        continue;
      }
      if (response.statusCode != 200) throw _Verification('the download server answered ${response.statusCode}', NeuralFailure.server);
      return response;
    }
    throw _Verification('too many redirects');
  }

  /// The default [NeuralPackExtractor]: bzip2 + tar in a background isolate.
  static Future<void> extractPack(String archivePath, String outDir, String modelName) =>
      Isolate.run(() => _extractSync(archivePath, outDir, modelName));

  /// bzip2 to a temporary tar on disk, then tar entries streamed out one by one: memory stays small (the 63 MB model is
  /// never held whole). Entries with an absolute path or a `..` segment make the whole pack invalid; links and
  /// directories are skipped; only the three wanted file names are written, always at a fixed place in [outDir].
  static void _extractSync(String archivePath, String outDir, String modelName) {
    final tarPath = p.join(outDir, '.pack.tar');
    final input = InputFileStream(archivePath);
    final tarOut = OutputFileStream(tarPath);
    try {
      BZip2Decoder().decodeStream(input, tarOut);
    } finally {
      tarOut.closeSync();
      input.closeSync();
    }
    final tarIn = InputFileStream(tarPath);
    try {
      final archive = TarDecoder().decodeStream(tarIn);
      for (final f in archive.files) {
        final name = f.name.replaceAll('\\', '/');
        if (name.startsWith('/') || name.split('/').contains('..')) {
          throw StateError('the voice pack has an unsafe file path');
        }
        if (!f.isFile || f.isSymbolicLink) continue;
        final base = p.posix.basename(name);
        final target = base == modelName ? 'model.onnx' : (base == 'tokens.txt' || base == 'MODEL_CARD' ? base : null);
        if (target == null) continue;
        final out = OutputFileStream(p.join(outDir, target));
        try {
          f.writeContent(out);
        } finally {
          out.closeSync();
        }
      }
    } finally {
      tarIn.closeSync();
      File(tarPath).deleteSync();
    }
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
}

class _Verification implements Exception {
  _Verification(this.message, [this.kind = NeuralFailure.invalid]);
  final String message;
  final NeuralFailure kind;
  @override
  String toString() => message;
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
