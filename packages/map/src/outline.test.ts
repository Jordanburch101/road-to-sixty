import { expect, test } from "bun:test";
import { inOutline, type Outline } from "./outline";

// An L: its notch lies in its box, but not in it.
const L: Outline = [[0, 0], [10, 0], [10, 4], [4, 4], [4, 10], [0, 10]];

test("a spot in the outline, in its notch, and off it", () => {
  expect(inOutline(2, 8, L)).toBe(true);
  expect(inOutline(8, 2, L)).toBe(true);
  expect(inOutline(8, 8, L)).toBe(false);
  expect(inOutline(-1, 5, L)).toBe(false);
});
test("two quarters that share a side never both have a spot on it", () => {
  const left: Outline = [[0, 0], [5, 0], [5, 9], [0, 9]], right: Outline = [[5, 0], [9, 0], [9, 9], [5, 9]];
  for (let y = 0.5; y < 9; y++) expect(Number(inOutline(5, y, left)) + Number(inOutline(5, y, right))).toBe(1);
});
