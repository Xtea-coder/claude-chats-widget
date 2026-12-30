// Renders the demo film frame by frame. It is an animation drawn after the app's code, not a screen recording.
//
//   brew install node ffmpeg
//   cd Tools/demo && npm install && npx playwright install chromium
//   npm run film          build/demo/claude-chats-en.mp4 and -ru.mp4: 1920×1080, 60 fps, no sound
//   npm run gif           docs/demo-en.gif and docs/demo.gif: the part with the quick panel
//   npm run film -- ru    one language only; the same works for gif
//
// build.sh empties build/, so move the film somewhere else to keep it.
const { chromium } = require('playwright');
const { spawnSync } = require('child_process');
const fs = require('fs'), path = require('path');

const root = path.join(__dirname, '../..'), out = path.join(root, 'build/demo');
const gif = process.argv.includes('--gif'), WORKERS = 4;
const languages = ['en', 'ru'].filter((l, _, all) => process.argv.includes(l) || !all.some(x => process.argv.includes(x)));

async function frames(lang, folder, { from, to, fps, type }) {
  fs.rmSync(folder, { recursive: true, force: true });
  fs.mkdirSync(folder, { recursive: true });
  await Promise.all(Array.from({ length: WORKERS }, async (_, worker) => {
    const browser = await chromium.launch({ args: ['--font-render-hinting=none'] });
    const page = await browser.newPage({ viewport: { width: 1920, height: 1080 } });
    let failure;
    page.on('pageerror', error => { failure = error; });
    page.on('requestfailed', request => { failure = new Error(`not loaded: ${request.url()}. Did you run npm install?`); });
    await page.goto(`file://${__dirname}/demo.html?lang=${lang}`);
    // The squares count the steps of the whole film, so they say nothing in a part of it.
    if (gif) await page.addStyleTag({ content: '#plan { display: none !important }' });
    const total = await page.evaluate(async () => {
      for (const t of [4, 16, 20]) { seek(t); await document.fonts.ready; } // Every font is used by one of these moments.
      await new Promise(done => setTimeout(done, 300));
      return TOTAL;
    });
    const count = Math.round(((to ?? total) - from) * fps);
    for (let i = worker; i < count; i += WORKERS) {
      if (failure) throw failure;
      await page.evaluate(t => seek(t), from + i / fps);
      await page.screenshot({ path: `${folder}/${String(i).padStart(5, '0')}.${type}`, type, ...(type === 'jpeg' && { quality: 98 }) });
    }
    if (failure) throw failure;
    await browser.close();
  }));
}

function ffmpeg(...args) {
  const run = spawnSync('ffmpeg', ['-y', '-loglevel', 'error', ...args.map(String)], { stdio: 'inherit' });
  if (run.error || run.status) throw run.error ?? new Error('ffmpeg failed');
}

(async () => {
  for (const lang of languages) {
    const folder = `${out}/${gif ? 'gif' : 'film'}-${lang}`;
    if (gif) {
      const file = path.join(root, 'docs', lang === 'en' ? 'demo-en.gif' : 'demo.gif');
      await frames(lang, folder, { from: 3.1, to: 12.75, fps: 15, type: 'png' });
      ffmpeg('-framerate', 15, '-i', `${folder}/%05d.png`,
        '-vf', 'scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle',
        '-loop', 0, '-final_delay', 140, file);
      console.log(file);
    } else {
      const file = `${out}/claude-chats-${lang}.mp4`;
      await frames(lang, folder, { from: 0, fps: 60, type: 'jpeg' });
      ffmpeg('-framerate', 60, '-i', `${folder}/%05d.jpeg`, '-c:v', 'libx264', '-preset', 'slow', '-crf', 17,
        '-vf', 'scale=in_color_matrix=bt601:in_range=pc:out_color_matrix=bt709:out_range=tv:flags=accurate_rnd+full_chroma_int,format=yuv420p',
        '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-color_range', 'tv', '-movflags', '+faststart', file);
      console.log(file);
    }
    fs.rmSync(folder, { recursive: true, force: true });
  }
})().catch(error => { console.error(error); process.exit(1); });
