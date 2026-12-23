import { expect, test } from "bun:test";
import { unpacked } from "./columns";
import { LAUNCH, PATCH, type Trail, timelineFiles } from "./timeline";
import { type Saved, decode } from "./crowd";
import type { World } from "./journey";
import { createPatches, type Line, PATCH_YARDS, patchBox } from "./patches";

const world: World = { size: 512, depth: 7, continents: { 0: { dx: 0, dy: 0 }, 1: { dx: 40, dy: 0 } }, ground: { sea: "", tiles: "", first: 0, side: 4, have: [], living: "" }, zones: [] };
// Winding walks on two continents and one the map doesn't have, through several patches.
const wind = (n: number, turn: number) => Array.from({ length: n }, (_, i) => `3,${Math.round(9 * Math.cos(i / turn))},${Math.round(9 * Math.sin(i / 7) + 4)}`).join(";");
const trail = (k: string, runs: number[]): Trail => ({ k, l: [[0, 9], [900, 10]], o: [[0, 9000]], p: runs.map((c, i) => ({ c, t: i * 4000, x: -300, y: 200, d: wind(900, 30 + i) })) });
const trails = [trail("MAGE", [0, 9, 1]), trail("ROGUE", [1, 0])];

async function loaded(x0: number, y0: number, x1: number, y1: number) {
  const files = timelineFiles(LAUNCH + 1e6);
  for (const t of trails) files.add(t);
  const { light, patches } = files.done(), saved = unpacked<Saved>(light), all = decode(world, saved), asked: string[] = [];
  const few = all.map((c) => c.t.length);
  await new Promise<void>((done) => {
    const p = createPatches(all, world, saved, [...patches.keys()], async (name) => (asked.push(name), JSON.parse(patches.get(name)!) as Line[]), done);
    p.look(x0, y0, x1, y1, 10);
    expect(asked).toEqual([]);          // far out, the light file does
    p.look(x0, y0, x1, y1, 500);
    p.look(x0, y0, x1, y1, 500);        // asked for once
  });
  return { all, few, asked, saved, names: [...patches.keys()] };
}

test("the light file and every patch make the whole trails again, point for point", async () => {
  expect(PATCH_YARDS).toBe(PATCH);
  const { all, few, asked, saved, names } = await loaded(-1e6, -1e6, 1e6, 1e6);
  expect(asked.sort()).toEqual(names.filter((n) => !n.startsWith("9_")).sort());
  const whole = decode(world, { ...saved, steps: undefined, characters: trails });
  all.forEach((c, n) => {
    expect(c.t.length).toBeGreaterThan(few[n]! * 2);
    for (const key of ["t", "x", "y", "starts", "bands", "boxes"] as const) expect([...c[key]]).toEqual([...whole[n]![key]]);
  });
});

test("only the patches in view are loaded", async () => {
  const [x0, y0, x1, y1] = patchBox(world, "0_-1_0")!;
  const { asked } = await loaded(x0 + 0.1, y0 + 0.1, x1 - 0.1, y1 - 0.1);
  expect(asked).toEqual(["0_-1_0"]);
  expect(patchBox(world, "9_0_0")).toBeNull();
});
