// Makes the world timeline's trial data (src/views/timeline.astro):
//   bun scripts/map-crowd.ts <roster.json from map-roster.lua> [how many characters]
// Writes public/map/timeline/, which is not committed: the roster's own
// characters, and simulated ones to make up the number. A simulated
// character walks a stretch of a real one's road, moved aside a little, on
// days, hours and at a pace of its own. They are marked, and only for trying
// the page out: nothing here may be shown as players' real journeys.
//
// The files are the ones the server's nightly job makes
// (packages/map/src/timeline.ts).
import { LAUNCH } from "../src/countdown";
import { STEP, TICK, type Trail } from "@road-to-sixty/map/timeline";
import { thin } from "@road-to-sixty/map/journey";
import { writeTimeline } from "./timeline-folder";

const SHAPE = 6, PACE = 300;     // the trail keeps to SHAPE yards of the road, with a point each PACE seconds
const [source, many = "572"] = Bun.argv.slice(2);
type Segment = { m: string; c: number; t: number; x: number; y: number; d: string };
type Own = { class: string; levels: [number, number][]; sessions: [number, number][]; segments: Segment[] };
type Run = Trail["p"][number];

const launch = LAUNCH / 1000;
const own: Own[] = (await Bun.file(source).json()).map((o: Own) => ({ ...o, segments: o.segments.filter((s) => s.c === 0 || s.c === 1) })).filter((o: Own) => o.segments.length > 0);
const until = Math.max(...own.flatMap((o) => o.sessions.map((s) => s[1])));

// The same crowd every time.
let seed = 20261104;
const random = () => {
  seed = (seed * 1664525 + 1013904223) >>> 0;
  return seed / 2 ** 32;
};
const normal = () => Math.sqrt(-2 * Math.log(1 - random())) * Math.cos(2 * Math.PI * random());
const pick = <T>(list: T[]) => list[Math.floor(random() * list.length)]!;
const tick = (t: number) => Math.max(0, Math.round((t - launch) / TICK));

// A road cut to what a crowd needs, as points by run.
type Point = { t: number; x: number; y: number };
function trail(segments: Segment[]) {
  return segments.map((s) => {
    let { t, x, y } = s;
    const all: Point[] = [{ t, x, y }];
    for (const step of s.d ? s.d.split(";") : []) {
      const [dt, dx, dy] = step.split(",").map(Number) as [number, number, number];
      all.push({ t: (t += dt), x: (x += dx), y: (y += dy) });
    }
    const keep = new Set(thin(all.map((p) => p.x), all.map((p) => p.y), 0, all.length - 1, SHAPE));
    let last = -Infinity;
    return { c: s.c, points: all.filter((p, i) => (keep.has(i) || p.t - last > PACE) && ((last = p.t), true)) };
  });
}
function pack(c: number, points: Point[]): Run {
  const at = (p: Point) => [tick(p.t), Math.round(p.x / STEP), Math.round(p.y / STEP)] as const;
  let [t, x, y] = at(points[0]!);
  const run: Run = { c, t, x, y, d: "" };
  // (one point a tick at most, as the server's)
  run.d = points.slice(1).filter((p, i) => tick(p.t) > tick(points[i]!.t)).map((p) => {
    const [nt, nx, ny] = at(p), step = `${nt - t},${nx - x},${ny - y}`;
    [t, x, y] = [nt, nx, ny];
    return step;
  }).join(";");
  return run;
}

const made: Trail[] = own.map((o) => ({
  k: o.class,
  l: o.levels.map(([t, l]) => [tick(t), l]),
  o: o.sessions.map(([a, b]) => [tick(a), tick(b)]),
  p: trail(o.segments).map((r) => pack(r.c, r.points)),
}));

