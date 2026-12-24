import { expect, test } from "bun:test";
import { along, apart, middle, placesOf, readCourses, waysFrom, whereabouts, type Courses } from "./fleet";

// Two made-up courses under real numbers: a straight way there and back, and one of three stops.
const courses: Courses = {
  241: { stops: [0, 2], points: [[0, 0], [2000, 0], [4000, 0], [2000, 400]] },
  11167: { stops: [0, 1, 2], points: [[4100, 0], [6000, 1000], [6000, -1000]] },
  999: { stops: [0], points: [[0, 0]] },
};
const routes = readCourses(courses), [ferry, long] = routes;

test("only the courses that are known are read", () => {
  expect(routes.map((r) => r.names)).toEqual([["Ratchet", "Booty Bay"], ["Menethil Harbor", "Southshore", "Auberdine"]]);
});

test("a boat never leaps, and lies a minute at each stop", () => {
  for (const r of routes) {
    const lain = r.stops.map(() => 0);
    let was = whereabouts(r, 0).far;
    for (let t = 1; t <= r.round; t++) {
      const { far, at } = whereabouts(r, t), long = r.far.at(-1)!;
      expect((far - was + long) % long).toBeLessThan(30.01);
      was = far;
      if (at !== null) lain[at]!++;
    }
    for (const seconds of lain) expect(Math.abs(seconds - 60)).toBeLessThanOrEqual(1);
  }
});

test("it faces the way it goes: east is 0, and they go round to the north", () => {
  expect(along(ferry!, 100).turn).toBeCloseTo(0, 1);
  expect(along(long!, long!.far[1]! + 100).turn).toBeCloseTo(8, 1);
  expect(along(ferry!, 100).x).toBeCloseTo(96, 0);
});

test("a stop says where each way from it leads", () => {
  const places = placesOf(routes);
  expect(places.map((p) => p.name)).toEqual(["Ratchet", "Booty Bay", "Menethil Harbor", "Southshore", "Auberdine"]);
  expect(waysFrom(places[0]!)).toEqual(["Boat to Booty Bay"]);
  expect(waysFrom(places[2]!)).toEqual(["Boat to Southshore, then Auberdine"]);
});

test("a ship lies on its course by its own middle, not its picture's", () => {
  // The ship's is behind the picture's middle, and as deep as the water: the picture is ahead of it, and above.
  const [ahead, above] = middle("ship", 0, 150.56);
  expect(ahead).toBeCloseTo(7.07, 1);
  expect(above).toBeCloseTo(-26.01 * Math.sin((35 * Math.PI) / 180) + 0.62 * Math.cos((35 * Math.PI) / 180), 1);
  expect(middle("ship", 16, 150.56)[0]).toBeCloseTo(-7.07, 1);
});

test("it swings round a corner little by little, and lies exactly at its pier", () => {
  for (const r of routes) {
    for (let t = 0; t < r.round; t += 0.1) {
      const a = along(r, whereabouts(r, t).far), b = along(r, whereabouts(r, t + 0.1).far);
      expect(Math.abs(apart(b.turn, a.turn))).toBeLessThan(1);
    }
    for (const s of r.stops) {
      const { x, y } = along(r, r.far[s]!);
      expect(x).toBeCloseTo(r.points[s]![0], 5);
      expect(y).toBeCloseTo(r.points[s]![1], 5);
    }
  }
});
