import { expect, test } from "bun:test";
import { aloft, clear, flown, poise, readPaths, rotas, spot, trueness, turned, widthAt, type PathFile } from "./flyers";

// A made-up path: 40 points 16 yards apart, east and then round to the north, up off the ground, its first two under a roof.
const steps = Array.from({ length: 39 }, (_, i) => (i < 20 ? [32, 0, i < 4 ? 20 : 0, 0, i === 1 ? 1 : 0] : [0, -32, 0, 0, 0]));
const file: PathFile = [{ id: 7, kind: "gryphon", seconds: (39 * 16) / 32, at: [2000, 3000, 100, 80, 0, ...steps.flat()] }];
const [path] = readPaths(file);

test("a path is read back from its steps", () => {
  expect([...path!.at.slice(0, 5)]).toEqual([1000, 1500, 50, 40, 0]);
  expect(spot(path!, path!.long).slice(0, 4)).toEqual([1000 + 20 * 16, 1500 - 19 * 16, 90, 40]);
});

test("one never leaps, and gets to the end", () => {
  let was = 0;
  for (let t = 0; t < path!.seconds + 3; t += 0.1) {
    const { far } = flown(path!, t);
    expect(far).toBeGreaterThanOrEqual(was - 1e-6);
    expect(far - was).toBeLessThan(3.5);
    was = far;
  }
  expect(was).toBeGreaterThan(path!.long - 1);
  expect(flown(path!, path!.seconds + 5).there).toBe(0);
});

test("each continent has ten in the air at the most, on ways that go on from each other", () => {
  // Ten towns in a row on either continent, with a flight each way between neighbours.
  const towns = [30, 75].flatMap((tile) => Array.from({ length: 9 }, (_, i) => [tile, i] as const)), row = 2 * 1600 / 3;
  const flights = readPaths(towns.flatMap(([tile, i], k) => [1, -1].map((way) => ({ id: k * 2 + (way > 0 ? 0 : 1), kind: "bat" as const, seconds: 50,
    at: [tile * row, 20000 + (way > 0 ? i : i + 1) * 3200, 100, 0, 1, ...Array.from({ length: 100 }, () => [0, way * 32, 0, 0, 0]).flat()] }))));
  const both = rotas(flights);
  expect(both.map((r) => r.flights.length)).toEqual([18, 18]);
  for (const r of both) {
    expect(new Set(r.flights).size).toBe(18);
    const on = r.flights.slice(1).filter((p, i) => Math.abs(p.at[1]! - r.flights[i]!.at.at(-4)!) < 80).length;
    expect(on).toBeGreaterThan(12);
    let most = 0, least = 10;
    for (let t = 0; t < r.whole; t += 3.7) {
      const up = aloft(r, t);
      most = Math.max(most, up.length);
      least = Math.min(least, up.length);
    }
    expect(most).toBe(10);
    expect(least).toBeGreaterThan(4);
  }
});

test("it is small where it comes out from under a roof", () => {
  expect(path!.mouths).toHaveLength(1);
  expect(trueness(path!, path!.mouths[0]!)).toBe(1);
  expect(trueness(path!, path!.mouths[0]! + 210)).toBe(0);
  expect(clear(path!, path!.mouths[0]! - 4)).toBe(0);
  expect(clear(path!, path!.mouths[0]! + 6)).toBe(1);
});

test("it faces the way it goes, and leans into its turn", () => {
  expect(poise(path!, 100).yaw).toBeCloseTo(0, 1);
  expect(poise(path!, path!.long - 100).yaw).toBeCloseTo(Math.PI / 2, 1);
  expect(poise(path!, 20 * 16).roll).toBeGreaterThan(0.3);
  // (its left wing down: the second column is where its left goes, the last of it up)
  expect(turned(0, 0, 0.5)[5]).toBeLessThan(0);
  expect(turned(0, 0.5, 0)[2]).toBeGreaterThan(0);
});

test("one that flies round goes on for ever, without a step where it began", () => {
  const n = 80, at = (i: number) => [2 * (2000 + Math.round(300 * Math.cos((2 * Math.PI * i) / n))), 2 * (2000 - Math.round(300 * Math.sin((2 * Math.PI * i) / n))), 400, 100, 1];
  const rows = Array.from({ length: n + 1 }, (_, i) => at(i)), [ring] = readPaths([{ id: 9, kind: "onyxia", round: true, seconds: 60, at: rows.flatMap((row, i) => (i === 0 ? row : row.map((v, k) => v - rows[i - 1]![k]!))) }]);
  let was: number[] | null = null, faced = 0;
  for (let t = 0; t < 180; t += 0.25) {
    const one = flown(ring!, t), here = spot(ring!, one.far), { yaw, roll } = poise(ring!, one.far);
    if (was) {
      expect(Math.hypot(here[0] - was[0]!, here[1] - was[1]!)).toBeLessThan(10);
      expect(Math.abs(Math.atan2(Math.sin(yaw - faced), Math.cos(yaw - faced)))).toBeLessThan(0.1);
      expect(roll).toBeGreaterThan(0.1);
    }
    was = here;
    faced = yaw;
  }
});

test("one on foot is as long as its way, and does not lean", () => {
  const rows = [[0, 0], [200, 0], [200, 200], [0, 200], [0, 0]].map(([x, y]) => [x! * 2, y! * 2, 20, 20, 1]);
  const [walk] = readPaths([{ id: 5, kind: "devilsaw", round: true, walks: true, seconds: 80, at: rows.flatMap((row, i) => (i === 0 ? row : row.map((v, k) => v - rows[i - 1]![k]!))) }]);
  expect(walk!.long).toBeCloseTo(800);
  expect(flown(walk!, 40).far).toBeCloseTo(400);
  expect(poise(walk!, 200).roll).toBe(0);
});

test("one on foot has one size on the land, however close the map is", () => {
  for (const per of [0.3, 1, 4]) expect(widthAt(per, 30, 0, true) * per).toBeCloseTo(widthAt(1, 30, 0, true));
});
