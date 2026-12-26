import { expect, test } from "bun:test";
import { wayThrough } from "./reveal";

// Two rooms side by side, joined only at the bottom: # is rock.
const PLAN = ["..#..", "..#..", "..#..", "..#..", "....."], w = 5, h = 5;
const rooms = Uint8Array.from(PLAN.join(""), (c) => (c === "." ? 1 : 0));
const at = (x: number, y: number) => y * w + x;

test("a light goes round by the door, and comes to the far room's end last", () => {
  const { when } = wayThrough(rooms, w, h, 0, 0);
  expect(when[at(0, 0)]).toBeLessThan(when[at(0, 4)]);
  expect(when[at(0, 4)]).toBeLessThan(when[at(4, 4)]);
  expect(Math.max(...when)).toBeLessThanOrEqual(1.26);
  expect(when.every(Number.isFinite)).toBe(true);
});
test("rock is slower than a room", () => {
  const open = wayThrough(new Uint8Array(w * h).fill(1), w, h, 0, 0).when, walled = wayThrough(rooms, w, h, 0, 0).when;
  expect(walled[at(2, 0)] / walled[at(1, 0)]).toBeGreaterThan(open[at(2, 0)] / open[at(1, 0)]);
});
test("a gate outside the picture lets it into the nearest room", () => {
  const { when } = wayThrough(rooms, w, h, 9, 1);
  expect(when.indexOf(Math.min(...when))).toBe(at(4, 1));
});