// A road by the time played on it, for others to walk: gaps between sessions gone.
const roads = own.filter((o) => o.segments.reduce((n, s) => n + s.d.length, 0) > 4000).map((o) => {
  const ends = o.sessions, before: number[] = [];
  ends.reduce((sum, [a, b], i) => ((before[i] = sum), sum + b - a), 0);
  const played = (t: number) => {
    let i = ends.length - 1;
    while (i > 0 && ends[i]![0] > t) i--;
    return before[i]! + Math.min(Math.max(0, t - ends[i]![0]), ends[i]![1] - ends[i]![0]);
  };
  return {
    runs: trail(o.segments).map((r) => ({ c: r.c, points: r.points.map((p) => ({ ...p, t: played(p.t) })) })),
    levels: o.levels.map(([t, l]) => [played(t), l] as [number, number]),
    hours: played(Infinity) / 3600,
  };
});
const longest = roads.reduce((a, b) => (b.hours > a.hours ? b : a)), short = roads.filter((r) => r !== longest);
// Shares by class as on the real server in December 2026.
const CLASSES = Object.entries({ DRUID: 75, HUNTER: 74, WARRIOR: 72, MAGE: 67, PALADIN: 65, PRIEST: 61, ROGUE: 58, SHAMAN: 55, WARLOCK: 53 }).flatMap(([k, n]) => Array<string>(n).fill(k));

while (made.length < Number(many)) {
  // Half the real characters never reach level 10; a few play all day.
  const road = random() < 0.22 ? pick(short) : longest;
  const hours = Math.min(road.hours, Math.exp(Math.log(17) + 1.9 * normal())), pace = 0.9 + random() ** 2 * 2.2;
  const start = road === longest && random() < 0.55 ? random() * (road.hours - hours) * 3600 * 0.95 : 0;
  // When it plays: from launch night or some days on, most evenings of its own time zone.
  const begins = random() < 0.35 ? launch + random() * 5400 : launch + Math.min(-Math.log(1 - random()) * 11, 40) * 86400;
  const often = 0.45 + random() * 0.55, zone = pick([-8, -6, -5, 0, 1, 1, 2, 10, 11, 12]), evening = 19 + normal() * 2.5, long = 2 + random() ** 2 * 8;
  const sessions: [number, number][] = [];
  let left = (hours * 3600) / pace;
  for (let day = 0; left > 0 && day < 60; day++) {
    if (day > 0 && random() > often) continue;
    const noon = Math.floor(begins / 86400) * 86400 + day * 86400, from = day === 0 ? begins : noon + (evening - zone + normal() * 1.2) * 3600;
    const length = Math.min(left, Math.max(600, long * 3600 * (0.5 + random())));
    const a = Math.max(from, (sessions.at(-1)?.[1] ?? 0) + 1800), b = Math.min(a + length, until);
    if (a >= until) break;
    sessions.push([a, b]);
    left -= b - a;
  }
  if (sessions.length === 0) continue;
  // Its own line beside the road: a slow wander from side to side.
  const waves = [0, 1, 2, 3].map(() => ({ every: 400 + random() * 5000, turn: random() * 7, x: normal() * 45, y: normal() * 45 }));
  const aside = (t: number, axis: "x" | "y") => waves.reduce((sum, w) => sum + w[axis] * Math.sin((t / w.every) * 2 * Math.PI + w.turn), 0);
  const runs: Run[] = [], levels: [number, number][] = [];
  let walked = start;
  for (const [a, b] of sessions) {
    const to = walked + (b - a) * pace, wall = (t: number) => a + (t - walked) / pace;
    for (const r of road.runs) {
      if (r.points[0]!.t > to || r.points.at(-1)!.t < walked) continue;
      const points = r.points.filter((p) => p.t >= walked && p.t <= to).map((p) => ({ t: wall(p.t), x: p.x + aside(p.t, "x"), y: p.y + aside(p.t, "y") }));
      if (points.length > 0) runs.push(pack(r.c, points));
    }
    walked = to;
  }
  if (runs.length === 0) continue;
  // Levels by its own time played, at the long road's speed.
  const all = (t: number) => {
    let played = 0;
    for (const [a, b] of sessions) {
      if ((t -= b - a) <= 0) return a + (b - a) + t;
      played += b - a;
    }
    return Infinity;
  };
  for (const [t, l] of longest.levels) {
    const when = all(t / pace);
    if (Number.isFinite(when)) levels.push([tick(when), l]);
  }
  made.push({ k: pick(CLASSES), l: levels.length > 0 ? levels : [[tick(sessions[0]![0]), 1]], o: sessions.map(([a, b]) => [tick(a), tick(b)]), p: runs });
}

await writeTimeline("public/map/timeline", made, until, made.length - own.length);
