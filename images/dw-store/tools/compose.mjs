// Composes the DateWise store promotional images (v2) from REAL screenshots of the app.
// Inputs : rawDir  = web review build captures (capture_raw.mjs) in <rawDir>/<locale>/<6.9|6.5|ipad-13>/NN-name.png
//          simDir  = iOS simulator captures (ios-sim-release-e2e, voice-*.png), real native app
// Usage  : node compose.mjs <rawDir> <simDir> <outDir> <sourceCommit> <simRun>
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
const { chromium } = (await import(process.env.PLAYWRIGHT_MODULE || 'playwright')).default;
const [, , rawDir, simDir, outDir, commit, simRun] = process.argv;
const repo = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../../..');
const font = (f) => `data:font/ttf;base64,${fs.readFileSync(path.join(repo, 'assets/fonts', f)).toString('base64')}`;
const FONTS = `@font-face{font-family:Newsreader;src:url(${font('Newsreader-Medium.ttf')});font-weight:500}
@font-face{font-family:Newsreader;font-style:italic;src:url(${font('Newsreader-Italic.ttf')})}
@font-face{font-family:Inter;src:url(${font('Inter-Medium.ttf')});font-weight:500}
@font-face{font-family:Inter;src:url(${font('Inter-SemiBold.ttf')});font-weight:600}
@font-face{font-family:Inter;src:url(${font('Inter-Bold.ttf')});font-weight:700}`;
const b64 = (f) => fs.readFileSync(f).toString('base64');
const sha = (f) => crypto.createHash('sha256').update(fs.readFileSync(f)).digest('hex');

// Brand: tones sampled from assets/icon/app_icon.png (indigo field, pink/magenta heart) + the app's gold.
const BG = 'radial-gradient(90% 38% at 50% 40%,rgba(255,120,190,.30),rgba(255,120,190,0) 70%),linear-gradient(168deg,#3A1A7A 0%,#5E2796 30%,#A12F96 62%,#E0488F 100%)';
const RING = 'linear-gradient(160deg,#FF6AAE,#B04CFF 55%,#FF4D9A)';

// Captions (for owner approval). Every claim is listed in FEATURE_VERIFICATION.md.
const C = {
  voice1: { en: ['Just talk. Your coach talks back.', 'Hands-free voice conversations with your AI dating coach.'], es: ['Habla. Tu coach te responde.', 'Conversaciones por voz, manos libres, con tu coach de citas con IA.'] },
  voice2: { en: ['It listens. You just speak.', 'The microphone reopens by itself after each reply.'], es: ['Te escucha. Tú solo habla.', 'El micrófono se vuelve a abrir solo después de cada respuesta.'] },
  coaches: { en: ['Pick the coach who fits you', 'Ava, Ethan, Sofía and Diego, in English and Spanish.'], es: ['Elige al coach que va contigo', 'Ava, Ethan, Sofía y Diego, en español y en inglés.'] },
  chat: { en: ['Never wonder what to say', 'Get message ideas, then copy the one you like.'], es: ['Sabrás qué escribir', 'Ideas para tus mensajes, con una coach que te escucha.'] },
  plan: { en: ['A simple plan for your week', 'Practice a conversation, improve your profile, prepare for a date.'], es: null },
  progress: { en: ['See how far you have come', 'Counted on your device from what you actually did.'], es: ['Mira cuánto has avanzado', 'Calculado en tu dispositivo a partir de lo que realmente hiciste.'] },
  privacy: { en: ['You stay in control', 'Coach memory is off unless you turn it on.'], es: ['Tú tienes el control', 'La memoria del coach está apagada salvo que la actives.'] },
};
const W = (n) => `${n}.png`;
// phone sets: [id, kind, rawfile or sim file]
const PHONE = {
  en: [['voice1', 'sim', 'voice-ava-4-second-reply.png'], ['voice2', 'sim', 'voice-ethan-3-listening.png'], ['coaches', 'web', '01-coaches'], ['chat', 'web', '03-chat'], ['plan', 'web', '02-home'], ['progress', 'web', '06-progress'], ['privacy', 'web', '05-privacy']],
  es: [['voice1', 'sim', 'voice-sofia-first-reply.png'], ['voice2', 'sim', 'voice-diego-3-listening.png'], ['coaches', 'web', '01-coaches'], ['chat', 'web', '03-chat'], ['progress', 'web', '06-progress'], ['privacy', 'web', '05-privacy']],
};
// iPad compositions: [headline id, left panel, [right top, right bottom]]
const IPAD = {
  en: [['coaches', '01-coaches', ['03-chat', '06-progress']], ['plan', '02-home', ['03-chat', '06-progress']], ['privacy', '05-privacy', ['03-chat', '02-home']]],
  es: [['coaches', '01-coaches', ['03-chat', '06-progress']], ['privacy', '05-privacy', ['03-chat', '06-progress']]],
};
const TARGETS = [
  { store: 'app-store', key: 'iphone-6.9', w: 1320, h: 2868, raw: '6.9', head: 0.235 },
  { store: 'app-store', key: 'iphone-6.5', w: 1284, h: 2778, raw: '6.5', head: 0.235 },
  { store: 'google-play', key: 'phone-1080x1920', w: 1080, h: 1920, raw: '6.9', head: 0.27 },
];

