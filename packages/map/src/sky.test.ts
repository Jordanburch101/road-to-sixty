import { expect, test } from "bun:test";
import { hourIn, moonAt } from "./sky";

test("tells the hour in a zone, summer time too", () => {
  const launch = Date.UTC(2026, 10, 4, 23) / 1000;
  expect(hourIn("Australia/Sydney", launch)).toBeCloseTo(10);
  expect(hourIn("Europe/Paris", launch)).toBeCloseTo(0);
  expect(hourIn("America/New_York", launch + 1800)).toBeCloseTo(18.5);
  expect(hourIn("America/Los_Angeles", Date.UTC(2026, 6, 1, 12) / 1000)).toBeCloseTo(5);
});

test("moves the moon by night only", () => {
  expect([18, 0, 6, 11, 13].map(moonAt)).toEqual([0, 0.5, 1, 1, 0]);
});
