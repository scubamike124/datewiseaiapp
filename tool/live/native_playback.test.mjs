import assert from 'node:assert/strict';
import { test } from 'node:test';
import { hasAudiblePcm } from './native_playback.mjs';

function fixture(amplitude) {
  const dataSize = 22050 * 2;
  const wav = Buffer.alloc(44 + dataSize);
  wav.write('RIFF');
  wav.writeUInt32LE(wav.length - 8, 4);
  wav.write('WAVEfmt ', 8);
  wav.writeUInt32LE(16, 16);
  wav.writeUInt16LE(1, 20);
  wav.writeUInt16LE(1, 22);
  wav.writeUInt32LE(22050, 24);
  wav.writeUInt32LE(44100, 28);
  wav.writeUInt16LE(2, 32);
  wav.writeUInt16LE(16, 34);
  wav.write('data', 36);
  wav.writeUInt32LE(dataSize, 40);
  for (let i = 44; i < wav.length; i += 2) wav.writeInt16LE(i % 4 === 0 ? amplitude : -amplitude, i);
  return wav;
}

test('audio gate rejects silence, truncated WAV and insufficient amplitude', () => {
  assert.equal(hasAudiblePcm(fixture(0)), false);
  assert.equal(hasAudiblePcm(fixture(128)), false);
  assert.equal(hasAudiblePcm(fixture(1000).subarray(0, 4000)), false);
  assert.equal(hasAudiblePcm(fixture(1000)), true);
});
