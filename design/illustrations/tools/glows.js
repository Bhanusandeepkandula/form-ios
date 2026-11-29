// Renders each glow recipe on each white-text canvas (390x420 hero) and a preview sheet.
// usage: node glows.js <outdir> <preview.png>
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const out = process.argv[2], sheet = process.argv[3], K = parseFloat(process.argv[4] || "1");
// x,y are unit points; r is a fraction of width; blur in pt
const R = {
  streakWarm: [['#FF6A2B', .40, 0.05, 0.12, .60, 50], ['#EEFF3A', .22, 0.92, 0.02, .45, 40]],
  coolMorning: [['#7DE3FF', .34, 0.88, 0.0, .65, 50], ['#FFFFFF', .16, 0.12, 0.08, .45, 40]],
  sunset: [['#FF6A2B', .40, 0.0, 1.0, .65, 50], ['#FF5FA2', .36, 1.0, 0.08, .55, 50]],
  mint: [['#3DDC97', .42, 1.0, 0.92, .65, 50], ['#7DE3FF', .30, 0.08, 0.08, .5, 40]],
  berry: [['#FF5FA2', .36, 0.08, 0.04, .6, 50], ['#C7B8FF', .30, 0.92, 0.88, .55, 50]],
};
const canv = { cobalt: '#3124F6', berry: '#C2106A', midnight: '#111114', night: '#100C52', ember: '#FF5A1F', jade: '#16C47F', daylight: '#EEF3FF' };
const rgba = (h, a) => `rgba(${parseInt(h.slice(1, 3), 16)},${parseInt(h.slice(3, 5), 16)},${parseInt(h.slice(5, 7), 16)},${a})`;
const W = 390, H = 420;
const layer = ([c, a, x, y, r, b]) => `<div style="position:absolute;inset:-80px;filter:blur(${b}px);background:radial-gradient(circle ${r * W}px at ${x * W + 80}px ${y * H + 80}px, ${rgba(c, Math.min(1, a * K))}, ${rgba(c, 0)})"></div>`;
const box = (name, bg, label) => `<div style="position:relative;width:${W}px;height:${H}px;background:${bg};overflow:hidden;border-radius:${label ? 28 : 0}px">${R[name].map(layer).join('')}${label ? `<div style="position:absolute;left:20px;bottom:18px;font:700 22px sans-serif;color:${['ember', 'jade', 'daylight'].includes(label) ? '#0B0A1F' : '#fff'}">${name} · ${label}</div>` : ''}</div>`;
(async () => {
  fs.mkdirSync(out, { recursive: true });
  const b = await chromium.launch(); const p = await b.newPage();
  await p.setViewportSize({ width: W, height: H });
  for (const n of Object.keys(R)) for (const c of Object.keys(canv)) {
    await p.setContent(`<html><body style="margin:0">${box(n, canv[c])}</body></html>`);
    await p.screenshot({ path: path.join(out, `${n}-${c}.png`) });
  }
  await p.setViewportSize({ width: 5 * (W + 16) + 16, height: 400 });
  const rows = ['cobalt', 'berry', 'midnight', 'jade'].map(c => `<div style="display:flex;gap:16px;margin-bottom:16px">${Object.keys(R).map(n => box(n, canv[c], c)).join('')}</div>`).join('');
  await p.setContent(`<html><body style="margin:0;padding:16px;background:#F6F4EE">${rows}</body></html>`);
  await p.screenshot({ path: sheet, fullPage: true });
  await b.close();
})();
