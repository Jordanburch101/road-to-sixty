import { expect, test } from "bun:test";
import { bandOf, build, duration, landAround, lastAt, layStreets, pavedBy, readHeights, type Saved, thin, TILE_YARDS, toGrid, type World } from "./journey";

const world: World = { size: 512, depth: 6, continents: { 0: { dx: 10, dy: 0 }, 1: { dx: 0, dy: 0 } }, ground: { sea: "", tiles: "", first: 0, side: 4, have: [], living: "" }, zones: [] };
const saved = (over: Partial<Saved>): Saved => ({ name: "Ann", class: "MAGE", level: 10, played: 0, segments: [], events: [], ...over });

test("north is up and west is left", () => {
  expect(toGrid(world, 1, 0, 0)).toEqual([32, 32]);
  expect(toGrid(world, 1, TILE_YARDS, TILE_YARDS)).toEqual([31, 31]);
  expect(toGrid(world, 0, 0, 0)).toEqual([42, 32]);
  expect(toGrid({ ...world, continents: { 2991: { dx: 5, dy: 6, scale: 0.5 } } }, 2991, TILE_YARDS, 0)).toEqual([21, 21.5]);
  expect(toGrid(world, 530, 0, 0)).toBeNull();
});

test("decodes the steps, and cuts pauses short on the clock", () => {
  const j = build(world, saved({ segments: [{ m: "w", c: 1, t: 100, x: 0, y: 0, d: "5,1600,0;600,0,-1600" }] }));
  expect([...j.x].map((v) => Math.round(v))).toEqual([32, 32, 35]);
  expect([...j.y].map((v) => Math.round(v))).toEqual([32, 29, 29]);
  expect([...j.t]).toEqual([100, 105, 705]);
  expect([...j.clock]).toEqual([0, 5, 17]);
});

test("changes colour at a band's first level, with no gap", () => {
  const j = build(world, saved({
    segments: [{ m: "w", c: 1, t: 100, x: 0, y: 0, d: "10,10,0;10,10,0;10,10,0" }],
    events: [{ t: 115, k: "lvl", c: 1, x: 10, y: 0, level: 10 }],
  }));
  expect(j.runs.map((r) => [r.from, r.to, r.band])).toEqual([[0, 1, 0], [1, 3, 1]]);
  expect(j.levels.map((l) => [l.level, l.at])).toEqual([[9, 0], [10, 10]]);
  expect(bandOf(60)).toBe(5);
});

test("joins continents by a crossing, and leaves out ones it has no map for", () => {
  const seg = (c: number, t: number, j?: string) => ({ m: "w", c, j, t, x: 0, y: 0, d: "" });
  const j = build(world, saved({ segments: [seg(1, 1), seg(2991, 2, "b"), seg(0, 3, "b")] }));
  expect(j.x.length).toBe(2);
  expect(j.crossings).toEqual([{ from: 0, to: 1 }]);
});

test("names what killed the character", () => {
  const die = (what?: string, by?: string) => ({ t: 1, k: "die" as const, c: 1, x: 0, y: 0, what, by });
  const j = build(world, saved({ segments: [{ m: "w", c: 1, t: 1, x: 0, y: 0, d: "" }], events: [die("Hogger"), die("Falling", "world"), die()] }));
  expect(j.marks.map((m) => m.title)).toEqual(["Killed by Hogger", "Died: Falling", "Died"]);
});

test("thins a straight line to its ends and keeps a corner", () => {
  expect(thin([0, 1, 2, 3], [0, 0, 0, 0], 0, 3, 0.1)).toEqual([0, 3]);
  expect(thin([0, 1, 2, 2], [0, 0, 0, 2], 0, 3, 0.1)).toEqual([0, 2, 3]);
  expect(thin([0, 1, 0], [0, 0, 0], 0, 2, 0.1)).toEqual([0, 1, 2]);
});

test("finds the last value not after another", () => {
  expect([0, 1, 2.5, 9].map((v) => lastAt([1, 2, 3], v))).toEqual([-1, 0, 1, 2]);
  expect(lastAt([], 1)).toBe(-1);
});

test("durations", () => {
  expect([59, 3600 * 3 + 1200, 638113].map(duration)).toEqual(["0m", "3h 20m", "7d 9h"]);
});

test("on a ground that leans, a place stands further up the higher it is", () => {
  const lean = { cos: 0.8, rise: 0.001, heights: "", steps: 1, low: 500, fine: 16 };
  const leaning: World = { ...world, lean };
  expect(toGrid(leaning, 1, 0, 0)![1]).toBeCloseTo(32 * 0.8);        // (its heights not read yet)
  // 40 tiles a side, 100 yards high, but for one spot of 300.
  const pixels = new Uint8ClampedArray(40 * 40 * 4), put = (i: number, yards: number) => ((v) => { pixels[i * 4] = v >> 8; pixels[i * 4 + 1] = v & 255; })((yards + 500) * 16);
  for (let i = 0; i < 1600; i++) put(i, i === 32 * 40 + 32 ? 300 : 100);
  readHeights(lean, 40, 40, pixels);
  expect(toGrid(leaning, 1, 20 * TILE_YARDS, 0)![1]).toBeCloseTo((12 - 0.1) * 0.8);
  expect(toGrid(leaning, 1, -TILE_YARDS / 2, -TILE_YARDS / 2)![1]).toBeCloseTo((32.5 - 0.3) * 0.8);      // the middle of its sample
  expect(toGrid(leaning, 1, -TILE_YARDS / 2, -TILE_YARDS)![1]).toBeCloseTo((32.5 - 0.2) * 0.8);          // halfway to the next
});

test("a phone held upright opens on the continent a place is on, clear of the panels", () => {
  const zone = (c: number, x: number, y: number) => ({ id: 0, name: "", c, x, y, w: 1000 });
  const world = { continents: { 0: { dx: 40, dy: 0 }, 1: { dx: 0, dy: 0 } }, zones: [zone(0, 5000, 0), zone(0, -5000, 0), zone(1, 5000, 0), zone(1, -5000, 0)] } as unknown as World;
  const home = landAround(world, { x: 70, y: 30 }, { width: 400, height: 800 }, 100, 200)!;
  expect(home.x).toBe(72);
  const top = (32 - 5000 / (1600 / 3) - home.y) * home.scale + 400, low = (32 + 5000 / (1600 / 3) - home.y) * home.scale + 400;
  expect(top).toBeGreaterThan(100);
  expect(low).toBeLessThan(600);
  expect(landAround(world, { x: 70, y: 30 }, { width: 1400, height: 800 })).toBeNull();
});

test("a city's streets lie over the land's height, and only where they are", () => {
  const lean = { cos: 0.8, rise: 0.001, heights: "", steps: 2, low: 0, fine: 1, up: { width: 4, height: 3, yards: new Float32Array(12).fill(10) } };
  const city = [{ name: "", x: 1, y: 1, width: 2, z: [50, null, 60, 70] }], paved = pavedBy(lean, city);
  layStreets(lean, city);
  expect([...lean.up.yards]).toEqual([10, 10, 10, 10, 10, 50, 10, 10, 10, 60, 70, 10]);
  expect([paved(0.7, 0.7), paved(1.2, 0.7), paved(1.2, 1.2), paved(1.7, 1.2), paved(0.7, 1.7)]).toEqual([true, false, true, false, false]);
});
