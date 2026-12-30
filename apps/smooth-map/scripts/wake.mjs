// The wake of a boat as the website's sea stirs it (apps/web/scripts/relief/seaflow.js), unrolled, for the addon to lay along
// the way the boat has come (SmoothMap/Wakes.lua). Run from the repo's root folder, then wake.py, which packs what this writes:
//
//   node apps/smooth-map/scripts/wake.mjs <apps/web/public/map> <chrome-headless-shell.exe> <folder for the pictures>
//
// FRAMES pictures, <n>.raw, each of a boat going to the right and STEP yards further on than the one before, the bow at the
// right edge: LONG yards behind it, WIDE across. The foam lies still in the water, and over PERIOD yards comes round again, so
// after the last comes the first. For that the foam's own sizes are nudged to parts of PERIOD. plain.raw is the sea without a boat.
import { mkdirSync, readFile, readFileSync, writeFileSync } from "node:fs";
import http from "node:http";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const [, , root, browserAt, out] = process.argv;
const PERIOD = 192, FRAMES = 32, STEP = PERIOD / FRAMES, LONG = 400, WIDE = 160, SCALE = 2;      // (SCALE: pixels a yard)
const YARD = 1600 / 3 / 512, COS = Math.cos((35 * Math.PI) / 180), W = LONG * SCALE, H = Math.round(WIDE * COS * SCALE);
mkdirSync(out, { recursive: true });
let sea = readFileSync(join(fileURLToPath(new URL(".", import.meta.url)), "../../web/scripts/relief/seaflow.js"), "utf8");
for (const [from, to] of [
  ["vec4 sum = a * w.x + b * w.y + c * w.z + d * w.w;", "vec4 sum = vec4(0.);"],        // (none of the sea's own waves, which are the addon's already)
  ["vec2(150., 26.)", "vec2(192., 26.)"],
  ["(at + rags * 14.) / 74.", "(at + rags * 14.) / 64."],
  ["(at.yx - rags * 10.) / 43.", "(at.yx - rags * 10.) / 48."],
]) {
  if (sea.split(from).length !== 2) throw new Error(`seaflow.js is not as this knows it: ${from}`);
  sea = sea.replace(from, to);
}
const server = http.createServer((ask, answer) => {
  const path = decodeURIComponent(ask.url.split("?")[0]);
  if (path === "/") return answer.setHeader("content-type", "text/html"), answer.end("<body>");
  if (path.endsWith(".js")) answer.setHeader("content-type", "text/javascript");
  if (path.endsWith("/seaflow.js")) return answer.end(sea);
  readFile(join(root, path), (error, data) => {
    if (error) answer.statusCode = 404;
    answer.end(data);
  });
}).listen(0);
const browser = await chromium.launch({ executablePath: browserAt, args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
const page = await browser.newPage();
await page.goto(`http://localhost:${server.address().port}/`);
for (const url of ["water/water.js", "whirl/whirl.js", "water/seaflow.js"]) await page.addScriptTag({ url: `/relief-live/${url}` });
await page.evaluate(() => {
  Object.assign(SEAFLOW_LOOK, { glints: 0, surf: 0 });
  window.sea = seaFlow({ ...RELIEF_WATER, glow: null }, "/relief-live/water/", () => {});
});
const draw = (n) => page.evaluate(async ({ n, W, H, SCALE, YARD, STEP, LONG, PERIOD }) => {
  // (open sea, deep everywhere. The bow is 42 yards before the boat's middle, and the view's right edge there)
  const x = 23400 + (Math.max(n, 0) * STEP) / YARD, y = 15100, mid = x + (42 - LONG / 2) / YARD;
  sea.boats = n < 0 ? [] : [{ x, y, on: [1, 0], size: 1, going: 1, bend: 0, come: PERIOD * 4 + n * STEP }];
  const gl = sea.canvas.getContext("webgl2"), out = new Uint8Array(W * H * 4);
  for (let i = 0; i < (n <= 0 ? 40 : 1); i++) {        // (until the tiles have come)
    if (i > 0) await new Promise((done) => setTimeout(done, 60));
    sea.draw(mid, y, SCALE * YARD, W, H, 100, 0);
  }
  gl.readPixels(0, 0, W, H, gl.RGBA, gl.UNSIGNED_BYTE, out);
  let text = "";
  for (let i = 0; i < out.length; i += 32768) text += String.fromCharCode(...out.subarray(i, i + 32768));
  return btoa(text);
}, { n, W, H, SCALE, YARD, STEP, LONG, PERIOD });
writeFileSync(join(out, "plain.raw"), Buffer.from(await draw(-1), "base64"));
for (let n = 0; n < FRAMES; n++) writeFileSync(join(out, `${n}.raw`), Buffer.from(await draw(n), "base64"));
await browser.close();
server.close();
console.log(`${FRAMES} pictures, ${W} by ${H}`);
