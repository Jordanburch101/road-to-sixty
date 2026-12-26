import { expect, test } from "bun:test";
import { wisps } from "./wisps";

test("a skyship at its dock has mist about its hull, and no trail once it has lain there", () => {
  const all = wisps(1, 100, 500, Infinity, 0);
  expect(all.length).toBeGreaterThan(10);
  expect(all.some((w) => w.trails)).toBe(false);
  for (const w of all) expect(Math.abs(w.aside)).toBeLessThan(25);
});

test("the trail stays where it was left, and is no longer than the way it has come", () => {
  const at = (far: number, come: number) => wisps(1, 100, far, come, 1).filter((w) => w.trails);
  const spots = (far: number) => new Set(at(far, 1000).map((w) => Math.round(far - w.back)));
  const [was, now] = [spots(700), spots(714)];
  expect([...now].filter((s) => was.has(s)).length).toBeGreaterThan(18);
  expect(Math.max(...at(700, 40).map((w) => w.back))).toBeLessThan(70);
});

test("no wisp comes or goes at a jump", () => {
  for (let t = 0; t < 30; t += 0.05) {
    const [a, b] = [t, t + 0.05].map((s) => wisps(1, s, 700 + s * 30, 1000, 1).reduce((sum, w) => sum + w.strong, 0));
    expect(Math.abs(a! - b!)).toBeLessThan(0.5);
  }
});
