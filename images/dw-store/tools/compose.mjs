// Composes the DateWise store promotional images from REAL screenshots of the app.
// Input : raw screens captured by tool/appstore_screenshots (Flutter web review build, offline demo coach).
// Output: framed PNGs (+ manifest.json, captions.json, JPEG previews, contact sheet) under images/dw-store/.
// Usage : node compose.mjs <rawDir> <outDir> <sourceCommit> <sourceBuild>
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
const { chromium } = (await import(process.env.PLAYWRIGHT_MODULE || 'playwright')).default;
const [, , rawDir, outDir, commit, build] = process.argv;
const repo = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../../..');
const font = (f) => `data:font/ttf;base64,${fs.readFileSync(path.join(repo, 'assets/fonts', f)).toString('base64')}`;
const FONTS = `@font-face{font-family:Newsreader;src:url(${font('Newsreader-Medium.ttf')});font-weight:500}
@font-face{font-family:Newsreader;font-style:italic;src:url(${font('Newsreader-Italic.ttf')})}
@font-face{font-family:Inter;src:url(${font('Inter-Medium.ttf')});font-weight:500}
@font-face{font-family:Inter;src:url(${font('Inter-SemiBold.ttf')});font-weight:600}`;
const b64 = (f) => fs.readFileSync(f).toString('base64');

// Captions: written for owner approval. Only features verified in the app (see README).
const SHOTS = [
  { id: 'voice', sim: true, en: ['Just talk with your coach', 'Hands-free voice conversations with your coach, in English and Spanish.'],
    es: ['Habla con tu coach', 'Conversaciones por voz, manos libres, con tu coach en español e inglés.'] },
  { id: 'coaches', raw: '01-coaches', en: ['Choose your AI dating coach', 'Four coaches: Ava, Ethan, Sofía and Diego. English and Spanish.'],
    es: ['Elige tu coach de citas con IA', 'Cuatro coaches: Ava, Ethan, Sofía y Diego. En inglés y en español.'] },
  { id: 'chat', raw: '03-chat', en: ['Know what to say next', 'Get message ideas from your coach and copy the one you like.'],
    es: ['Sabrás qué escribir', 'Ideas para tus primeros mensajes, con una coach que te escucha.'] },
  { id: 'plan', raw: '02-home', en: ['A simple plan for your week', 'Practice a conversation, improve your profile, prepare for a date.'],
    es: ['Un plan sencillo para tu semana', 'Practica una conversación, mejora tu perfil, prepara una cita.'] },
  { id: 'progress', raw: '06-progress', en: ['See your progress', 'Counted on your device from what you actually did.'],
    es: ['Mira tu progreso', 'Calculado en tu dispositivo a partir de lo que realmente hiciste.'] },
  { id: 'privacy', raw: '05-privacy', en: ['Your data, your controls', 'Coach memory is off unless you turn it on.'],
    es: ['Tus datos, tu control', 'La memoria del coach está apagada salvo que la actives.'] },
];
const TARGETS = [ // store, folder, canvas, raw size folder, header fraction
  { store: 'app-store', key: 'iphone-6.9', w: 1320, h: 2868, raw: '6.9', head: 0.2 },
  { store: 'app-store', key: 'iphone-6.5', w: 1284, h: 2778, raw: '6.5', head: 0.2 },
  { store: 'app-store', key: 'ipad-13', w: 2064, h: 2752, raw: 'ipad-13', head: 0.2 },
  { store: 'google-play', key: 'phone-1080x1920', w: 1080, h: 1920, raw: '6.9', head: 0.23 },
];

