// Puts the map's art in the timeline's public bucket, for a live site to load:
//   bun scripts/map-upload.ts <folder in the bucket, such as art-1>        lists what would go
//   bun scripts/map-upload.ts <folder> --upload                            sends it
//   bun scripts/map-upload.ts <folder> --only relief-live/fleet [--upload]   only what is new there, into a folder in use: never what
//                                                                          a page has loaded before, as browsers keep that
// Then build the site with PUBLIC_MAP_ART=https://map.roadtosixty.online/<folder>.
// New art goes in a new folder: browsers keep a folder's for a month, and a
// page open meanwhile keeps a whole set. It sends through wrangler, signed in
// with `bunx wrangler login` (a CLOUDFLARE_API_TOKEN in the environment goes
// first, and needs R2).
//
// Only the art and its lists are named here: public/map/ also holds real
// players' journeys, which must never be sent. One of those is among the art:
// PRIVATE, the fog of war's files, made from what one journey explored and when.
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { Glob } from "bun";

const BUCKET = "road-to-sixty-timeline";
// Wrangler stops at the first file that fails, and Cloudflare takes about four a second, so a few at a time.
const BATCH = 200;
const PRIVATE = "relief-live/explore/";
// The list last, as the page starts from it.
const ART = [
  { type: "image/webp", what: ["relief-heights.webp", "relief-live/**/*.webp", "game/*.webp"] },
  { type: "image/jpeg", what: ["relief-live/**/*.jpg"] },
  { type: "text/javascript", what: ["relief-live/**/*.js"] },
  { type: "application/octet-stream", what: ["relief-tiles/**/*.bin", "relief-live/*.bin", "relief-live/flyers/*.bin"] },
  { type: "font/ttf", what: ["fonts/*.ttf"] },
  { type: "application/json", what: ["relief-live/**/*.json", "relief.json"] },
];

const args = Bun.argv.slice(2), folder = args[0], go = args.includes("--upload"), only = args.includes("--only") ? args[args.indexOf("--only") + 1] ?? "" : "";
const root = `${import.meta.dir}/../public/map`;
if (!folder || !/^art-[\w-]+$/.test(folder)) throw new Error("name the folder, such as art-1");
if (!only && args.includes("--only")) throw new Error("--only needs the part of public/map/ to send");
const parts = ART.map(({ type, what }) => ({
  type,
  files: what.flatMap((w) => {
    const found = [...new Glob(w).scanSync(root)].map((f) => f.replaceAll("\\", "/")).filter((f) => !f.startsWith(PRIVATE));
    if (found.length === 0) throw new Error(`no ${w} in public/map/: make the art first (relief/webworld.py, map-game.py)`);
    return found.filter((f) => f.startsWith(only));
  }),
}));
const all = parts.flatMap((p) => p.files), size = all.reduce((n, f) => n + Bun.file(`${root}/${f}`).size, 0);
console.log(`${all.length} files, ${(size / 1e6).toFixed(0)} MB, for ${BUCKET}/${folder}/`);
if (!go) {
  console.log("Nothing sent: add --upload to send them.");
  process.exit();
}
const dir = await mkdtemp(`${tmpdir()}/rts-art-`);
try {
  let done = 0;
  for (const { type, files } of parts) {
    for (let at = 0; at < files.length; at += BATCH) {
      const batch = files.slice(at, at + BATCH), list = `${dir}/list.json`;
      await Bun.write(list, JSON.stringify(batch.map((f) => ({ key: `${folder}/${f}`, file: `${root}/${f}` }))));
      for (let tries = 1; ; tries++) {
        const sent = Bun.spawnSync(
          ["bunx", "wrangler", "r2", "bulk", "put", BUCKET, "--filename", list, "--remote", "--content-type", type, "--cache-control", "public, max-age=2592000"],
          { stdout: "pipe", stderr: "pipe" },
        );
        if (sent.exitCode === 0) break;
        console.log(`Try ${tries} stopped: ${/Error: .*/.exec(sent.stderr.toString() + sent.stdout.toString())?.[0].slice(0, 200) ?? "no reason given"}`);
        if (tries === 6) throw new Error("wrangler keeps stopping; run it again later, sending a file twice does no harm");
        await Bun.sleep(tries * 20_000);
      }
      console.log(`${(done += batch.length)} of ${all.length}`);
    }
  }
} finally {
  await rm(dir, { recursive: true, force: true });
}
console.log("All there.");