const browser = await chromium.launch();
async function render(htmlStr, w, h, file, type = 'png', quality) {
  const ctx = await browser.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
  const p = await ctx.newPage();
  await p.setContent(htmlStr, { waitUntil: 'load' });
  await p.evaluate(() => document.fonts.ready);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  await p.screenshot({ path: file, type, quality });
  await ctx.close();
}
// Content box of an iPad raw screen (drops the empty bottom, the tab bar and the empty side margins).
const bboxPage = await (await browser.newContext()).newPage();
async function bbox(file, W_, H_) {
  return bboxPage.evaluate(async ([src, W_, H_]) => {
    const im = new Image(); im.src = src; await im.decode();
    const c = document.createElement('canvas'); c.width = im.width; c.height = im.height;
    const x = c.getContext('2d', { willReadFrequently: true }); x.drawImage(im, 0, 0);
    const d = x.getImageData(0, 0, im.width, im.height).data;
    const px = (X, Y) => { const i = (Y * im.width + X) * 4; return [d[i], d[i + 1], d[i + 2]]; };
    const diff = (a, b) => Math.abs(a[0] - b[0]) + Math.abs(a[1] - b[1]) + Math.abs(a[2] - b[2]);
    const limit = Math.floor(im.height * 0.9); // above the tab bar
    let bottom = 0, left = im.width, right = 0;
    for (let Y = 0; Y < limit; Y += 2) for (let X = 4; X < im.width - 4; X += 2) {
      if (diff(px(X, Y), px(4, Y)) > 36 && diff(px(X, Y), px(im.width - 5, Y)) > 36) { bottom = Y; left = Math.min(left, X); right = Math.max(right, X); }
    }
    return { x: Math.max(0, left - 70), y: 0, w: Math.min(im.width, right + 70) - Math.max(0, left - 70), h: Math.min(limit, bottom + 70) };
  }, ['data:image/png;base64,' + b64(file), W_, H_]);
}

const FRAME_SHADOW = (u) => `0 0 0 ${5 * u}px rgba(255,255,255,.18),0 ${50 * u}px ${130 * u}px rgba(20,0,50,.55),0 0 ${220 * u}px rgba(255,90,170,.35)`;
const head = (u, h1, sub, hh, wide) => `<header><div class="brand">DATEWISE AI</div><h1>${h1}</h1><div class="sub">${sub}</div></header>`;
const CSS = (t, top, u, wide) => `${FONTS}
html,body{margin:0;width:${t.w}px;height:${t.h}px;overflow:hidden}
body{background:${BG};color:#fff;font-family:Inter,sans-serif;position:relative}
header{position:absolute;top:0;left:${50 * u}px;right:${50 * u}px;height:${top}px;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;gap:${18 * u}px}
.brand{font:700 ${(wide ? 26 : 28) * u}px Inter;letter-spacing:${7 * u}px;color:#fff;background:linear-gradient(90deg,#FF4D9A,#8E4DFF);padding:${10 * u}px ${28 * u}px;border-radius:99px}
h1{margin:0;font:500 ${(wide ? 130 : 118) * u}px/1.04 Newsreader,serif;letter-spacing:-1px;text-wrap:balance;text-shadow:0 ${3 * u}px ${24 * u}px rgba(30,0,70,.45)}
.sub{font:600 ${(wide ? 50 : 46) * u}px/1.25 Inter;color:#FFEAF6;text-wrap:balance;max-width:${t.w * 0.88}px;text-shadow:0 ${2 * u}px ${14 * u}px rgba(30,0,70,.5)}
.dev{position:absolute;overflow:hidden;background-repeat:no-repeat;box-shadow:${FRAME_SHADOW(u)};outline:${7 * u}px solid transparent}
.ring{position:absolute;background:${RING};padding:${7 * u}px;box-sizing:content-box}`;

