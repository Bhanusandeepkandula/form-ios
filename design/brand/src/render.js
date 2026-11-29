// Renders SVG/HTML files to PNG with Chromium. Usage: node render.js jobs.json
// jobs: [{ "src": "file.svg|file.html", "out": "file.png", "w": 1024, "h": 1024, "transparent": true, "scale": 1 }] (w/h in CSS px)
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
(async () => {
  const jobs = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
  const browser = await chromium.launch();
  const pages = {};
  for (const j of jobs) {
    const dsf = j.scale || 1;
    const page = pages[dsf] || (pages[dsf] = await browser.newPage({ deviceScaleFactor: dsf }));
    await page.setViewportSize({ width: j.w, height: j.h || j.w });
    const src = path.resolve(j.src);
    await page.goto('file://' + src);
    await page.waitForTimeout(src.endsWith('.html') ? 300 : 30);
    await page.screenshot({ path: j.out, omitBackground: !!j.transparent, clip: { x: 0, y: 0, width: j.w, height: j.h || j.w } });
  }
  await browser.close();
})();
