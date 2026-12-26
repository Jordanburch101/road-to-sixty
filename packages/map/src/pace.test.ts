import { expect, test } from "bun:test";
import { createPace } from "./pace";

const kept = () => {
  const all = new Map<string, string>();
  return { getItem: (k: string) => all.get(k) ?? null, setItem: (k: string, v: string) => void all.set(k, v) };
};
const run = (pace: ReturnType<typeof createPace>, gap: number, frames: number, from = 0) => {
  for (let i = 1; i <= frames; i++) pace.tick(from + i * gap);
  return from + frames * gap;
};

test("draws less when frames come late, and no less than it must", () => {
  const pace = createPace(kept());
  let t = run(pace, 16, 200);
  expect(pace.step).toBe(0);
  t = run(pace, 45, 70, t);
  expect(pace.step).toBe(1);
  t = run(pace, 100, 60, t);
  expect(pace.step).toBeGreaterThan(2);
  run(pace, 100, 400, t);
  expect(pace.step).toBe(5);
});

test("where it is hopeless it knows within seconds, and nothing moves by itself", () => {
  const pace = createPace(kept());
  run(pace, 700, 8);
  expect(pace.level.frozen).toBe(true);
});

test("a hitch now and then is nothing, nor is time away", () => {
  const pace = createPace(kept());
  let t = 0;
  for (let i = 0; i < 400; i++) pace.tick((t += i % 10 === 0 ? 200 : 16));
  pace.tick(t + 60000);
  run(pace, 16, 200, t + 60000);
  expect(pace.step).toBe(0);
});

test("comes back up when all is easy, and to a step that was too much only later, and ever more seldom", () => {
  const store = kept(), pace = createPace(store);
  let t = run(pace, 100, 16);
  expect(pace.step).toBe(2);
  t = run(pace, 7, 36 * 14, t);
  expect(pace.step).toBe(1);
  expect(createPace(store).step).toBe(1);
  t = run(pace, 7, 36 * 14, t);
  expect(pace.step).toBe(1);
  t = run(pace, 7, 36 * 14, t);
  expect(pace.step).toBe(0);
  t = run(pace, 45, 36, t);                   // (too much again)
  expect(pace.step).toBe(1);
  t = run(pace, 7, 36 * 60, t);
  expect(pace.step).toBe(1);
  run(pace, 7, 36 * 20, t);
  expect(pace.step).toBe(0);
});

test("comes back up on a screen of sixty frames a second too, but not where frames only just come in time", () => {
  const pace = createPace(kept());
  let t = run(pace, 16.7, 100);
  t = run(pace, 45, 72, t);
  expect(pace.step).toBeGreaterThan(0);
  run(pace, 16.7, 36 * 60, t);
  expect(pace.step).toBe(0);
  const slow = createPace(kept());
  t = run(slow, 45, 72);
  const at = slow.step;
  run(slow, 26, 36 * 60, t);
  expect(slow.step).toBe(at);
});

test("a hopeless computer is not tried again at once, only ever more seldom", () => {
  const pace = createPace(kept());
  let t = run(pace, 700, 4);                  // (one look at it)
  t = run(pace, 8, 36 * 13 * 4, t);           // (a quarter of a minute)
  expect(pace.level.frozen).toBe(true);
  t = run(pace, 8, 36 * 13 * 8, t);
  expect(pace.step).toBe(4);
  t = run(pace, 700, 4, t);
  run(pace, 8, 36 * 13 * 30, t);
  expect(pace.level.frozen).toBe(true);
});
