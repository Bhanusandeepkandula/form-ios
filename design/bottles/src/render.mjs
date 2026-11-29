// Renders every bottle style in headless Chromium and hands the pixels to post.py.
// Usage (from this folder): npm install && node render.mjs [style ...] && python3 post.py
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const here = path.dirname(fileURLToPath(import.meta.url));
const threeDir = path.join(here, 'node_modules/three/build');
const out = path.join(here, 'out');
fs.mkdirSync(out, { recursive: true });

// Hero canvas in points and the supersampling factor; see ../README.md.
export const CANVAS = { width: 660, height: 1320, margin: 24, ss: 2 };

const html = `<!doctype html><html><body style="margin:0;background:transparent">
<script type="importmap">{"imports":{"three":"/three/three.module.js"}}</script></body></html>`;
const server = http.createServer((req, res) => {
  const url = req.url.split('?')[0];
  let file = null;
  if (url === '/') { res.writeHead(200, { 'content-type': 'text/html' }); return res.end(html); }
  if (url.startsWith('/three/')) file = path.join(threeDir, url.slice(7));
  else if (url === '/scene.js') file = path.join(here, 'scene.js');
  if (!file || !fs.existsSync(file)) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'content-type': 'text/javascript' });
  fs.createReadStream(file).pipe(res);
});
await new Promise((r) => server.listen(0, r));
const base = `http://127.0.0.1:${server.address().port}/`;

const browser = await chromium.launch({ args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
const page = await browser.newPage();
page.on('console', (m) => console.log('[page]', m.text()));
page.on('pageerror', (e) => console.error('[page error]', e.message));
await page.goto(base);
const styles = process.argv.slice(2).length ? process.argv.slice(2)
  : await page.evaluate(async () => (await import('/scene.js')).STYLES);
const { width, height, margin, ss } = CANVAS;
const meta = fs.existsSync(path.join(out, 'meta.json')) ? JSON.parse(fs.readFileSync(path.join(out, 'meta.json'))) : {};
for (const style of styles) {
  const t = Date.now();
  const r = await page.evaluate(async ([style, o]) => (await import('/scene.js')).renderStyle(style, o),
    [style, { width: width * ss, height: height * ss, margin: margin * ss }]);
  fs.writeFileSync(path.join(out, `${style}-glass.rgba`), Buffer.from(r.glass, 'base64'));
  fs.writeFileSync(path.join(out, `${style}-mask.rgba`), Buffer.from(r.mask, 'base64'));
  meta[style] = { pxPerMm: r.scale / ss, bboxPt: r.bboxPx.map((v) => v / ss) };
  console.log(style, `${Date.now() - t} ms`);
}
fs.writeFileSync(path.join(out, 'meta.json'), JSON.stringify({ ...meta, canvas: CANVAS }, null, 2));
await browser.close();
server.close();
