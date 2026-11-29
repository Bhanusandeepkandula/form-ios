// Contact sheet: every food and logging SVG at 44 pt and 132 pt, on white and on cobalt.
// Run: NODE_PATH=$(npm root -g) node design/illustrations/food/contact.js [out.png] [name ...]
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const root = path.resolve(__dirname, '..');
const out = process.argv[2] || path.join(root, 'food-contact-sheet.png');
const only = process.argv.slice(3);
const files = ['food', 'logging'].flatMap((g) =>
  fs.readdirSync(path.join(root, g)).filter((f) => f.endsWith('.svg')).sort()
    .map((f) => ({ name: `${g === 'food' ? 'Food' : 'Logging'}/${f.slice(0, -4)}`, svg: fs.readFileSync(path.join(root, g, f), 'utf8') })))
  .filter((f) => !only.length || only.some((o) => f.name.endsWith('/' + o)));

const cell = (f, bg, ink) => `<div class="c" style="background:${bg};color:${ink}">
  <div class="big">${f.svg}</div><div class="small">${f.svg}</div><div class="n">${f.name}</div></div>`;
const html = `<html><body style="margin:0;font:12px -apple-system,Helvetica;background:#ECEAE4">
<style>.g{display:grid;grid-template-columns:repeat(6,200px);gap:8px;padding:12px}
.c{border-radius:20px;padding:10px;display:grid;grid-template-columns:132px 44px;gap:8px;align-items:end}
.big svg{width:132px;height:132px;display:block}.small svg{width:44px;height:44px;display:block}
.n{grid-column:1/3;opacity:.7}</style>
<div class="g">${files.map((f) => cell(f, '#FFFFFF', '#0B0A1F')).join('')}</div>
<div class="g">${files.map((f) => cell(f, '#3124F6', '#FFFFFF')).join('')}</div></body></html>`;

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1280, height: 800 }, deviceScaleFactor: 2 });
  await page.setContent(html);
  await page.screenshot({ path: out, fullPage: true });
  await browser.close();
  console.log(out, files.length);
})();