function phoneHtml(t, id, loc, imgPath, im, cropTop) {
  const [h1, sub] = C[id][loc];
  const u = t.w / 1320, top = Math.round(t.h * t.head), bottom = Math.round(t.h * 0.028);
  const ih = im.h - cropTop;
  let ch = t.h - top - bottom - 14 * u, cw = Math.round(ch * im.w / ih);
  if (cw > t.w * 0.86) { cw = Math.round(t.w * 0.86); ch = Math.round(cw * ih / im.w); }
  const r = Math.round(cw * 0.085);
  return `<!doctype html><html><head><meta charset="utf-8"><style>${CSS(t, top, u, false)}
  .ring{left:${(t.w - cw) / 2 - 7 * u}px;top:${top - 7 * u}px;width:${cw}px;height:${ch}px;border-radius:${r + 7 * u}px;box-shadow:${FRAME_SHADOW(u)}}
  .ring div{width:${cw}px;height:${ch}px;border-radius:${r}px;overflow:hidden;background:#150C10}
  .ring img{width:${cw}px;display:block;margin-top:${-Math.round(cropTop * cw / im.w)}px}
  </style></head><body>${head(u, h1, sub)}<div class="ring"><div><img src="data:image/png;base64,${b64(imgPath)}"></div></div></body></html>`;
}

function ipadHtml(t, id, loc, panels) {
  const [h1, sub] = C[id][loc];
  const u = t.w / 1320, g = 44, M = 56;
  const a = (p) => p.box.h / p.box.w;
  const [L, B, Cc] = panels;
  const Hh = t.h - Math.round(t.h * 0.24) - M;
  let wl = Hh / a(L), wr = (Hh - g) / (a(B) + a(Cc));
  const k = Math.min(1, (t.w - 2 * M - g) / (wl + wr));
  wl *= k; wr *= k;
  const total = wl + wr + g, x0 = (t.w - total) / 2;
  const pane = (p, x, y, w) => {
    const s = w / p.box.w, h = p.box.h * s, rd = 34;
    return `<div class="ring" style="left:${x - 7}px;top:${y - 7}px;border-radius:${rd + 7}px"><div style="width:${w}px;height:${h}px;border-radius:${rd}px;overflow:hidden;background-color:#150C10;background-image:url(data:image/png;base64,${b64(p.file)});background-repeat:no-repeat;background-size:${2064 * s}px ${2752 * s}px;background-position:${-p.box.x * s}px ${-p.box.y * s}px"></div></div>`;
  };
  const hl = wl * a(L), hb = wr * a(B), hc = wr * a(Cc);
  const Hg = Math.max(hl, hb + hc + g), top = Math.round(t.h - M - Hg); // the headline zone takes whatever the panels leave
  const yL = top + (Hg - hl) / 2, yR = top + (Hg - (hb + hc + g)) / 2;
  return `<!doctype html><html><head><meta charset="utf-8"><style>${CSS(t, top, u, true)}
  .ring{box-shadow:${FRAME_SHADOW(u)}}</style></head><body>${head(u, h1, sub)}
  ${pane(L, x0, yL, wl)}${pane(B, x0 + wl + g, yR, wr)}${pane(Cc, x0 + wl + g, yR + hb + g, wr)}</body></html>`;
}

const manifest = [], captions = { en: {}, es: {} };
const rel = (f) => path.relative(outDir, f);
const add = (f, o) => manifest.push({ file: rel(f), ...o, bytes: fs.statSync(f).size, sha256: sha(f), source_commit: commit });
const dim = (f) => { const b = fs.readFileSync(f); return { w: b.readUInt32BE(16), h: b.readUInt32BE(20) }; };
const SIM_TOP_CROP = 110; // the simulator capture has an empty safe-area band above the app bar

