// The browser map's journey as plain functions: the saved path decoded onto
// the map's grid, its levels and clock, and the lines thinned for each zoom.
// No drawing here (view.ts), so it can be tested.
//
// The grid's unit is one of the game's minimap tiles, TILE_YARDS wide: world
// X runs north and Y west, in yards, and tile col, row covers from
// (32 - col, 32 - row) tiles. Each continent sits at its own dx, dy
// (scripts/map-tiles.py).

import { crossed, ridden } from "./rides";
import { type Floors, heightAt, levels } from "./under";

export const TILE_YARDS = 1600 / 3;

// The ground: its tiles (tiles.ts), and the sea's colour around them.
export type Ground = {
  sea: string;
  tiles: string;                // the folder they are in
  first: number;                // the last zoom of those all in one file
  side: number;                 // and how many tiles a side the others' files have
  have: [number, number, string][];     // which there are, for each zoom: how many across and down, and a bit for each, row by row
  living: string;               // the folder of what moves on it (living.ts)
};
// The ground is drawn leaning (scripts/relief/): north to south
// it is cos as long, and a place stands further up the higher its ground is, by
// rise grid tiles a yard. The heights are a picture of steps samples a tile,
// (red * 256 + green) / fine - low yards, read into up before anything is placed.
export type Lean = { floors?: Floors; cos: number; rise: number; heights: string; steps: number; low: number; fine: number; up?: { width: number; height: number; yards: Float32Array } };
export type World = {
  size: number;
  depth: number;
  unit?: number;                // the grid tiles a tile of the deepest zoom spans, if not one
  view?: [number, number, number, number];       // the part to show as the whole world, if not all its tiles: x0, y0, x1, y1
  lean?: Lean;
  continents: Record<string, { dx: number; dy: number; scale?: number }>;    // scale: of a land drawn smaller than the rest
  ground: Ground;
  places?: { text: string; kind: "town" | "place"; c: number; x: number; y: number }[];      // x north and y west, as the zones'
  zones: { id: number; name: string; c: number; x: number; y: number; w: number }[];
};
export type Saved = {
  name: string;
  class: string;
  level: number;
  played: number;
  segments: { m: string; c: number; j?: string; t: number; x: number; y: number; d: string }[];
  events: { t: number; k: "lvl" | "die" | "in"; c: number; x: number; y: number; level?: number; what?: string; by?: string }[];
};

// A grid place for a world one; null on a continent the map doesn't have.
export function toGrid(world: World, c: number, north: number, west: number): [number, number] | null {
  const at = toFlat(world, c, north, west);
  return at && [at[0], leant(world, at[0], at[1])];
}
// The same as seen from straight above, before the ground leans.
export function toFlat(world: World, c: number, north: number, west: number): [number, number] | null {
  const at = world.continents[c];
  const scale = at?.scale ?? 1;
  return at ? [(32 - west / TILE_YARDS) * scale + at.dx, (32 - north / TILE_YARDS) * scale + at.dy] : null;
}
// Where a place seen from straight above lies down the page: on the land, or at a height in yards.
export function leant({ lean }: World, x: number, y: number, z = lean && heightAt(lean, x, y)): number {
  return lean ? (y - z! * lean.rise) * lean.cos : y;
}
// The heights' picture, as its pixels come (red, green, blue, alpha).
export function readHeights(lean: Lean, width: number, height: number, pixels: ArrayLike<number>) {
  const yards = new Float32Array(width * height);
  for (let i = 0; i < yards.length; i++) yards[i] = (pixels[i * 4] * 256 + pixels[i * 4 + 1]) / lean.fine - lean.low;
  lean.up = { width, height, yards };
}

// The streets of a city that stands on floors of its own over the land (scripts/relief/streets.py): its corner in the
// heights' table and its samples row by row, null where the land's height stays.
export type Streets = { name: string; x: number; y: number; width: number; z: (number | null)[] };
export function layStreets({ up }: Lean, cities: Streets[]) {
  if (up) for (const { x, y, width, z } of cities) z.forEach((yards, i) => {
    const column = x + (i % width), row = y + Math.floor(i / width);
    if (yards !== null && column >= 0 && row >= 0 && column < up.width && row < up.height) up.yards[row * up.width + column] = yards;
  });
}

// Whether a place on the grid has such a street.
export function pavedBy({ steps }: Lean, cities: Streets[]) {
  return (x: number, y: number) => cities.some((c) => {
    const column = Math.floor(x * steps) - c.x, row = Math.floor(y * steps) - c.y;
    return column >= 0 && column < c.width && (c.z[row * c.width + column] ?? null) !== null;
  });
}

// The path colour by level, as the addon's Style.lua has it: the item
// qualities, a band every ten levels.
export const BANDS = ["#ffffff", "#1fff00", "#4099ff", "#b45cf0", "#ff8000", "#e6cc80"];
export const bandOf = (level: number) => Math.min(BANDS.length - 1, Math.floor(level / 10));

