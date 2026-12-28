import { expect, test } from "bun:test";
import { flocking, flying, middle, readKind, wingspan, type Bird } from "./birds";

// (made up: one point, that goes 2 yards out along its x and back)
const kind = readKind({ seconds: 4, frames: 4, points: 1, tri: [0, 0, 0], col: [[255, 255, 255]], mid: [0, 0, 500, 100, 0, 500, 200, 0, 500, 100, 0, 500], at: btoa("\x00\x00\x00\x00\xa0\x0f".repeat(4)), wide: 2 });

test("its places are read as they were written", () => {
  expect([...kind.at.slice(0, 3)]).toEqual([0, 0, 4000]);
});

test("a round goes on from its end to its start without a jump", () => {
  expect(middle(kind, 0.5)[0]).toBeCloseTo(4);
  expect(middle(kind, 0.999)[0]).toBeCloseTo(middle(kind, 1)[0], 1);
  expect(middle(kind, 3.25)).toEqual(middle(kind, 0.25));
  expect(middle(kind, -0.25)).toEqual(middle(kind, 0.75));
});

test("a wider round takes it further out, and up lifts it", () => {
  const near: Bird = [0, 100, 200, 0], far: Bird = [0, 100, 200, 0, 2, 10];
  const a = flying(near, kind, 0.5), b = flying(far, kind, 0.5);
  expect(100 - b.x).toBeCloseTo((100 - a.x) * 2);
  expect(b.up - a.up).toBeCloseTo(10);
  expect(a.y).toBeCloseTo(200);
});

test("the flock flies on without a jump and keeps loosely together", () => {
  for (let s = 0; s < 190; s += 0.5) {
    const lead = flocking(s, 0), on = flocking(s + 0.05, 0);
    expect(Math.hypot(on.x - lead.x, on.y - lead.y)).toBeLessThan(4);
    for (let i = 1; i < 13; i++) {
      const one = flocking(s, i);
      expect(Math.hypot(one.x - lead.x, one.y - lead.y)).toBeLessThan(220);
    }
  }
});

test("they grow with the map, but not for ever", () => {
  expect(wingspan(1)).toBeGreaterThan(wingspan(0.3));
  expect(wingspan(9)).toBe(wingspan(3));
});
