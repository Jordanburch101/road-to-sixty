// Copies lua/ into the PaintedMap folder of each addon that draws on the
// painted map: the game loads files only from inside an addon's own folder,
// so they can't share one. The copies are committed, so a checkout works in
// the game as it is.
//
//   bun run sync               from the repo root, after a change in lua/
//   bun sync.ts --check        fails if a copy isn't as its source (the tests)
import { mkdir, rm } from "node:fs/promises";

const LUA = `${import.meta.dir}/lua`, APPS = `${import.meta.dir}/../../apps`;
const ADDONS = ["addon/RoadToSixty", "smooth-map/SmoothMap"];
const checking = process.argv.includes("--check");

const list = async (folder: string) => (await Array.fromAsync(new Bun.Glob("*").scan(folder)).catch(() => [])).sort();
// (without regard to line endings, which git sets by the computer)
const read = async (path: string) => (await Bun.file(path).text().catch(() => "")).replaceAll("\r\n", "\n");

const files = await list(LUA);
let unlike = 0;
for (const addon of ADDONS) {
  const folder = `${APPS}/${addon}/PaintedMap`;
  await mkdir(folder, { recursive: true });
  for (const file of new Set([...files, ...(await list(folder))])) {
    const wanted = files.includes(file);
    if (wanted && (await read(`${LUA}/${file}`)) === (await read(`${folder}/${file}`))) continue;
    unlike++;
    if (checking) console.log(`${addon}/PaintedMap/${file} is not as packages/painted-map/lua has it`);
    else if (wanted) await Bun.write(`${folder}/${file}`, Bun.file(`${LUA}/${file}`));
    else await rm(`${folder}/${file}`);
  }
}
if (!checking) console.log(unlike ? `${unlike} files copied or removed` : "The addons have it already");
else if (unlike) {
  console.log("Change packages/painted-map/lua, not a copy, then: bun run sync");
  process.exit(1);
}