function html(t, shot, loc, pngPath) {
  const [h1, sub] = shot[loc];
  const im = shot.sim ? { w: 1206, h: 2622 } : (t.raw === 'ipad-13') ? { w: 2064, h: 2752 } : (t.raw === '6.5' ? { w: 1284, h: 2778 } : { w: 1320, h: 2868 });
  const top = Math.round(t.h * t.head), bottom = Math.round(t.h * 0.03);
  let ch = t.h - top - bottom, cw = Math.round(ch * im.w / im.h);
  if (cw > t.w * 0.8) { cw = Math.round(t.w * 0.8); ch = Math.round(cw * im.h / im.w); }
  const u = t.w / 1320; // type scale
  const wide = t.raw === 'ipad-13';
  return `<!doctype html><html><head><meta charset="utf-8"><style>${FONTS}
  html,body{margin:0;width:${t.w}px;height:${t.h}px;overflow:hidden}
  body{background:radial-gradient(120% 70% at 50% 0%,#3a1d27 0%,#1d1015 55%,#120a0d 100%);color:#F7EFE7;font-family:Inter,sans-serif;position:relative}
  header{position:absolute;top:0;left:${60 * u}px;right:${60 * u}px;height:${top}px;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;gap:${16 * u}px}
  .brand{font:600 ${(wide ? 24 : 30) * u}px Inter;letter-spacing:${8 * u}px;color:#DDB67F}
  h1{margin:0;font:500 ${(wide ? 92 : 100) * u}px/1.08 Newsreader,serif;letter-spacing:-1px;text-wrap:balance}
  .sub{font:500 ${(wide ? 40 : 42) * u}px/1.3 Inter;color:#C2B2A8;text-wrap:balance;max-width:${t.w * 0.86}px}
  .card{position:absolute;left:${(t.w - cw) / 2}px;top:${top}px;width:${cw}px;height:${ch}px;border-radius:${Math.round(cw * 0.075)}px;overflow:hidden;
   box-shadow:0 0 0 ${4 * u}px rgba(221,182,127,.55),0 ${60 * u}px ${150 * u}px rgba(0,0,0,.55),0 0 ${200 * u}px rgba(196,88,122,.2)}
  .card img{width:100%;height:100%;display:block}
  </style></head><body><header><div class="brand">DATEWISE AI</div><h1>${h1}</h1><div class="sub">${sub}</div></header>
  <div class="card"><img src="data:image/png;base64,${b64(pngPath)}"></div></body></html>`;
}

const sha = (f) => crypto.createHash('sha256').update(fs.readFileSync(f)).digest('hex');
const manifest = [], captions = {};
const browser = await chromium.launch();
const rel = (f) => path.relative(outDir, f);
async function render(htmlStr, w, h, file, type = 'png', quality) {
  const ctx = await browser.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
  const p = await ctx.newPage();
  await p.setContent(htmlStr, { waitUntil: 'load' });
  await p.evaluate(() => document.fonts.ready);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  await p.screenshot({ path: file, type, quality });
  await ctx.close();
}
const add = (f, o) => { const st = fs.statSync(f); manifest.push({ file: rel(f), ...o, sha256: sha(f), bytes: st.size, source_commit: commit, source_build: build }); };

for (const loc of ['en', 'es']) for (const t of TARGETS) {
  let n = 0;
  for (const shot of SHOTS) {
    if (shot.sim && t.raw === 'ipad-13') continue; // phone capture only
    n++;
    const rawPath = shot.sim ? path.join(rawDir, 'voice', `${loc}.png`) : path.join(rawDir, loc, t.raw, `${shot.raw}.png`);
    const file = path.join(outDir, t.store, loc, t.key, `${String(n).padStart(2, '0')}-${shot.id}.png`);
    await render(html(t, shot, loc, rawPath), t.w, t.h, file);
    add(file, { store: t.store, locale: loc, kind: 'screenshot', size: `${t.w}x${t.h}`, caption: shot[loc][0] + ' | ' + shot[loc][1], source_screenshot: shot.sim ? `GitHub macOS iPhone simulator capture, ios-sim-release-e2e run 49408817837 on main e34ebae: voice-${loc === 'en' ? 'ava' : 'sofia'}-first-reply.png (1206x2622, real app screen in hands-free voice mode)` : `raw/${loc}/${t.raw}/${shot.raw}.png (Flutter web review build, real app screen)` });
    (captions[loc] ??= {})[shot.id] = { headline: shot[loc][0], subline: shot[loc][1] };
  }
}

