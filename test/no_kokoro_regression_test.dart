// Kokoro is retired for good (the owner's decision, 2026-12-14): the coaches speak with the Supertonic 3 voices inside
// the app. These checks fail if Kokoro, or any speech server, becomes a requirement of the app, its backend, its tools
// or its build and release workflows again. Documents may still mention it only when they are marked as retired.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';

final _word = RegExp('kokoro', caseSensitive: false);
final _speechHost = RegExp('railway' r'\.app|SPEECH' '_URL', caseSensitive: false);

/// Everything that is built, shipped, deployed or run by a workflow.
const _active = [
  'lib',
  'backend',
  'tool',
  'scripts',
  'integration_test',
  'test',
  'ios',
  'android',
  'web',
  'packages',
  'assets',
  '.github',
];
const _activeFiles = ['pubspec.yaml', 'pubspec.lock', 'netlify.toml', 'analysis_options.yaml', 'l10n.yaml'];

/// Build output and third-party code that is not part of the repository.
bool _skipped(String path) =>
    RegExp(r'(^|/)(build|Pods|\.dart_tool|\.symlinks|node_modules|\.gradle|ephemeral)(/|$)').hasMatch(path) ||
    path.startsWith('assets/voices/') ||
    path == 'test/no_kokoro_regression_test.dart'; // this file names what it forbids

Iterable<File> _files(String root) sync* {
  final dir = Directory(root);
  if (!dir.existsSync()) return;
  for (final e in dir.listSync(recursive: true, followLinks: false)) {
    final path = e.path.replaceAll(r'\', '/');
    if (e is File && !_skipped(path)) yield e;
  }
}

String? _text(File f) {
  if (f.lengthSync() > 2 * 1024 * 1024) return null;
  try {
    return f.readAsStringSync();
  } on FileSystemException {
    return null; // not text
  }
}

void main() {
  final active = [
    for (final root in _active) ..._files(root),
    for (final f in _activeFiles)
      if (File(f).existsSync()) File(f),
  ];

  test('the active code, tools, tests and workflows were found', () {
    final paths = active.map((f) => f.path.replaceAll(r'\', '/')).toSet();
    for (final must in [
      'lib/services/voice_service.dart',
      'backend/worker.js',
      'tool/voices/fetch_voices.py',
      '.github/workflows/ios-build.yml',
      '.github/workflows/ios-sim-release-e2e.yml',
      '.github/workflows/test.yml',
      'pubspec.yaml',
    ]) {
      expect(paths, contains(must));
    }
  });

  test('no file of the app, backend, tools, tests or workflows is named after Kokoro', () {
    expect([for (final f in active) if (_word.hasMatch(f.path)) f.path], isEmpty);
  });

  test('nothing that is built, shipped, deployed or run mentions Kokoro', () {
    final found = <String>[];
    for (final f in active) {
      final text = _text(f);
      if (text == null) continue;
      final lines = text.split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (_word.hasMatch(lines[i])) found.add('${f.path}:${i + 1}');
      }
    }
    expect(found, isEmpty, reason: 'Kokoro is retired; the Supertonic 3 voices inside the app are the only coach voice');
  });

  test('no build, test or deploy workflow has a Kokoro option, check, secret, variable or speech server', () {
    final workflows = Directory('.github/workflows').listSync().whereType<File>().toList();
    expect(workflows, isNotEmpty);
    for (final f in workflows) {
      final s = f.readAsStringSync();
      expect(_word.hasMatch(s), isFalse, reason: f.path);
      expect(_speechHost.hasMatch(s), isFalse, reason: '${f.path} names a speech server');
    }
    final build = File('.github/workflows/ios-build.yml').readAsStringSync();
    // The TestFlight job starts from the owner's choices alone: it waits for no other job and no voice check.
    final signed = build.substring(build.indexOf('  signed-testflight:'));
    final header = signed.substring(0, signed.indexOf('    steps:'));
    expect(header, isNot(contains('needs:')));
    expect(header,
        contains("if: github.event_name == 'workflow_dispatch' && inputs.signed_build && !(inputs.internal_build_number > 0)"));
    expect(signed.substring(signed.indexOf('    steps:')).trimLeft().split('\n')[1].trim(), '- name: Check signing secrets',
        reason: 'the first step of the TestFlight job is the signing check, not a voice check');
    // The only voice step of a build: the bundled Supertonic 3 pack, fetched and hash-checked.
    expect(build, contains('python3 tool/voices/fetch_voices.py'));
    expect(build, contains('DEFINES=(--dart-define=DW_AVATAR_AUDIO_PATH="\$AVATAR_AUDIO_PATH")'));
  });

  test('the app needs no speech server at run time', () {
    final voice = File('lib/services/voice_service.dart').readAsStringSync();
    expect(voice, isNot(contains('package:http')));
    expect(voice, isNot(contains('https://')));
    for (final f in _files('lib')) {
      final text = _text(f);
      if (text == null) continue;
      expect(_speechHost.hasMatch(text), isFalse, reason: '${f.path} names a speech server');
    }
    expect(Directory('assets/voice_clips').existsSync(), isFalse, reason: 'the clips pre-rendered with the retired voice');
  });

  test('all four coaches have their own Supertonic 3 voice, with nothing else to fall back on but the Apple voice', () {
    expect({
      for (final c in Coaches.all) c.id: NeuralVoices.ownVoice(c).style,
    }, {'ava': 'F2', 'ethan': 'M4', 'sofia': 'F1', 'diego': 'M1'});
    for (final v in NeuralVoices.all) {
      expect(v.name, startsWith('Supertonic 3'));
    }
    expect(File('pubspec.yaml').readAsStringSync(), contains('- assets/voices/supertonic-3/'));
  });

  test('a document may mention Kokoro only when it says that Kokoro is retired', () {
    final stale = <String>[];
    for (final f in [..._files('docs'), for (final n in ['README.md', 'ADMIN.md', 'AGENTS.md', 'CLAUDE.md', 'NOTICE', 'Project.PRD.txt']) if (File(n).existsSync()) File(n)]) {
      final text = _text(f);
      if (text == null || !_word.hasMatch(text)) continue;
      if (!text.contains('RETIRED. Kokoro is retired')) stale.add(f.path);
    }
    expect(stale, isEmpty, reason: 'mark the page as retired or remove the mention');
  });
}
