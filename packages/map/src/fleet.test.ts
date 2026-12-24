import { expect, test } from "bun:test";
import { along, placesOf, readCourses, waysFrom, whereabouts, type Courses } from "./fleet";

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
  expect(along(ferry!, 100).turn).toBe(0);
  expect(along(long!, long!.far[1]! + 100).turn).toBe(8);
  expect(along(ferry!, 100).x).toBeCloseTo(96, 0);
});

test("a stop says where each way from it leads", () => {
  const places = placesOf(routes);
  expect(places.map((p) => p.name)).toEqual(["Ratchet", "Booty Bay", "Menethil Harbor", "Southshore", "Auberdine"]);
  expect(waysFrom(places[0]!)).toEqual(["Boat to Booty Bay"]);
  expect(waysFrom(places[2]!)).toEqual(["Boat to Southshore, then Auberdine"]);
});
