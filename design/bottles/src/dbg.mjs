import fs from 'node:fs';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
import http from 'node:http'; import path from 'node:path';
const here = path.dirname(new URL(import.meta.url).pathname);
const server = http.createServer((req, res) => { const u=req.url; if(u==='/'){res.writeHead(200,{'content-type':'text/html'});return res.end('<script type="importmap">{"imports":{"three":"/three/three.module.js"}}</script>');}
 const f = u.startsWith('/three/')? path.join(here,'node_modules/three/build',u.slice(7)) : path.join(here,u.slice(1)); res.writeHead(200,{'content-type':'text/javascript'}); fs.createReadStream(f).pipe(res);});
await new Promise(r=>server.listen(0,r));
const b = await chromium.launch(); const p = await b.newPage(); p.on('pageerror',e=>console.log(e.message));
await p.goto(`http://127.0.0.1:${server.address().port}/`);
for (const only of [[0],[1],[2],[3],[4]]) {
 const r = await p.evaluate(async (only)=>{ const m = await import("/scene.js"); const o = m.renderStyle("squareBottle",{width:200,height:400,margin:4,only}); const s=atob(o.glass); const px=(x,y)=>[0,1,2,3].map(k=>s.charCodeAt((y*200+x)*4+k)); const col=[]; for(let y=0;y<16;y++) col.push(px(100,y).join(",")); return col; }, only);
 console.log(only, JSON.stringify(r));
}
await b.close(); server.close();
