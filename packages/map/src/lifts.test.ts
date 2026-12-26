import { expect, test } from "bun:test";
import { upAt, type Lift } from "./lifts";

const steps: Lift["steps"] = [[0, 1], [5, 1], [7, 0.9], [13, 0.1], [15, 0], [20, 0], [28, 0.95], [30, 1]];

test("a car waits at both ends and goes between them without a leap", () => {
  expect(upAt(steps, 0)).toBe(1);
  expect(upAt(steps, 4)).toBe(1);
  expect(upAt(steps, 10)).toBeCloseTo(0.5, 5);
  expect(upAt(steps, 17)).toBe(0);
  expect(upAt(steps, 30)).toBe(1);
  for (let t = 0; t < 30; t += 0.1) expect(Math.abs(upAt(steps, t + 0.1) - upAt(steps, t))).toBeLessThan(0.02);
});
