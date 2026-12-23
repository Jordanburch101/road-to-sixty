import { expect, test } from "bun:test";
import { type Lean, readHeights } from "./journey";
import { levels, readFloors } from "./under";

// Flat land 100 yards up with a mountain on it, 500 yards up and steep, from x 2 to 3; a tunnel runs through that from
// gate to gate, level with the land, on y 0.5; and a mine lies under the flat land at x 5 to 6, 60 yards down.
const YARDS = 1600 / 3, STEPS = 16, CELLS = 128, WIDE = 8;
const lean: Lean = { cos: 1, rise: 0, heights: "", steps: STEPS, low: 500, fine: 16 };
const pixels = new Uint8ClampedArray(WIDE * STEPS * STEPS * 4);
for (let i = 0; i < WIDE * STEPS * STEPS; i++) {
  const x = (i % (WIDE * STEPS)) / STEPS, v = (100 + 400 * Math.max(0, 1 - Math.abs(x - 2.5) * 2) + 500) * 16;
  pixels[i * 4] = v >> 8;
  pixels[i * 4 + 1] = v & 255;
}
readHeights(lean, WIDE * STEPS, STEPS, pixels);
const width = WIDE * CELLS, places: [number, number][] = [];
for (let c = 2 * CELLS; c < 3 * CELLS; c++) places.push([64 * width + c, 100]);
for (let c = 5 * CELLS; c < 6 * CELLS; c++) places.push([64 * width + c, 40]);
places.sort((a, b) => a[0] - b[0]);
const file = new ArrayBuffer(4 + places.length * 6);
new Uint32Array(file, 0, 1)[0] = places.length;
new Uint32Array(file, 4, places.length).set(places.map((p) => p[0]));
new Int16Array(file, 4 + places.length * 4, places.length).set(places.map((p) => p[1] * 2));
const floors = readFloors(file, { width, cells: CELLS });

// A road from x to x along y, a point every so many yards at a pace of yards a second.
function road(from: number, to: number, y: number, apart = 25, pace = 7) {
  const n = Math.round(((to - from) * YARDS) / apart), x = Array.from({ length: n + 1 }, (_, i) => from + ((to - from) * i) / n);
  return levels(lean, floors, x, x.map(() => y), x.map((_, i) => (i * apart) / pace), x.map((_, i) => (i === 0 ? 1 : 0)));
}

test("a road from gate to gate goes through the mountain, not over it", () => {
  const { z, inside } = road(1.5, 3.5, 0.502);
  expect(Math.max(...z)).toBeLessThan(140);
  expect(inside[Math.floor(inside.length / 2)]).toBe(1);
  expect([inside[0], inside.at(-1)]).toEqual([0, 0]);
});

test("one beside the tunnel, or flown over it, stays on top", () => {
  expect(Math.max(...road(1.5, 3.5, 0.3).inside)).toBe(0);
  expect(Math.max(...road(1.5, 3.5, 0.502, 60, 30).inside)).toBe(0);
});

test("one that crosses over a mine is not in it, and without floors nothing is", () => {
  const x = Array.from({ length: 9 }, () => 5.5), y = x.map((_, i) => 0.3 + i * 0.05), t = x.map((_, i) => i * 4), starts = x.map((_, i) => (i === 0 ? 1 : 0));
  expect(Math.max(...levels(lean, floors, x, y, t, starts).inside)).toBe(0);
  expect(Math.max(...levels(lean, undefined, x, y, t, starts).inside)).toBe(0);
});
