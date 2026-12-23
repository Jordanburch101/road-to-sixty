// The world timeline's files (apps/server/src/timeline.ts makes them each night), as
// plain functions: a journey as a nameless trail, and every trail as what
// the website loads. A trail holds a class, its level ups, when it was
// played and where it was, and nothing else: never a name, realm, guild,
// GUID, stamp or account.

import { packed } from "./columns";

export const LAUNCH = Date.UTC(2026, 10, 4, 23) / 1000;   // Forever's, as apps/web/src/countdown.ts
export const TICK = 2, STEP = 2;                  // the seconds and the yards of one unit in the files
const FINE = 6, LIGHT = 30;                       // how many yards a trail's line may be from the road, in full and in the light file
const PACE = 300;                                 // seconds: a point at least this often, so it moves as it was played
// The home page's small copy: coarser units, lines and pace, as it shows the whole world at once, and only so many
// points, so it stays small however many play. Trails are added in any order, so those it has are any.
const HOME = { tick: 60, step: 30, yards: 100, pace: 1800, points: 450_000 };
const DAY = 24 * 3600;
export const PATCH = 4 * (1600 / 3);              // the yards of a patch's side: 4 of the game's map tiles
// What the cached trails are made by. Raise it when trailOf or a number above changes, and every one is made again.
export const FORMAT = 1;
const CLASSES = ["DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR"];

type Point = [t: number, north: number, west: number];    // in TICKs since launch and STEPs
// An unbroken walk on one continent. Its points after the first are "time,north,west" from the one before, joined by ";".
type Run = { c: number; t: number; x: number; y: number; d: string };
export type Trail = { k: string; l: [number, number][]; o: [number, number][]; p: Run[] };

// The points needed for a line never further than `yards` from the road, and one each `pace` seconds.
function thinned(p: Point[], yards: number, pace = PACE): Point[] {
  const keep = new Uint8Array(p.length), most = (yards / STEP) ** 2;
  keep[0] = keep[p.length - 1] = 1;
  const todo: [number, number][] = [[0, p.length - 1]];
  while (todo.length > 0) {
    const [a, b] = todo.pop()!, [, ax, ay] = p[a]!, dx = p[b]![1] - ax, dy = p[b]![2] - ay, length = dx * dx + dy * dy;
    let worst = most, split = -1;
    for (let i = a + 1; i < b; i++) {
      const [, x, y] = p[i]!, u = length > 0 ? Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / length)) : 0;
      const d = (ax + u * dx - x) ** 2 + (ay + u * dy - y) ** 2;
      if (d > worst) [worst, split] = [d, i];
    }
    if (split >= 0) {
      keep[split] = 1;
      todo.push([a, split], [split, b]);
    }
  }
  let last = -Infinity;
  return p.filter((q, i) => (keep[i] || q[0] - last > pace / TICK) && ((last = q[0]), true));
}

const steps = (p: Point[]) => p.slice(1).map((q, i) => q.map((v, n) => v - p[i]![n]!).join(",")).join(";");
const runOf = (c: number, p: Point[]): Run => ({ c, t: p[0]![0], x: p[0]![1], y: p[0]![2], d: steps(p) });
function pointsOf(r: Run): Point[] {
  const out: Point[] = [[r.t, r.x, r.y]];
  let [t, x, y] = out[0]!;
  for (const step of r.d ? r.d.split(";") : []) {
    const [dt, dx, dy] = step.split(",").map(Number) as Point;
    out.push([(t += dt), (x += dx), (y += dy)]);
  }
  return out;
}

// A trail for the home page: its walks that go on where the last ended made one, and all in HOME's units.
function small(trail: Trail): { trail: Trail; points: number } {
  const coarse = (t: number) => Math.round((t * TICK) / HOME.tick), walks: { c: number; p: Point[] }[] = [];
  for (const r of trail.p) {
    const p = pointsOf(r), last = walks.at(-1), [, x, y] = last?.p.at(-1) ?? [0, Infinity, Infinity];
    if (last?.c === r.c && Math.hypot(p[0]![1] - x, p[0]![2] - y) * STEP < HOME.yards) last.p.push(...p);
    else walks.push({ c: r.c, p });
  }
  let points = 0;
  const p = walks.map((w) => {
    const all = thinned(w.p, HOME.yards, HOME.pace).map(([t, x, y]): Point => [coarse(t), Math.round((x * STEP) / HOME.step), Math.round((y * STEP) / HOME.step)]);
    const few = all.filter(([t], i) => i === 0 || t > all[i - 1]![0]);
    points += few.length;
    return runOf(w.c, few);
  });
  return { trail: { k: trail.k, l: trail.l.map(([t, l]) => [coarse(t), l]), o: trail.o.map(([a, b]) => [coarse(a), coarse(b)]), p }, points };
}

const tick = (t: number) => Math.round((t - LAUNCH) / TICK);

