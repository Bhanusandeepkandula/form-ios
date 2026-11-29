// usage: node render.js <worktree>
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const root = process.argv[2];
const objSrc = path.join(root, 'design/illustrations/objects');
const artSrc = path.join(root, 'design/illustrations/articles');
const cat = path.join(root, 'ios/FORM/Resources/Assets.xcassets');
const BASE = 120; // pt

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const objects = fs.readdirSync(objSrc).filter(f => f.endsWith('.svg')).map(f => f.replace('.svg', ''));
  for (const name of objects) {
    const svg = fs.readFileSync(path.join(objSrc, name + '.svg'), 'utf8');
    const dir = path.join(cat, 'Objects', name + '.imageset');
    fs.mkdirSync(dir, { recursive: true });
    for (const s of [2, 3]) {
      const px = BASE * s;
      await page.setViewportSize({ width: px, height: px });
      await page.setContent(`<html><body style="margin:0;background:transparent">${svg.replace('width="512" height="512"', `width="${px}" height="${px}"`)}</body></html>`);
      await page.screenshot({ path: path.join(dir, `${name}@${s}x.png`), omitBackground: true, clip: { x: 0, y: 0, width: px, height: px } });
    }
    fs.writeFileSync(path.join(dir, 'Contents.json'), JSON.stringify({
      images: [
        { idiom: 'universal', scale: '1x' },
        { filename: `${name}@2x.png`, idiom: 'universal', scale: '2x' },
        { filename: `${name}@3x.png`, idiom: 'universal', scale: '3x' }],
      info: { author: 'xcode', version: 1 }
    }, null, 2) + '\n');
  }
  // objects contact sheet: on white, yellow pastel, cobalt
  const cell = (n, bg) => `<div style="background:${bg};border-radius:28px;padding:12px;text-align:center"><img src="data:image/svg+xml;base64,${Buffer.from(fs.readFileSync(path.join(objSrc, n + '.svg'))).toString('base64')}" width="180" height="180"><div style="font:600 14px sans-serif;color:${bg === '#3124F6' ? '#fff' : '#0B0A1F'}">${n}</div></div>`;
  const rows = ['#FFFFFF', '#FFF59A', '#3124F6'].map(bg => `<div style="display:grid;grid-template-columns:repeat(8,1fr);gap:12px;margin-bottom:12px">${objects.map(n => cell(n, bg)).join('')}</div>`).join('');
  await page.setViewportSize({ width: 1700, height: 800 });
  await page.setContent(`<html><body style="margin:0;padding:16px;background:#F6F4EE">${rows}</body></html>`);
  await page.screenshot({ path: path.join(root, 'design/illustrations/objects-contact-sheet.png'), fullPage: true });

  // articles contact sheet: each on a light card like the references, plus cobalt canvas
  const arts = fs.readdirSync(artSrc).filter(f => f.endsWith('.svg')).map(f => f.replace('.svg', ''));
  const card = n => `<div style="background:#E9EFF7;border-radius:40px;overflow:hidden;display:flex;flex-direction:column;height:520px"><div style="font:700 26px sans-serif;color:#0B0A1F;padding:28px 28px 0">${n}</div><div style="flex:1"></div><img style="display:block;width:100%" src="data:image/svg+xml;base64,${Buffer.from(fs.readFileSync(path.join(artSrc, n + '.svg'))).toString('base64')}"></div>`;
  await page.setViewportSize({ width: 2000, height: 1200 });
  await page.setContent(`<html><body style="margin:0;padding:32px;background:#3124F6"><div style="display:grid;grid-template-columns:repeat(5,1fr);gap:24px">${arts.map(card).join('')}</div></body></html>`);
  await page.screenshot({ path: path.join(root, 'design/illustrations/articles-contact-sheet.png'), fullPage: true });
  await browser.close();
  console.log('objects', objects.length, 'articles', arts.length);
})();
