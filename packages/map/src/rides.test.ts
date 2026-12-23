import { expect, test } from "bun:test";
import { type Lean, readHeights } from "./journey";
import { crossed, ridden } from "./rides";

// Sea from x 0 to 6, and land 20 yards up from there on.
const YARDS = 1600 / 3, STEPS = 16, WIDE = 8;
const lean: Lean = { cos: 1, rise: 0, heights: "", steps: STEPS, low: 500, fine: 16 };
const pixels = new Uint8ClampedArray(WIDE * STEPS * STEPS * 4 * 2);
for (let i = 0; i < pixels.length / 4; i++) {
  const v = ((i % (WIDE * STEPS)) / STEPS < 6 ? 500 : 520) * 16;
  pixels[i * 4] = v >> 8;
  pixels[i * 4 + 1] = v & 255;
}
readHeights(lean, WIDE * STEPS, STEPS * 2, pixels);

// A road from x 5.5 out to sea and back, a point every so many seconds at a pace in yards a second.
function road(pace: number, every = 2, from = 5.5, points = 40) {
  const x = Array.from({ length: points }, (_, i) => from - (Math.min(i, points - i) * pace * every) / YARDS), zero = x.map(() => 0);
  return ridden(lean, x, x.map(() => 1), x.map((v) => (v < 6 ? 0 : 20)), x.map((_, i) => i * every), zero, zero);
}
const share = (a: Uint8Array) => a.reduce((sum, v) => sum + v, 0) / a.length;

test("a boat's way over the sea is a ride", () => {
  expect(share(road(14))).toBeGreaterThan(0.95);
  expect(share(road(16, 5))).toBeGreaterThan(0.95);
});
test("a swim is not, nor a druid's, nor on a horse", () => {
  expect(share(road(4.7))).toBe(0);
  expect(share(road(7.1))).toBe(0);
  expect(share(road(9.6, 5))).toBe(0);
});
test("nor is a gallop on land, or a short dash", () => {
  expect(share(road(14, 2, 7.9, 20))).toBe(0);
  expect(share(road(14, 2, 5.5, 5))).toBe(0);
});
test("nor is a flight, which goes on over the land", () => {
  // from the land out to sea at 30 yards a second, and round and back
  const out = road(30, 2, 7.5, 80);
  expect(share(out)).toBe(0);
});
test("a zeppelin leaves over the land, on its way to another continent", () => {
  // walks 20 points to the tower, waits, and flies 30 more until it is gone
  const pace = (i: number) => (i <= 20 ? 7 : i <= 25 ? 0 : 25), x = [0], t = Array.from({ length: 56 }, (_, i) => i * 2), zero = t.map(() => 0);
  for (let i = 1; i < 56; i++) x.push(x[i - 1] + (pace(i) * 2) / YARDS);
  const out = new Uint8Array(56);
  crossed(out, x, zero, t, zero, 55, -1);
  expect(out[55]).toBe(1);
  expect(out[27]).toBe(1);
  expect(out[10]).toBe(0);
  // and one who stood still, and was taken by a portal, has none
  const still = new Uint8Array(56);
  crossed(still, x, zero, t, zero, 24, -1);
  expect(share(still)).toBe(0);
});