// Google Play feature graphic 1024x500 (EN/ES) and icon 512x512.
const FG = { en: ['Your AI dating coach', 'Four coaches, in English and Spanish'], es: ['Tu coach de citas con IA', 'Cuatro coaches, en inglés y en español'] };
for (const loc of ['en', 'es']) {
  const av = ['ava', 'ethan', 'sofia', 'diego'].map((c, i) => `<img src="data:image/jpeg;base64,${b64(path.join(repo, 'assets/coaches', c + '-avatar.jpg'))}" style="width:190px;height:190px;border-radius:50%;object-fit:cover;box-shadow:0 0 0 3px rgba(221,182,127,.6),0 10px 30px rgba(0,0,0,.5);position:absolute;left:${[0, 215, 0, 215][i]}px;top:${[0, 40, 215, 255][i]}px">`).join('');
  const page = `<!doctype html><html><head><meta charset="utf-8"><style>${FONTS}html,body{margin:0;width:1024px;height:500px;overflow:hidden}
  body{background:radial-gradient(90% 120% at 20% 0%,#3a1d27 0%,#1d1015 60%,#120a0d 100%);color:#F7EFE7;font-family:Inter,sans-serif;position:relative}
  .t{position:absolute;left:64px;top:120px;width:480px}.brand{font:600 18px Inter;letter-spacing:6px;color:#DDB67F;margin-bottom:18px}
  h1{margin:0;font:500 62px/1.05 Newsreader,serif}.s{font:500 24px/1.3 Inter;color:#C2B2A8;margin-top:18px}.a{position:absolute;left:580px;top:30px;width:420px;height:440px}</style></head>
  <body><div class="t"><div class="brand">DATEWISE AI</div><h1>${FG[loc][0]}</h1><div class="s">${FG[loc][1]}</div></div><div class="a">${av}</div></body></html>`;
  const file = path.join(outDir, 'google-play', loc, 'feature-graphic-1024x500.png');
  await render(page, 1024, 500, file);
  add(file, { store: 'google-play', locale: loc, kind: 'feature-graphic', size: '1024x500', caption: FG[loc].join(' | '), source_screenshot: 'assets/coaches/*-avatar.jpg (app portraits)' });
}
const icon = path.join(outDir, 'google-play', 'icon-512x512.png');
fs.mkdirSync(path.dirname(icon), { recursive: true });
fs.copyFileSync(path.join(repo, 'assets/icon/app_icon.png'), icon);
add(icon, { store: 'google-play', locale: 'all', kind: 'icon', size: '512x512', caption: '(app icon)', source_screenshot: 'assets/icon/app_icon.png' });

// Previews (JPEG, small) and contact sheet.
for (const m of manifest) {
  const src = path.join(outDir, m.file);
  const [w, h] = m.size.split('x').map(Number);
  const pw = Math.min(w, h > w ? 300 : 480), ph = Math.round(pw * h / w);
  const f = path.join(outDir, 'previews', m.file.replace(/\.png$/, '.jpg'));
  await render(`<body style="margin:0"><img src="data:image/png;base64,${b64(src)}" style="width:${pw}px;height:${ph}px;display:block">`, pw, ph, f, 'jpeg', 55);
  m.preview = rel(f); m.preview_bytes = fs.statSync(f).size;
}
const grid = (locs, store, key) => manifest.filter((m) => locs.includes(m.locale) && m.store === store && (!key || m.file.includes(`/${key}/`)));
const cell = (m) => `<figure style="margin:0;width:180px"><img src="data:image/png;base64,${b64(path.join(outDir, m.file))}" style="width:180px;display:block;border-radius:8px"><figcaption style="font:11px Inter;color:#C2B2A8;margin-top:4px">${path.basename(m.file)}</figcaption></figure>`;
const row = (title, items) => `<h2 style="font:600 16px Inter;color:#DDB67F;margin:18px 0 8px">${title}</h2><div style="display:flex;gap:12px;align-items:flex-start;flex-wrap:wrap">${items.map(cell).join('')}</div>`;
const sheet = `<body style="margin:0;padding:20px;background:#120a0d;width:1160px">${FONTS.length ? '' : ''}
 <h1 style="font:600 22px Inter;color:#F7EFE7;margin:0">DateWise store images - contact sheet (iPhone 6.9in and Google Play phone, EN and ES, plus feature graphics)</h1>
 ${row('App Store iPhone 6.9in - English', grid(['en'], 'app-store', 'iphone-6.9'))}${row('App Store iPhone 6.9in - Spanish', grid(['es'], 'app-store', 'iphone-6.9'))}
 ${row('Google Play phone 1080x1920 - English', grid(['en'], 'google-play', 'phone-1080x1920'))}${row('Google Play phone 1080x1920 - Spanish', grid(['es'], 'google-play', 'phone-1080x1920'))}
 ${row('Feature graphics and icon', manifest.filter((m) => m.kind !== 'screenshot'))}</body>`;
const ctx = await browser.newContext({ viewport: { width: 1200, height: 800 } });
const p = await ctx.newPage(); await p.setContent(sheet); await p.evaluate(() => document.fonts.ready);
await p.screenshot({ path: path.join(outDir, 'contact-sheet.jpg'), type: 'jpeg', quality: 80, fullPage: true });
await browser.close();
fs.writeFileSync(path.join(outDir, 'manifest.json'), JSON.stringify({ app: 'DateWise AI', generated: new Date().toISOString(), source_commit: commit, source_build: build, images: manifest }, null, 2));
fs.writeFileSync(path.join(outDir, 'captions.json'), JSON.stringify(captions, null, 2));
console.log(manifest.length, 'images');