for (const loc of ['en', 'es']) {
  for (const t of TARGETS) {
    let n = 0;
    for (const [id, kind, src] of PHONE[loc]) {
      n++;
      const imgPath = kind === 'sim' ? path.join(simDir, src) : path.join(rawDir, loc, t.raw, `${src}.png`);
      const im = dim(imgPath), cropTop = kind === 'sim' ? SIM_TOP_CROP : 0;
      const file = path.join(outDir, t.store, loc, t.key, `${String(n).padStart(2, '0')}-${id}.png`);
      await render(phoneHtml(t, id, loc, imgPath, im, cropTop), t.w, t.h, file);
      add(file, { store: t.store, locale: loc, kind: 'screenshot', size: `${t.w}x${t.h}`, caption: C[id][loc].join(' | '),
        capture: kind === 'sim' ? 'real native app on iOS simulator' : 'real app code, Flutter web review build',
        source_screenshot: kind === 'sim' ? `ios-sim-release-e2e run ${simRun}: ${src}` : `${loc}/${t.raw}/${src}.png (tool/appstore_screenshots review build)`, source_build: kind === 'sim' ? `main e34ebae app code (run ${simRun} on branch claude/dw-store-images, test-only screenshot additions)` : 'main e34ebae app code (web review build)' });
      captions[loc][id] = { headline: C[id][loc][0], subline: C[id][loc][1] };
    }
  }
  let n = 0;
  for (const [id, l, [b, c]] of IPAD[loc]) {
    n++;
    const t = { w: 2064, h: 2752 };
    const panels = [];
    for (const nm of [l, b, c]) { const f = path.join(rawDir, loc, 'ipad-13', `${nm}.png`); panels.push({ file: f, box: await bbox(f) }); }
    const file = path.join(outDir, 'app-store', loc, 'ipad-13', `${String(n).padStart(2, '0')}-${id}.png`);
    await render(ipadHtml(t, id, loc, panels), t.w, t.h, file);
    add(file, { store: 'app-store', locale: loc, kind: 'screenshot', size: '2064x2752', caption: C[id][loc].join(' | '), capture: 'real app code (iPad layout), Flutter web review build; panels cropped to their content',
      source_screenshot: [l, b, c].map((x) => `${loc}/ipad-13/${x}.png`).join(' + '), source_build: 'main e34ebae app code (web review build)' });
  }
}

// Google Play feature graphic 1024x500 and icon 512x512.
const FG = { en: ['Just talk. Your coach talks back.', 'Hands-free AI dating coaches, in English and Spanish'], es: ['Habla. Tu coach te responde.', 'Coaches de citas con IA, manos libres, en español e inglés'] };
for (const loc of ['en', 'es']) {
  const pos = [[0, 20], [205, 0], [0, 215], [205, 235]];
  const av = ['ava', 'ethan', 'sofia', 'diego'].map((c, i) => `<img src="data:image/jpeg;base64,${b64(path.join(repo, 'assets/coaches', c + '-avatar.jpg'))}" style="width:190px;height:190px;border-radius:50%;object-fit:cover;box-shadow:0 0 0 5px #FF6AAE,0 10px 30px rgba(20,0,50,.55);position:absolute;left:${pos[i][0]}px;top:${pos[i][1]}px">`).join('');
  const bars = [14, 30, 52, 26, 44, 18, 34].map((h) => `<i style="display:inline-block;width:8px;height:${h}px;border-radius:4px;background:#fff;margin-right:6px;vertical-align:middle"></i>`).join('');
  const page = `<!doctype html><html><head><meta charset="utf-8"><style>${FONTS}html,body{margin:0;width:1024px;height:500px;overflow:hidden}
  body{background:radial-gradient(60% 90% at 85% 40%,rgba(255,120,190,.35),rgba(255,120,190,0)),linear-gradient(120deg,#3A1A7A 0%,#6A2A9A 50%,#D0428F 100%);color:#fff;font-family:Inter,sans-serif;position:relative}
  .t{position:absolute;left:56px;top:78px;width:520px}.brand{display:inline-block;font:700 17px Inter;letter-spacing:5px;background:linear-gradient(90deg,#FF4D9A,#8E4DFF);padding:7px 18px;border-radius:99px;margin-bottom:20px}
  h1{margin:0;font:500 66px/1.04 Newsreader,serif;text-shadow:0 2px 16px rgba(30,0,70,.45)}.s{font:600 24px/1.3 Inter;color:#FFEAF6;margin-top:18px}.w{margin-top:16px}
  .a{position:absolute;left:610px;top:20px;width:400px;height:460px}</style></head>
  <body><div class="t"><div class="brand">DATEWISE AI</div><h1>${FG[loc][0]}</h1><div class="s">${FG[loc][1]}</div></div><div class="a">${av}</div></body></html>`;
  const file = path.join(outDir, 'google-play', loc, 'feature-graphic-1024x500.png');
  await render(page, 1024, 500, file);
  add(file, { store: 'google-play', locale: loc, kind: 'feature-graphic', size: '1024x500', caption: FG[loc].join(' | '), capture: 'composed from app portraits', source_screenshot: 'assets/coaches/*-avatar.jpg', source_build: 'main e34ebae assets' });
  captions[loc]['feature-graphic'] = { headline: FG[loc][0], subline: FG[loc][1] };
}
const icon = path.join(outDir, 'google-play', 'icon-512x512.png');
fs.copyFileSync(path.join(repo, 'assets/icon/app_icon.png'), icon);
add(icon, { store: 'google-play', locale: 'all', kind: 'icon', size: '512x512', caption: '(existing app icon, unchanged)', capture: 'app asset', source_screenshot: 'assets/icon/app_icon.png', source_build: 'main e34ebae assets' });

