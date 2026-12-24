// Draws the waves a boat makes, as the website's sea has them (stirred in apps/web/scripts/relief/seaflow.js), for the
// addon, which has no shaders: a wake keeps its shape as its boat goes on, so one picture for each heading is all of it,
// and a second with other foam lets it stir, one passing into the other. Run from the repo's root folder:
//
//   node apps/smooth-map-assets/scripts/fleet_wake.mjs <apps/web/public/map> <chrome-headless-shell.exe>
//
// It writes build/fleet/wake<1, 2>_<heading>.raw, 512 pixels and WIDE yards each way with the boat in the middle: red,
// green, blue (times the cover) and cover, from the bottom up. living.py's fleet step packs them.
import { mkdirSync, readFile, readFileSync, writeFileSync } from "node:fs";
import http from "node:http";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const [, , root, browserAt] = process.argv, SIDE = 512, WIDE = 400;
const HERE = fileURLToPath(new URL(".", import.meta.url)), OUT = join(HERE, "../build/fleet");
mkdirSync(OUT, { recursive: true });
// (none of the sea's own waves, which are the addon's already)
const still = "vec4 sum = a * w.x + b * w.y + c * w.z + d * w.w;";
const sea = readFileSync(join(HERE, "../../web/scripts/relief/seaflow.js"), "utf8");
if (!sea.includes(still) || !sea.includes("void stirred")) throw new Error("seaflow.js is not as this knows it");

const server = http.createServer((ask, answer) => {
  const path = decodeURIComponent(ask.url.split("?")[0]);
  if (path === "/") return answer.setHeader("content-type", "text/html"), answer.end("<body>");
  if (path.endsWith(".js")) answer.setHeader("content-type", "text/javascript");
  if (path.endsWith("/seaflow.js")) return answer.end(sea.replace(still, "vec4 sum = vec4(0.);"));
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
const draw = (picture, turn) => page.evaluate(async ({ picture, turn, SIDE, WIDE }) => {
  const x = [23400, 23700][picture], y = 15100, scale = (SIDE / WIDE) * (1600 / 3 / 512), a = (turn / 32) * 2 * Math.PI;       // (open sea, deep everywhere)
  sea.boats = [{ x, y, on: [Math.cos(a), -Math.sin(a)], size: 1, going: 1, bend: 0, come: 400 }];
  const gl = sea.canvas.getContext("webgl2"), out = new Uint8Array(SIDE * SIDE * 4);
  // (until the tiles have come)
  for (let i = 0; i < (turn === 0 ? 40 : 1); i++) {
    if (i > 0) await new Promise((done) => setTimeout(done, 100));
    sea.draw(x, y, scale, SIDE, SIDE, 100, 0);
  }
  gl.readPixels(0, 0, SIDE, SIDE, gl.RGBA, gl.UNSIGNED_BYTE, out);
  let text = "";
  for (let i = 0; i < out.length; i += 32768) text += String.fromCharCode(...out.subarray(i, i + 32768));
  return btoa(text);
}, { picture, turn, SIDE, WIDE });
for (const picture of [0, 1]) for (let turn = 0; turn < 32; turn++) writeFileSync(join(OUT, `wake${picture + 1}_${turn}.raw`), Buffer.from(await draw(picture, turn), "base64"));
await browser.close();
server.close();
console.log("64 pictures");