export type Mark = { kind: "lvl" | "die" | "in"; x: number; y: number; at: number; t: number; level: number; title: string };
// An unbroken stretch of one colour: points from..to (both counted).
export type Run = { from: number; to: number; band: number; flight: boolean; ghost: boolean; inside?: boolean; ride?: boolean };       // inside: under the land; ride: on a boat, with no line
// A crossing by boat or zeppelin, between two points of the path.
export type Crossing = { from: number; to: number };
export type Journey = {
  x: Float64Array;
  y: Float64Array;
  t: Float64Array;      // when, Unix seconds
  clock: Float64Array;  // the replay's clock, seconds: standing still and time away cut short
  runs: Run[];
  crossings: Crossing[];
  marks: Mark[];
  levels: { level: number; t: number; at: number }[];   // at: on the clock
};

// What the replay gives a pause on the road, a jump between segments and a
// crossing, in the clock's seconds. A long journey plays hundreds of them a
// second, so a crossing needs many to be seen at all.
const LONGEST_STEP = 12;
const JUMP = 60;
const CROSSING = 1200;

export function build(world: World, saved: Saved): Journey {
  const x: number[] = [], y: number[] = [], t: number[] = [], clock: number[] = [];
  const runs: Run[] = [], crossings: Crossing[] = [];
  const ups = saved.events.filter((e) => e.k === "lvl" && e.level);
  let up = 0;
  // Before the first level up seen the character was a level below it.
  let level = ups.length > 0 ? Math.max(1, ups[0].level! - 1) : saved.level;
  let now = 0;
  for (const s of saved.segments) {
    let place = toFlat(world, s.c, s.x, s.y);
    if (!place) continue;
    const first = x.length;
    if (first > 0) {
      const boat = s.j === "b";
      now += boat ? CROSSING : JUMP;
      if (boat) crossings.push({ from: first - 1, to: first });
    }
    let run: Run | null = null;
    const point = (time: number, at: [number, number]) => {
      while (up < ups.length && ups[up].t <= time) level = ups[up++].level!;
      const i = x.length;
      x.push(at[0]); y.push(at[1]); t.push(time); clock.push(now);
      const band = bandOf(level);
      if (!run || run.band !== band) {
        // The new colour starts where the old one ends, so there is no gap.
        run = { from: run ? i - 1 : i, to: i, band, flight: s.m === "t", ghost: s.m === "g" };
        runs.push(run);
      }
      run.to = i;
    };
    let [time, north, west] = [s.t, s.x, s.y];
    point(time, place);
    for (const step of s.d ? s.d.split(";") : []) {
      const [dt, dx, dy] = step.split(",").map(Number);
      if (!Number.isFinite(dt) || !Number.isFinite(dx) || !Number.isFinite(dy)) continue;
      time += dt; north += dx; west += dy;
      now += Math.min(Math.max(dt, 0), LONGEST_STEP);
      place = toFlat(world, s.c, north, west)!;
      point(time, place);
    }
  }

  const starts = new Uint8Array(x.length);
  runs.forEach((r, n) => {
    if (n === 0 || r.from !== runs[n - 1].to) starts[r.from] = 1;
  });
  const under = world.lean ? lift(world, x, y, t, runs, crossings, starts) : null;
  if (!under) {
    const rides = new Uint8Array(x.length);
    ways(rides, x, y, t, starts, crossings);
    split(runs, (i) => rides[i] * 2);
  }
  const times = Float64Array.from(t), clocks = Float64Array.from(clock);
  const clockAt = (time: number) => clocks[Math.max(0, lastAt(times, time))] ?? 0;
  const marks: Mark[] = [], levels: Journey["levels"] = [];
  let at = ups.length > 0 ? Math.max(1, ups[0].level! - 1) : saved.level;
  levels.push({ level: at, t: t[0] ?? 0, at: 0 });
  for (const e of saved.events) {
    if (e.k === "lvl") {
      at = e.level!;
      levels.push({ level: at, t: e.t, at: clockAt(e.t) });
    }
    const place = toGrid(world, e.c, e.x, e.y);
    if (!place) continue;
    // One reached inside a mountain is where the road was then, not on its top.
    const i = under ? lastAt(times, e.t) : -1;
    if (i >= 0 && under![i] && Math.abs(x[i] - place[0]) < 0.1) place[1] = y[i];
    const title = e.k === "lvl" ? `Reached level ${e.level}`
      : e.k === "in" ? `Entered ${e.what ?? "a dungeon"}`
      : e.by === "world" ? `Died: ${e.what ?? "the world"}`
      : e.what ? `Killed by ${e.what}` : "Died";
    marks.push({ kind: e.k, x: place[0], y: place[1], at: clockAt(e.t), t: e.t, level: at, title });
  }
  return { x: Float64Array.from(x), y: Float64Array.from(y), t: times, clock: clocks, runs, crossings, marks, levels };
}

