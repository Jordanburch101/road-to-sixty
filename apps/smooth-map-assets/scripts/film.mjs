// Films the website's Maelstrom (apps/web/scripts/relief/whirl.js) for the addon, which has no shaders: living.py's whirl
// step makes its textures from this. Run from the repo's root folder, with a Chromium of Playwright's:
//
//   node apps/smooth-map-assets/scripts/film.mjs <apps/web/public/map> <chrome-headless-shell.exe> [near|far] [from] [to]
//
// It writes build/film/<near, far>/<n>.raw: the canvas's own bytes, red, green, blue (times the cover) and cover, from the
// bottom up. The processor draws it, not the graphics card: some 6 seconds a picture, so a quarter of an hour for all. Two
// or three parts can run at once.
import { mkdirSync, readFile, writeFileSync } from "node:fs";
import http from "node:http";
import { basename, join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const [, , root, browserAt, only, from = 0, to = 76] = process.argv;
const HERE = fileURLToPath(new URL(".", import.meta.url)), SITE = join(HERE, "../../web/scripts/relief"), OUT = join(HERE, "../build/film");
// (living.py's SHOTS: the funnel from near, and all of it with its storm)
const SHOTS = { near: { w: 2048, h: 1680, pp: 5070 / 2048 }, far: { w: 1024, h: 896, pp: 10400 / 1024 } };
const EYE = [29300, 15700], START = 1000, STEP = 8 / 64;

const server = http.createServer((ask, answer) => {
  const path = decodeURIComponent(ask.url.split("?")[0]);
  if (ask.method === "POST") {
    const parts = [];
    ask.on("data", (d) => parts.push(d));
    ask.on("end", () => (writeFileSync(join(OUT, `${path}.raw`), Buffer.concat(parts)), answer.end()));
    return;
  }
  if (path === "/") return answer.setHeader("content-type", "text/html"), answer.end("<body>");
  readFile(/\/(seaflow|whirl)\.js$/.test(path) ? join(SITE, basename(path)) : join(root, path), (error, data) => {
    if (error) answer.statusCode = 404;
    else if (path.endsWith(".js")) answer.setHeader("content-type", "text/javascript");
    answer.end(data);
  });
}).listen(0);
const browser = await chromium.launch({ executablePath: browserAt, args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
const page = await browser.newPage();
await page.goto(`http://localhost:${server.address().port}/`);
await page.emulateMedia({ reducedMotion: "reduce" });         // (no lightning: that is the addon's own)
for (const url of ["water/water.js", "whirl/whirl.js", "water/seaflow.js", "fog/isle.js"]) await page.addScriptTag({ url: `/relief-live/${url}` });
await page.evaluate(() => (window.film = seaFlow(RELIEF_WATER, "/relief-live/water/", () => {}, RELIEF_FOG, "/relief-live/", "/relief-live/whirl/")));

const draw = (shot, t, url) => page.evaluate(async ({ shot, eye, t, url }) => {
  Object.assign(SEAFLOW_LOOK, { waves: 0, glints: 0, surf: 0 });        // (the sea round it is the addon's)
  film.quality = 1;
  film.draw(...eye, 1 / shot.pp, shot.w, shot.h, t, 0);
  if (!url) return film.eddy.ready;
  const gl = film.canvas.getContext("webgl2"), pixels = new Uint8Array(shot.w * shot.h * 4);
  gl.readPixels(0, 0, shot.w, shot.h, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
  await fetch(url, { method: "POST", body: pixels });
}, { shot, eye: EYE, t, url });

for (const [name, shot] of Object.entries(SHOTS)) {
  if (only && only !== name) continue;
  mkdirSync(join(OUT, name), { recursive: true });
  while (!(await draw(shot, START))) await page.waitForTimeout(300);
  for (let i = 0; i < 10; i++) await draw(shot, START), await page.waitForTimeout(300);       // (its pictures come one by one)
  for (let n = Number(from); n < Number(to); n++) {
    await draw(shot, START + n * STEP, `/${name}/${n}`);
    if (n % 8 === 0) console.log(`${name}: ${n} of ${to}`);
  }
}
await browser.close();
server.close();
