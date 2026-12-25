import { expect, test } from "bun:test";
import { lampColour, lightFrom, NOON, skyOver } from "./night";

test("the relief is as rendered by day, and darkest at midnight", () => {
  expect(skyOver(12)).toEqual(NOON);
  expect(skyOver(0)[3]).toBe(1);
  expect(skyOver(24)).toEqual(skyOver(0));
  expect(skyOver(19)[3]).toBeGreaterThan(0);
  for (let h = 0; h < 24; h += 0.1) for (const v of skyOver(h)) expect(v).toBeWithin(0, 1.0001);
});

test("the low light is in the east in the morning and the west in the evening, always over the land", () => {
  expect(lightFrom(7)[0]).toBeGreaterThan(0);
  expect(lightFrom(18)[0]).toBeLessThan(0);
  for (let h = 0; h < 24; h += 0.5) expect(lightFrom(h)[2]).toBeGreaterThan(0.3);
});

test("the light changes little by little all day, and never jumps", () => {
  const all = (h: number) => [...skyOver(h), ...lightFrom(h)];
  // (at the clock's fastest, 4 hours a second, a sixtieth of a second is 0.07 of an hour)
  for (let h = 0; h < 24; h += 0.01) for (const [i, v] of all(h).entries()) expect(Math.abs(v - all(h + 0.01)[i])).toBeLessThan(0.02);
});

test("a lamp keeps the game's colour, and no light leaves a colour of the ground out altogether", () => {
  const [r, g, b] = lampColour([255, 193, 0]);
  expect(r).toBeCloseTo(1);
  expect(g).toBeLessThan(r);
  expect(b).toBeGreaterThan(0);
});