// Previews and contact sheet.
for (const m of manifest) {
  const src = path.join(outDir, m.file);
  const [w, h] = m.size.split('x').map(Number);
  const pw = w > h ? 420 : 240, ph = Math.round(pw * h / w);
  const f = path.join(outDir, 'previews', m.file.replace(/\.png$/, '.jpg'));
  let q = 55;
  await render(`<body style="margin:0"><img src="data:image/png;base64,${b64(src)}" style="width:${pw}px;height:${ph}px;display:block">`, pw, ph, f, 'jpeg', q);
  m.preview = rel(f); m.preview_bytes = fs.statSync(f).size;
}
const cell = (m, wd) => `<figure style="margin:0;width:${wd}px"><img src="data:image/png;base64,${b64(path.join(outDir, m.file))}" style="width:${wd}px;display:block;border-radius:8px"><figcaption style="font:11px Inter;color:#eee;margin-top:3px">${m.file.split('/').slice(1).join('/')}</figcaption></figure>`;
const row = (title, items, wd = 170) => `<h2 style="font:600 15px Inter;color:#FFB3D9;margin:16px 0 6px">${title}</h2><div style="display:flex;gap:10px;align-items:flex-start;flex-wrap:wrap">${items.map((m) => cell(m, wd)).join('')}</div>`;
const sel = (loc, store, key) => manifest.filter((m) => m.locale === loc && m.store === store && m.file.includes(`/${key}/`));
const sheet = `<body style="margin:0;padding:18px;background:#1b0f2e;width:1300px"><h1 style="font:600 20px Inter;color:#fff;margin:0">DateWise store images v2 - contact sheet</h1>
 ${row('App Store iPhone 6.9in - EN', sel('en', 'app-store', 'iphone-6.9'), 170)}${row('App Store iPhone 6.9in - ES', sel('es', 'app-store', 'iphone-6.9'), 170)}
 ${row('App Store iPad 13in - EN', sel('en', 'app-store', 'ipad-13'), 300)}${row('App Store iPad 13in - ES', sel('es', 'app-store', 'ipad-13'), 300)}
 ${row('Google Play phone - EN', sel('en', 'google-play', 'phone-1080x1920'), 140)}${row('Google Play phone - ES', sel('es', 'google-play', 'phone-1080x1920'), 140)}
 ${row('Feature graphics and icon (iPhone 6.5in set mirrors 6.9in)', manifest.filter((m) => m.kind !== 'screenshot'), 300)}</body>`;
const ctx = await browser.newContext({ viewport: { width: 1340, height: 800 } });
const p = await ctx.newPage(); await p.setContent(sheet); await p.evaluate(() => document.fonts.ready);
await p.screenshot({ path: path.join(outDir, 'contact-sheet.jpg'), type: 'jpeg', quality: 78, fullPage: true });
await browser.close();
const counts = {};
for (const m of manifest) { const k = `${m.store}/${m.locale}/${m.file.split('/')[2] ?? ''}`.replace(/\/[^/]*\.png$/, ''); const kk = m.kind === 'screenshot' ? `${m.store} ${m.locale} ${m.file.split('/')[2]}` : `${m.store} ${m.kind} ${m.locale}`; counts[kk] = (counts[kk] || 0) + 1; }
fs.writeFileSync(path.join(outDir, 'manifest.json'), JSON.stringify({ app: 'DateWise AI', version: 2, generated: new Date().toISOString(), source_commit: commit, sim_run: simRun, counts, images: manifest }, null, 2));
fs.writeFileSync(path.join(outDir, 'captions.json'), JSON.stringify(captions, null, 2));
console.log(manifest.length, 'images', counts);