// A trail from runner.lua's "trail" lines, from launch on and not cut at its
// end, so it can be kept until the journey changes. Null for a journey with
// nothing since launch.
export function trailOf(text: string, known: string | null): Trail | null {
  let k = known ?? "", from: number | null = null;
  const levels: [number, number][] = [], o: [number, number][] = [], p: Run[] = [];
  for (const line of text.split("\n")) {
    const [word, ...v] = line.trim().split(" "), n = v.map(Number);
    if (word === "class") k ||= v[0]!;
    else if (word === "level" && n[1]! >= 1 && n[1]! <= 60) levels.push([n[0]!, n[1]!]);
    else if (word === "from") from = n[0]!;
    else if (word === "to" && from !== null) {
      const a = Math.max(from, LAUNCH);
      if (n[0]! > a) o.push([tick(a), tick(n[0]!)]);
      from = null;
    } else if (word === "run") {
      let [, t, x, y] = n as [number, number, number, number];
      const points: Point[] = [];
      // One point a tick at most, so a run's points are in order by their time alone.
      const add = () => {
        if (t >= LAUNCH && tick(t) > (points.at(-1)?.[0] ?? -1)) points.push([tick(t), Math.round(x / STEP), Math.round(y / STEP)]);
      };
      add();
      for (const step of v[4] ? v[4].split(";") : []) {
        const [dt, dx, dy] = step.split(",").map(Number) as Point;
        if (!Number.isFinite(dt + dx + dy)) continue;
        t += dt;
        x += dx;
        y += dy;
        add();
      }
      if (points.length > 0) p.push(runOf(n[0]!, thinned(points, FINE)));
    }
  }
  if (!CLASSES.includes(k) || p.length === 0 || o.length === 0) return null;
  // Each level once, when it was first seen, and never going down.
  const l: [number, number][] = [];
  for (const [t, level] of levels.sort((a, b) => a[0] - b[0] || a[1] - b[1])) if (!l.length || level > l.at(-1)![1]) l.push([Math.max(0, tick(t)), level]);
  o.sort((a, b) => a[0] - b[0]);
  p.sort((a, b) => a.t - b.t);
  return { k, l: l.length > 0 ? l : [[o[0]![0], 1]], o, p };
}

// home: some of the characters, for the home page, with how many there were
// of everyone, and how many at 60, by the end of each day since launch.
// light and home are as columns.ts has them, the patches JSON.
export type Files = { light: Uint8Array<ArrayBuffer>; home: Uint8Array<ArrayBuffer>; patches: Map<string, string> };

// Puts trails together into the light file, every trail within LIGHT yards,
// and a patch file for each part of the world with the points the light one
// leaves out, so zooming in loads only what is in view. A trail is added
// and let go of, so they never all need to be held at once.
// until: the last moment shown, in Unix seconds. simulated: how many of them are made up, for trial data.
export function timelineFiles(until: number, simulated = 0) {
  const end = tick(until), characters: Trail[] = [], patches = new Map<string, string[]>();
  const begun: number[] = [], sixty: number[] = [], home: Trail[] = [];
  let homePoints = 0;
  let run = 0;                          // counts the light file's runs in order, which is how a patch names them
  return {
    add(trail: Trail): boolean {
      if (!trail.o.some(([a]) => a < end) || !trail.p.some((r) => r.t <= end)) return false;
      const o = trail.o.filter(([a]) => a < end).map(([a, b]): [number, number] => [a, Math.min(b, end)]), p: Run[] = [];
      for (const r of trail.p) {
        const all = pointsOf(r).filter(([t]) => t <= end);
        if (all.length === 0) continue;
        const few = thinned(all, LIGHT), shown = new Set(few.map(([t]) => t)), parts = new Map<string, Point[]>();
        p.push(runOf(r.c, few));
        for (const q of all) {
          if (shown.has(q[0])) continue;
          const key = `${r.c}_${Math.floor((q[1] * STEP) / PATCH)}_${Math.floor((q[2] * STEP) / PATCH)}`, part = parts.get(key);
          if (part) part.push(q);
          else parts.set(key, [q]);
        }
        for (const [key, points] of parts) {
          const { t, x, y, d } = runOf(r.c, points), line = JSON.stringify([run, t, x, y, d]), patch = patches.get(key);
          if (patch) patch.push(line);
          else patches.set(key, [line]);
        }
        run++;
      }
      const shown: Trail = { k: trail.k, l: trail.l.filter(([t], i) => i === 0 || t <= end), o, p };
      characters.push(shown);
      begun.push(o[0]![0]);
      const reached = shown.l.find(([, level]) => level === 60);
      if (reached) sixty.push(reached[0]);
      if (homePoints < HOME.points) {
        const s = small(shown);
        home.push(s.trail);
        homePoints += s.points;
      }
      return true;
    },
    done: (): Files => ({
      home: packed({
        launch: LAUNCH, until: Math.floor((end * TICK) / HOME.tick), tick: HOME.tick, step: HOME.step, simulated, characters: home,
        days: Array.from({ length: Math.ceil((end * TICK) / DAY) }, (_, i) => [begun, sixty].map((list) => list.filter((t) => t * TICK < (i + 1) * DAY).length)),
      }),
      light: packed({ launch: LAUNCH, until: end, tick: TICK, step: STEP, simulated, characters }),
      patches: new Map([...patches].map(([key, lines]) => [key, `[${lines.join(",")}]`])),
    }),
    get count() {
      return characters.length;
    },
  };
}