// Raises a road onto the leaning ground, or down to the floor under it that it was on (under.ts), and parts its runs
// where it goes in and comes out. Gives whether each point is inside.
function lift(world: World, x: number[], y: number[], t: number[], runs: Run[], crossings: Crossing[], starts: Uint8Array): Uint8Array {
  const flying = new Uint8Array(x.length);
  for (const r of runs) if (r.flight) flying.fill(1, r.from, r.to + 1);
  const { z, inside } = levels(world.lean!, world.lean!.floors, x, y, t, starts, flying);
  const except = inside.map((v, i) => v | flying[i]), rides = ridden(world.lean!, x, y, z, t, starts, except);
  ways(rides, x, y, t, starts, crossings);
  for (let i = 0; i < y.length; i++) y[i] = leant(world, x[i], y[i], z[i]);
  split(runs, (i) => (rides[i] ? 2 : inside[i]));
  return inside;
}
// The way to each crossing and on from it, by boat or zeppelin.
function ways(rides: Uint8Array, x: number[], y: number[], t: number[], starts: Uint8Array, crossings: Crossing[]) {
  for (const c of crossings) {
    crossed(rides, x, y, t, starts, c.from, -1);
    crossed(rides, x, y, t, starts, c.to, 1);
  }
}
// Parts runs where how a point was come to changes: 0 over the land, 1 under it, 2 on a boat.
function split(runs: Run[], how: (i: number) => number) {
  const parted = runs.flatMap((r) => {
    const out: Run[] = [];
    for (let from = r.from; from < r.to || out.length === 0; ) {
      const within = how(Math.min(from + 1, r.to));
      let to = Math.min(from + 1, r.to);
      while (to < r.to && how(to + 1) === within) to++;
      out.push({ ...r, from, to, inside: within === 1, ride: within === 2 });
      from = to;
      if (to >= r.to) break;
    }
    return out;
  });
  runs.splice(0, runs.length, ...parted);
}

// On a phone held upright the whole world is a small strip across the middle: there a map opens on the continent a place is on.
// above and below: the pixels the page's panels cover.
export function landAround(world: World, at: { x: number; y: number }, { width, height }: { width: number; height: number }, above = 90, below = 110) {
  if (width > height * 0.8) return null;
  const zones = world.zones.flatMap((z) => {
    const place = toGrid(world, z.c, z.x, z.y);
    return place ? [{ c: z.c, x: place[0], y: place[1] }] : [];
  });
  const off = (z: { x: number; y: number }) => Math.hypot(z.x - at.x, z.y - at.y), near = zones.reduce((a, b) => (off(a) < off(b) ? a : b));
  const own = zones.filter((z) => z.c === near.c), xs = own.map((z) => z.x), ys = own.map((z) => z.y);
  const [x0, y0, x1, y1] = [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)];
  const scale = Math.min(width / (x1 - x0 + 6), (height - above - below) / (y1 - y0 + 7));
  return { x: (x0 + x1) / 2, y: (y0 + y1) / 2 + (below - above) / 2 / scale, scale };
}

// The index of the last value at or before v in a rising list, -1 if none.
export function lastAt(list: ArrayLike<number>, v: number): number {
  let lo = -1, hi = list.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (list[mid] <= v) lo = mid;
    else hi = mid - 1;
  }
  return lo;
}

// The points of from..to needed for a line never further than off from the
// real one (Douglas-Peucker), both ends kept.
export function thin(x: ArrayLike<number>, y: ArrayLike<number>, from: number, to: number, off: number): number[] {
  if (to - from < 2) return to > from ? [from, to] : [from];
  const keep = new Uint8Array(to - from + 1);
  keep[0] = keep[to - from] = 1;
  const todo: [number, number][] = [[from, to]];
  while (todo.length > 0) {
    const [a, b] = todo.pop()!;
    const ax = x[a], ay = y[a], dx = x[b] - ax, dy = y[b] - ay, length = dx * dx + dy * dy;
    let worst = off * off, split = -1;
    for (let i = a + 1; i < b; i++) {
      const u = length > 0 ? Math.max(0, Math.min(1, ((x[i] - ax) * dx + (y[i] - ay) * dy) / length)) : 0;
      const ex = ax + u * dx - x[i], ey = ay + u * dy - y[i], d = ex * ex + ey * ey;
      if (d > worst) { worst = d; split = i; }
    }
    if (split >= 0) {
      keep[split - from] = 1;
      todo.push([a, split], [split, b]);
    }
  }
  const out: number[] = [];
  for (let i = 0; i < keep.length; i++) if (keep[i]) out.push(from + i);
  return out;
}

// "7d 9h", "3h 20m", "12m".
export function duration(seconds: number): string {
  const m = Math.floor(seconds / 60), h = Math.floor(m / 60), d = Math.floor(h / 24);
  return d > 0 ? `${d}d ${h % 24}h` : h > 0 ? `${h}h ${m % 60}m` : `${m}m`;
}
