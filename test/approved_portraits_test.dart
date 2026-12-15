import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/coach.dart';

void main() {
  // PR #40 (de430f7) is the owner's approved portrait set. Hash each
  // coach's hero, thumbnail and 19 facial frames in path order.
  const approved = {
    'ava': '28646d7fa459c9c5a9cdb0a29af5b4837e10e879977523d8ffa9b06803ff1f32',
    'ethan': 'c5f1591e1e8c5f734c7b38ee232210339543c17eaeae84045b59d06d011f7fec',
    'sofia': '3522c80d851c3284731513c7d1ea7fb188742fd63dd6a832b9474d3b4d67f189',
    'diego': '561bc69b268829cd7db57a7175a0e073e8d5aa03e7a2181dd81ea0271cce72b0',
  };

  for (final coach in Coaches.all) {
    test('${coach.name} retains the original portraits and facial frames', () {
      final files = [
        File(coach.heroAsset),
        File(coach.avatarAsset),
        ...Directory(
          'assets/avatar/${coach.id}',
        ).listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')),
      ]..sort((a, b) => a.path.compareTo(b.path));
      expect(files, hasLength(21));
      final digest = sha256.convert([
        for (final file in files)
          ...sha256.convert(file.readAsBytesSync()).bytes,
      ]);
      expect(digest.toString(), approved[coach.id]);
    });
  }
}
