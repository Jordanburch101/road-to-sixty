import { expect, test } from "bun:test";
import { flown, poise, readPaths, spot, turned, type PathFile } from "./flyers";

// A made-up path: 40 points 16 yards apart, east and then round to the north, up off the ground, its first two under a roof.
const steps = Array.from({ length: 39 }, (_, i) => (i < 20 ? [32, 0, i < 4 ? 20 : 0, 0, i === 1 ? 1 : 0] : [0, -32, 0, 0, 0]));
const file: PathFile = [{ id: 7, kind: "gryphon", seconds: (39 * 16) / 32, at: [2000, 3000, 100, 80, 0, ...steps.flat()] }];
const [path] = readPaths(file);

test("a path is read back from its steps", () => {
  expect([...path!.at.slice(0, 5)]).toEqual([1000, 1500, 50, 40, 0]);
  expect(spot(path!, path!.long).slice(0, 4)).toEqual([1000 + 20 * 16, 1500 - 19 * 16, 90, 40]);
});

test("one leaves regularly, never leaps, and gets to the end", () => {
  const seen = new Map<number, { far: number; at: number }>();
  let ended = 0;
  for (let t = 0; t < 600; t += 0.1) for (const { far, nth } of flown(path!, t)) {
    const was = seen.get(nth);
    if (was) {
      expect(far).toBeGreaterThanOrEqual(was.far - 1e-6);
      expect(far - was.far).toBeLessThan(3.5);
    }
    if (far > path!.long - 1) ended++;
    seen.set(nth, { far, at: t });
  }
  expect(seen.size).toBeGreaterThan(5);
  expect(ended).toBeGreaterThan(5);
});

test("it faces the way it goes, and leans into its turn", () => {
  expect(poise(path!, 100).yaw).toBeCloseTo(0, 1);
  expect(poise(path!, path!.long - 100).yaw).toBeCloseTo(Math.PI / 2, 1);
  expect(poise(path!, 20 * 16).roll).toBeGreaterThan(0.3);
  // (its left wing down: the second column is where its left goes, the last of it up)
  expect(turned(0, 0, 0.5)[5]).toBeLessThan(0);
  expect(turned(0, 0.5, 0)[2]).toBeGreaterThan(0);
});
