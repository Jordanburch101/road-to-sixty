import { expect, test } from "bun:test";
import { easing } from "./easing";

test("sets off and arrives softly, and is there in the end", () => {
  const e = easing(1), steps: number[] = [];
  for (let i = 0; i < 200; i++) {
    const was = e.now[0];
    e.go([1], 0.05);
    steps.push(e.now[0] - was);
  }
  const most = Math.max(...steps);
  expect(steps[0]).toBeLessThan(most / 5);
  expect(steps.every((s) => s >= 0)).toBe(true);
  expect(e.now[0]).toBe(1);
});

test("is there at once when nothing should move", () => {
  const e = easing(2);
  e.go([0.3, 7], Infinity);
  expect(e.now).toEqual([0.3, 7]);
});
