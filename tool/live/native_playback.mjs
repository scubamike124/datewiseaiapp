import { execFile } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';

const exec = promisify(execFile);
const options = { timeout: 45000 };

export function hasAudiblePcm(wav) {
  if (wav.length < 44 || wav.toString('ascii', 0, 4) !== 'RIFF' ||
      wav.toString('ascii', 8, 12) !== 'WAVE') return false;
  let sampleRate = 0;
  for (let offset = 12; offset + 8 <= wav.length;) {
    const id = wav.toString('ascii', offset, offset + 4);
    const size = wav.readUInt32LE(offset + 4);
    const start = offset + 8;
    const end = start + size;
    if (end > wav.length) return false;
    if (id === 'fmt ' && size >= 16) {
      if (wav.readUInt16LE(start) === 1 && wav.readUInt16LE(start + 14) === 16) {
        sampleRate = wav.readUInt32LE(start + 4);
      }
    } else if (id === 'data' && sampleRate > 0) {
      if (size < sampleRate * 0.2) return false;
      let audible = 0;
      for (let i = start; i + 1 < end; i += 2) {
        if (Math.abs(wav.readInt16LE(i)) > 128 && ++audible >= sampleRate * 0.02) return true;
      }
      return false;
    }
    offset = end + (size & 1);
  }
  return false;
}

export async function macVoicePlayers() {
  const { stdout } = await exec('/usr/bin/say', ['-v', '?'], options);
  const voices = stdout.split('\n').map((line) => line.match(/^(.+?)\s+([a-z]{2}_[A-Z]{2})\s+#/))
    .filter(Boolean).map((match) => ({ name: match[1].trim(), locale: match[2] }));
  function voiceFor(prefix, preferred) {
    return voices.find(({ name, locale }) => locale.startsWith(prefix) && name === preferred)
      ?? voices.find(({ locale }) => locale.startsWith(prefix));
  }
  const chosen = [voiceFor('en_', 'Samantha'), voiceFor('es_', 'Paulina')];
  if (chosen.some((voice) => !voice)) throw new Error('Native English or Spanish voice unavailable');
  return async (reply, turn) => {
    const voice = chosen[turn % 2];
    const dir = await mkdtemp(join(tmpdir(), 'datewise-speech-'));
    try {
      const speech = join(dir, 'speech.txt');
      const wav = join(dir, 'speech.wav');
      const aiff = join(dir, 'speech.aiff');
      // Strip Apple speech command delimiters and Flutter's reply options.
      const text = reply.split(/^OPTIONS:/im)[0].replace(/[\[\]*]/g, '').trim();
      await writeFile(speech, text, { mode: 0o600 });
      await exec('/usr/bin/say', ['-v', voice.name, '-f', speech, '-o', aiff], options);
      await exec('/usr/bin/afconvert', ['-f', 'WAVE', '-d', 'LEI16@22050', '-c', '1', aiff, wav], options);
      if (!hasAudiblePcm(await readFile(wav))) throw new Error('No speech PCM');
      await exec('/usr/bin/afplay', [wav], options);
      return voice.locale;
    } finally {
      await rm(dir, { recursive: true, force: true });
    }
  };
}
