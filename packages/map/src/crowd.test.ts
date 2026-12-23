import { expect, test } from "bun:test";
import { census, decode, idleAt, levelAt, placeAt, type Saved } from "./crowd";
import { TILE_YARDS, type World } from "./journey";
import { BLOCK, boxesOf, outside } from "./worn";

const world: World = { size: 512, depth: 7, continents: { 0: { dx: 0, dy: 0 } }, ground: { sea: "", tiles: "", first: 0, side: 4, have: [], living: "" }, zones: [] };
const saved = (characters: Saved["characters"]): Saved => ({ launch: 0, until: 1000, tick: 10, step: TILE_YARDS, simulated: 0, characters });
// Walks a tile north, jumps, then stands a tile west of where it began.
const one: Saved["characters"][number] = { k: "MAGE", l: [[0, 1], [20, 2]], o: [[0, 10], [30, 40]], p: [{ c: 0, t: 0, x: 0, y: 0, d: "10,1,0" }, { c: 0, t: 30, x: 0, y: 1, d: "" }] };

test("decodes runs onto the grid, and leaves out a continent it has no map for", () => {
  const [c] = decode(world, saved([one]));
  expect([...c!.t]).toEqual([0, 100, 300]);
  expect([...c!.x]).toEqual([32, 32, 31]);
  expect([...c!.y]).toEqual([32, 31, 32]);
  expect([...c!.starts]).toEqual([1, 0, 1]);
  expect(decode(world, saved([{ ...one, p: [{ c: 9, t: 0, x: 0, y: 0, d: "" }] }]))).toEqual([]);
});

test("is between two points on a run, and stays put before a jump", () => {
  const [c] = decode(world, saved([one]));
  expect(placeAt(c!, -1)).toBeNull();
  expect(placeAt(c!, 50)).toEqual({ i: 0, x: 32, y: 31.5 });
  expect(placeAt(c!, 200)).toEqual({ i: 1, x: 32, y: 31 });
  expect(placeAt(c!, 900)).toEqual({ i: 2, x: 31, y: 32 });
});

test("knows its level and how long it has been away", () => {
  const [c] = decode(world, saved([one]));
  expect([0, 199, 200].map((t) => levelAt(c!, t))).toEqual([1, 1, 2]);
  expect([-5, 50, 150, 350, 500].map((t) => idleAt(c!, t))).toEqual([Infinity, 0, 50, 0, 100]);
});

test("counts who has begun, who plays, and each level", () => {
  const all = decode(world, saved([one, { ...one, o: [[50, 60]], l: [[50, 1]], p: [{ c: 0, t: 50, x: 0, y: 0, d: "" }] }]));
  const now = census(all, 350);
  expect([now.begun, now.playing, now.top, now.levels[2]]).toEqual([1, 1, 2, 1]);
  expect(census(all, 550).begun).toBe(2);
});

test("colours each point by its level, and boxes each block with its last line", () => {
  const [c] = decode(world, saved([{ ...one, l: [[0, 9], [10, 10]] }]));
  expect([...c!.bands]).toEqual([0, 1, 1]);
  const x = Array.from({ length: BLOCK + 2 }, (_, i) => i), boxes = boxesOf(x, x);
  expect([...boxes]).toEqual([0, 0, BLOCK, BLOCK, BLOCK, BLOCK, BLOCK + 1, BLOCK + 1]);
  expect([outside(boxes, 0, { x0: 10, y0: 10, x1: 11, y1: 11 }), outside(boxes, 1, { x0: 10, y0: 10, x1: 11, y1: 11 })]).toEqual([false, true]);
});
