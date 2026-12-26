// Every character at once (src/views/timeline.astro): the trails decoded, as
// plain functions that can be tested, and a layer of stage.ts that draws them
// at a moment: each character where it was, the way it has just come, and the
// roads everyone has worn into the world until then (worn.ts).
import { createDings } from "./ding";
import { bandOf, BANDS, lastAt, leant, toFlat, type World } from "./journey";
import { crossed, ridden } from "./rides";
import type { Steps } from "./columns";
import { levels as heightsOf } from "./under";
import { inOpened, type Layer, type Stage } from "./stage";
import type { Line } from "./patches";
import { BLOCK, boxesOf, createWorn, outside } from "./worn";

// The timeline's light file (timeline.ts): times in tick seconds since launch, places in step yards.
export type Saved = {
  launch: number;
  until: number;
  tick: number;
  step: number;
  simulated: number;
  characters: { k: string; s?: 1; l: [number, number][]; o: [number, number][]; p: { c: number; t: number; x: number; y: number; d?: string; n?: number }[] }[];
  steps?: Steps;                // the runs' steps, n of them each; or each has its own as text, in d
};
export type Character = {
  class: string;
  t: Float64Array;              // seconds since launch
  x: Float32Array;              // on the grid
  y: Float32Array;
  starts: Uint8Array;           // 1 where a run starts: the road jumped here
  runs: { id: number; c: number }[];    // the runs, in order: their number in the files, and their continent
  bands: Uint8Array;            // the colour of its level at each point (BANDS)
  down?: Float32Array;          // on a ground that leans, how far down each is seen from straight above
  inside?: Uint8Array;          // and 1 where it is under the land, 2 where it came by boat, which has no line
  boxes: Float32Array;          // the box around each block of points (worn.ts)
  levels: [number, number][];   // [when, level], from its first seen
  sessions: [number, number][];
};

// Reads the whole numbers of "1,-2,3;4,5,-6", one at a time. There are
// millions: split() and Number() took two seconds over them.
function numbers(text: string, each: (a: number, b: number, c: number) => void) {
  let n = 0, sign = 1, a = 0, b = 0, field = 0;
  for (let i = 0; i <= text.length; i++) {
    const code = i < text.length ? text.charCodeAt(i) : 59;
    if (code >= 48 && code <= 57) n = n * 10 + code - 48;
    else if (code === 45) sign = -1;
    else {
      if (field === 0) a = n * sign;
      else if (field === 1) b = n * sign;
      else if (code === 59) each(a, b, n * sign);
      field = code === 59 ? 0 : field + 1;
      n = 0;
      sign = 1;
    }
  }
}

export function decode(world: World, saved: Saved): Character[] {
  const work = decoding(world, saved);
  for (;;) {
    const { done, value } = work.next();
    if (done) return value;
  }
}
// The same a piece at a time, for a page that must go on being drawn.
export async function decodeInPieces(world: World, saved: Saved, pause: () => Promise<void>, tell: (share: number) => void): Promise<Character[]> {
  const work = decoding(world, saved);
  let count = 0, until = performance.now() + 10;
  for (;;) {
    const { done, value } = work.next();
    if (done) return value;
    tell(++count / saved.characters.length);
    if (performance.now() < until) continue;
    await pause();
    until = performance.now() + 10;
  }
}
export function* decoding(world: World, saved: Saved): Generator<void, Character[]> {
  const { tick, step, steps } = saved, out: Character[] = [];
  let taken = 0;                // of the steps, by the runs before
  let id = 0;                   // counts every run in the file, as the patches name them
  for (const c of saved.characters) {
    yield;
    const runs: Character["runs"] = [], t: number[] = [], x: number[] = [], y: number[] = [], starts: number[] = [];
    for (const run of c.p) {
      const number = id++, from = taken, to = (taken += run.n ?? 0);
      // A run stays on one continent, so its corner and one step place every point of it.
      const corner = toFlat(world, run.c, 0, 0), one = toFlat(world, run.c, step, step);
      if (!corner || !one) continue;
      runs.push({ id: number, c: run.c });
      const [x0, y0] = corner, byWest = one[0] - x0, byNorth = one[1] - y0;
      let [rt, rx, ry] = [run.t, run.x, run.y];
      const put = (first: number) => {
        t.push(rt * tick);
        const across = x0 + ry * byWest, down = y0 + rx * byNorth;
        x.push(across);
        y.push(down);
        starts.push(first);
      };
      put(1);
      if (steps) for (let i = from; i < to; i++) {
        rt += steps.t[i];
        rx += steps.x[i];
        ry += steps.y[i];
        put(0);
      }
      else if (run.d) numbers(run.d, (dt, dx, dy) => {
        rt += dt;
        rx += dx;
        ry += dy;
        put(0);
      });
    }
    if (t.length === 0) continue;
    const at = (pairs: [number, number][], both: boolean) => pairs.map(([a, b]): [number, number] => [a * tick, both ? b * tick : b]);
    const levels = at(c.l, false);
    out.push({ class: c.k, runs, levels, sessions: at(c.o, true), ...road(world, levels, t, x, y, starts, runs) });
  }
  return out;
}

function road(world: World, levels: Character["levels"], t: number[], x: number[], y: number[], starts: number[], runs: Character["runs"], before?: Character) {
  // the way to another continent and on from it, by boat or zeppelin
  function ways(inside: Uint8Array, flat: ArrayLike<number>) {
    for (let i = 0, run = -1; i < flat.length; i++) {
      if (!starts[i] || ++run === 0 || runs[run].c === runs[run - 1].c) continue;
      crossed(inside, x, flat, t, starts, i - 1, -1, 2);
      crossed(inside, x, flat, t, starts, i, 1, 2);
    }
  }
  // (y as seen from straight above, until its heights are known)
  let lifted = {};
  if (world.lean) {
    const down = Float32Array.from(y), inside = new Uint8Array(y.length), over = new Array<number>(y.length);
    // (in numbers' own arrays, of which a part is no copy)
    const X = Float64Array.from(x), Y = Float64Array.from(y), T = Float64Array.from(t), S = Uint8Array.from(starts);
    // Run by run, as each is by itself; one with no more points than it had is as it was.
    let was = 0;
    for (let from = 0; from < y.length; ) {
      let to = from + 1, had = was + 1;
      while (to < y.length && !starts[to]) to++;
      if (before?.inside) while (had < before.t.length && !before.starts[had]) had++;
      if (before?.inside && had - was === to - from) {
        for (let i = from; i < to; i++) {
          over[i] = before.y[was + i - from];
          inside[i] = before.inside[was + i - from];
        }
      } else {
        const [px, py, pt, ps] = [X.subarray(from, to), Y.subarray(from, to), T.subarray(from, to), S.subarray(from, to)];
        const run = heightsOf(world.lean, world.lean.floors, px, py, pt, ps);
        const rides = ridden(world.lean, px, py, run.z, pt, ps, run.inside);
        for (let i = from; i < to; i++) {
          over[i] = leant(world, x[i], y[i], run.z[i - from]);
          inside[i] = rides[i - from] ? 2 : run.inside[i - from];
        }
      }
      from = to;
      was = had;
    }
    ways(inside, down);
    lifted = { down, inside };
    y = over;
  } else {
    const inside = new Uint8Array(y.length);
    ways(inside, y);
    lifted = { inside };
  }
  const bands = new Uint8Array(t.length);
  for (let i = 0, l = 0; i < t.length; i++) {
    while (l + 1 < levels.length && levels[l + 1][0] <= t[i]) l++;
    bands[i] = bandOf(levels[l]?.[1] ?? 1);
  }
  return { t: Float64Array.from(t), x: Float32Array.from(x), y: Float32Array.from(y), starts: Uint8Array.from(starts), bands, boxes: boxesOf(x, y), ...lifted };
}

export type Units = Pick<Saved, "tick" | "step">;
// Puts more points of some runs into their characters' roads, each between
// the two it was walked between.
export function refine(world: World, all: Character[], units: Units, lines: Line[]) {
  const work = refining(world, all, units, lines);
  while (!work.next().done);
}
// The same a character at a time, as there are millions of points in a crowded place. Every road stays as it was until
// all of them are done, as what is drawn of them counts their points.
export function* refining(world: World, all: Character[], { tick, step }: Units, lines: Line[]): Generator<void, void> {
  const done: [Character, ReturnType<typeof road>][] = [];
  const more = new Map<number, Line[]>();
  for (const line of lines) more.set(line[0], [...(more.get(line[0]) ?? []), line]);
  for (const c of all) {
    if (!c.runs.some((r) => more.has(r.id))) continue;
    const t: number[] = [], x: number[] = [], y: number[] = [], starts: number[] = [];
    let i = 0;
    for (const run of c.runs) {
      const extra: [number, number, number][] = [];
      for (const [, at, north, west, d] of more.get(run.id) ?? []) {
        let [rt, rx, ry] = [at, north, west];
        const put = () => extra.push([rt * tick, ...toFlat(world, run.c, rx * step, ry * step)!]);
        put();
        if (d) numbers(d, (dt, dx, dy) => {
          rt += dt;
          rx += dx;
          ry += dy;
          put();
        });
      }
      extra.sort((a, b) => a[0] - b[0]);      // (a run through two patches)
      let e = 0;
      do {
        for (; e < extra.length && extra[e][0] < c.t[i] && !c.starts[i]; e++) {
          t.push(extra[e][0]);
          x.push(extra[e][1]);
          y.push(extra[e][2]);
          starts.push(0);
        }
        t.push(c.t[i]);
        x.push(c.x[i]);
        y.push((c.down ?? c.y)[i]);
        starts.push(c.starts[i]);
        i++;
      } while (i < c.t.length && !c.starts[i]);
    }
    done.push([c, road(world, c.levels, t, x, y, starts, c.runs, c)]);
    yield;
  }
  for (const [c, now] of done) Object.assign(c, now);
}

const before = (pairs: [number, number][], t: number) => {
  let lo = -1, hi = pairs.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (pairs[mid][0] <= t) lo = mid;
    else hi = mid - 1;
  }
  return lo;
};
export const levelAt = (c: Character, t: number) => c.levels[Math.max(0, before(c.levels, t))]?.[1] ?? 1;
// Seconds since it last played: 0 while it plays, Infinity before it first did.
export function idleAt(c: Character, t: number): number {
  const i = before(c.sessions, t);
  return i < 0 ? Infinity : Math.max(0, t - c.sessions[i][1]);
}
export function placeAt(c: Character, t: number): { i: number; x: number; y: number } | null {
  const i = lastAt(c.t, t);
  if (i < 0) return null;
  const n = i + 1;
  if (n >= c.t.length || c.starts[n]) return { i, x: c.x[i], y: c.y[i] };
  const part = (t - c.t[i]) / (c.t[n] - c.t[i] || 1);
  return { i, x: c.x[i] + (c.x[n] - c.x[i]) * part, y: c.y[i] + (c.y[n] - c.y[i]) * part };
}
// How many characters are at each level, 1 to 60, and how many are playing.
export function census(all: Character[], t: number) {
  const levels = new Array<number>(61).fill(0);
  let begun = 0, playing = 0, top = 0;
  for (const c of all) {
    const idle = idleAt(c, t);
    if (idle === Infinity) continue;
    begun++;
    if (idle === 0) playing++;
    const level = Math.min(60, levelAt(c, t));
    levels[level]++;
    top = Math.max(top, level);
  }
  return { levels, begun, playing, top };
}

// Drawing ---------------------------------------------------------------------

const HOUR = 3600, DAY = 24 * HOUR;
const TRAIL = 10 * HOUR;                // how far back the way just come shows
const AWAKE = 14 * HOUR;                // how long after playing a character still shows as its icon
const GONE = 5 * DAY;                   // and as a dot
const NEAR = 2;                         // pixels
const PLAIN = 30;                       // under this scale, in the screen's own pixels, ways are drawn without curves while time runs: their points lie so close that none is seen, and launch night has hundreds
const THROUGH = 0.3;                    // how much of a road under the land shows through it

export type Crowd = {
  at: number;                           // seconds since launch
  colour: "level" | "class";
  roads: boolean;                       // whether the roads worn until then show
  levels: boolean;                      // and the levels as they are reached
  followed: Character | null;
  // Told of every view drawn, on the grid, so the detail in it can be loaded; and to be told when it is in.
  look: ((x0: number, y0: number, x1: number, y1: number, scale: number) => void) | null;
  refined(): void;
  // All that shows a level, there; and the roads worn until a moment, in pieces.
  ready: Promise<unknown>;
  warm(to: number, pause: () => Promise<void>, tell: (share: number) => void): Promise<void>;
  nearest(px: number, py: number, reach?: number): { c: Character; x: number; y: number; r: number } | null;
};

export function createCrowd(all: Character[], world: World, base: string, icons: Record<string, HTMLImageElement>, colours: Record<string, string>): { layer: Layer; crowd: Crowd } {
  let spots: { c: Character; x: number; y: number; r: number }[] = [];
  const crowd: Crowd = {
    at: 0,
    colour: "level",
    roads: true,
    levels: true,
    followed: null,
    look: null,
    refined() {
      known = NaN;
      waysKey = "";
      worn.refined();
      under?.refined();
    },
    ready: Promise.resolve(),
    warm: (...how) => worn.warm(...how),
    // reach: how near is near enough, more for a finger than for a pointer
    nearest(px, py, reach = 9) {
      let best = null, near = Infinity;
      for (const s of spots) {
        const far = Math.hypot(s.x - px, s.y - py);
        if (far < Math.max(reach, s.r + 3) && far < near) [best, near] = [s, far];
      }
      return best;
    },
  };

  // Where everyone is and how long idle, worked out once a moment: the map moving under a stopped clock asks for the same.
  let known = NaN, now: { c: Character; idle: number; place: ReturnType<typeof placeAt> }[] = [];
  const everyone = () => {
    if (known !== crowd.at) {
      known = crowd.at;
      now = [];
      for (const c of all) {
        const idle = idleAt(c, crowd.at);
        if (idle < GONE || c === crowd.followed) now.push({ c, idle, place: placeAt(c, crowd.at) });
      }
    }
    return now;
  };
  // The way each has just come, in parts each fainter than the last, on the grid, for a scale and those near it.
  type Way = { c: Character; path: Path2D; strength: number; within: boolean; x: number; y: number; box: [number, number, number, number] };
  let waysAt = NaN, waysKey = "", ways: Way[] = [];
  function waysFor(scale: number): Way[] {
    const fine = 2 ** Math.ceil(Math.log2(scale)), key = `${crowd.at} ${fine}`;
    if (key === waysKey) return ways;
    waysKey = key;
    ways = [];
    const near = (NEAR / fine) ** 2;
    for (const { c, idle, place } of everyone()) {
      if (idle > TRAIL || !place) continue;
      let part = 0, within = c.inside?.[place.i] === 1, lx = place.x, ly = place.y, path = new Path2D(), box: Way["box"] = [lx, ly, lx, ly];
      const add = () => ways.push({ c, path, strength: 0.95 * (1 - part / 5) ** 1.4, within, x: place.x, y: place.y, box });
      path.moveTo(lx, ly);
      for (let i = place.i; i >= 0 && crowd.at - c.t[i] < TRAIL; i--) {
        const x = c.x[i], y = c.y[i], age = Math.floor(((crowd.at - c.t[i]) / TRAIL) * 5), jumps = (i < place.i && c.starts[i + 1] === 1) || c.inside?.[i + 1] === 2;
        const goes = i > 0 && !c.starts[i] ? c.inside?.[i] === 1 : within, last = i === 0 || c.starts[i] === 1 || age > part || goes !== within || c.inside?.[i] === 2;
        if (!jumps && !last && (x - lx) ** 2 + (y - ly) ** 2 < near) continue;
        if (jumps) path.moveTo(x, y);
        else if (last) path.lineTo(x, y);
        else path.quadraticCurveTo(x, y, (x + c.x[i - 1]) / 2, (y + c.y[i - 1]) / 2);
        [lx, ly] = [x, y];
        box = [Math.min(box[0], x), Math.min(box[1], y), Math.max(box[2], x), Math.max(box[3], y)];
        if (age > part || goes !== within) {
          add();
          path = new Path2D();
          path.moveTo(x, y);
          box = [x, y, x, y];
          part = age;
          within = goes;
        }
      }
      add();
    }
    return ways;
  }
  const worn = createWorn(all, world), under = world.lean ? createWorn(all, world, true) : null;
  const tint = (c: Character) => (crowd.colour === "class" ? colours[c.class] : BANDS[bandOf(levelAt(c, crowd.at))]) ?? "#fff";
  const dings = createDings(base);
  crowd.ready = dings.ready;
  let seen = 0;                         // the moment last drawn, to show the levels reached since

  const layer: Layer = {
    place: () => (crowd.followed ? placeAt(crowd.followed, crowd.at) : null),
    // The one followed, where they are under the land: it opens over them.
    within() {
      const c = crowd.followed, at = c && placeAt(c, crowd.at);
      return at && c.inside?.[at.i] === 1 ? at : null;
    },
    stamp: () => `${crowd.at}`,
    lines(ctx, stage) {
      crowd.look?.(...stage.toGrid(0, 0), ...stage.toGrid(stage.size.width, stage.size.height), stage.camera.scale);
      // Under the land a road shows faintly through it, and in full where that is opened.
      if (crowd.roads) {
        worn.draw(ctx, stage, crowd.at);
        under?.draw(ctx, stage, crowd.at, THROUGH);
        if (under) inOpened(ctx, stage, (share) => under.draw(ctx, stage, crowd.at, (1 - THROUGH) * share));
      }
      const open = stage.opened;
      const { camera, toGrid } = stage, { width, height } = stage.size, { scale } = camera;
      const [x0, y0] = toGrid(-20, -20), [x1, y1] = toGrid(width + 20, height + 20), view = { x0, y0, x1, y1 };
      const left = x0 + 20 / scale, top = y0 + 20 / scale;
      ctx.lineJoin = ctx.lineCap = "round";
      const line = Math.min(3.2, 1.5 + Math.max(0, Math.log2(scale / 16)) * 0.35);
      // Under a clock that stands still the ways are the same from frame to frame: kept as paths, and only laid on.
      const same = waysAt === crowd.at;
      waysAt = crowd.at;
      if (same) {
        ctx.save();
        ctx.translate(-left * scale, -top * scale);
        ctx.scale(scale, scale);
        for (const w of waysFor(scale)) {
          if (w.box[0] > x1 || w.box[1] > y1 || w.box[2] < x0 || w.box[3] < y0) continue;
          const at = w.within ? open.find((o) => w.x > o.x0 && w.x < o.x1 && w.y > o.y0 && w.y < o.y1) : undefined;
          ctx.strokeStyle = tint(w.c);
          ctx.lineWidth = (w.c === crowd.followed ? line * 1.7 : line) / scale;
          ctx.globalAlpha = w.strength * (w.within ? THROUGH + (1 - THROUGH) * (at?.share ?? 0) : 1);
          ctx.stroke(w.path);
        }
        ctx.restore();
        ctx.globalAlpha = 1;
        return;
      }
      const plain = scale * stage.size.dpr < PLAIN;
      if (plain) [ctx.lineJoin, ctx.lineCap] = ["bevel", "butt"];
      for (const { c, idle, place: now } of everyone()) {
        if (idle > TRAIL || !now) continue;
        ctx.strokeStyle = tint(c);
        ctx.lineWidth = c === crowd.followed ? line * 1.7 : line;
        // Newest first, in parts each fainter than the last, leaving out the
        // blocks out of view. A point within NEAR pixels of the one before
        // adds nothing to see, and corners are rounded off.
        let part = 0, lx = (now.x - left) * scale, ly = (now.y - top) * scale;
        let within = c.inside?.[now.i] === 1;
        const at = open.find((o) => now.x > o.x0 && now.x < o.x1 && now.y > o.y0 && now.y < o.y1), through = THROUGH + (1 - THROUGH) * (at?.share ?? 0);
        const end = () => {
          ctx.globalAlpha = 0.95 * (1 - part / 5) ** 1.4 * (within ? through : 1);
          ctx.stroke();
        };
        ctx.beginPath();
        ctx.moveTo(lx, ly);
        for (let i = now.i; i >= 0 && crowd.at - c.t[i] < TRAIL; i--) {
          const block = Math.floor(i / BLOCK);
          if (i !== now.i && outside(c.boxes, block, view)) {
            // On from its oldest point, where the block before ends.
            i = block * BLOCK;
            lx = (c.x[i] - left) * scale;
            ly = (c.y[i] - top) * scale;
            ctx.moveTo(lx, ly);
            continue;
          }
          const x = (c.x[i] - left) * scale, y = (c.y[i] - top) * scale, age = Math.floor(((crowd.at - c.t[i]) / TRAIL) * 5);
          const jumps = (i < now.i && c.starts[i + 1] === 1) || c.inside?.[i + 1] === 2, last = i === 0 || c.starts[i] === 1 || age > part || (c.inside !== undefined && c.inside[i] !== (within ? 1 : 0));
          if (!jumps && !last && (x - lx) ** 2 + (y - ly) ** 2 < NEAR * NEAR) continue;
          if (jumps) ctx.moveTo(x, y);
          else if (last) ctx.lineTo(x, y);
          else {
            const mx = (x + (c.x[i - 1] - left) * scale) / 2, my = (y + (c.y[i - 1] - top) * scale) / 2;
            if (plain) ctx.lineTo(mx, my);
            else ctx.quadraticCurveTo(x, y, mx, my);
          }
          [lx, ly] = [x, y];
          const goes = i > 0 && !c.starts[i] ? c.inside?.[i] === 1 : within;       // whether the way on from here, back in time, is under the land
          if (age > part || goes !== within) {
            end();
            ctx.beginPath();
            ctx.moveTo(x, y);
            part = age;
            within = goes;
          }
        }
        end();
      }
      ctx.globalAlpha = 1;
    },
    marks(ctx, stage) {
      const { camera, toScreen } = stage, { width, height } = stage.size, r = Math.min(15, Math.max(7, 5 + 1.7 * Math.log2(camera.scale / 6)));
      spots = [];
      const shown: { c: Character; x: number; y: number; idle: number }[] = [];
      for (const { c, idle, place: now } of everyone()) {
        if (!now) continue;
        const [x, y] = toScreen(now.x, now.y);
        if (x < -20 || y < -20 || x > width + 20 || y > height + 20) continue;
        shown.push({ c, x, y, idle });
      }
      // Those away longest at the bottom, those playing on top.
      shown.sort((a, b) => b.idle - a.idle);
      for (const { c, x, y, idle } of shown) {
        const colour = tint(c);
        if (idle > AWAKE && c !== crowd.followed) {
          ctx.globalAlpha = 0.6 * (1 - idle / GONE) + 0.1;
          ctx.fillStyle = colour;
          ctx.beginPath();
          ctx.arc(x, y, 2, 0, Math.PI * 2);
          ctx.fill();
          continue;
        }
        const size = (idle === 0 ? r : r * 0.8) * (c === crowd.followed ? 1.35 : 1), icon = icons[c.class];
        ctx.globalAlpha = idle === 0 ? 1 : Math.max(0.3, 0.75 - (0.5 * idle) / AWAKE);
        if (icon?.complete) ctx.drawImage(icon, x - size, y - size, size * 2, size * 2);
        ctx.lineWidth = idle === 0 ? 2 : 1.25;
        ctx.strokeStyle = colour;
        ctx.beginPath();
        ctx.arc(x, y, size, 0, Math.PI * 2);
        ctx.stroke();
        spots.push({ c, x, y, r: size });
      }
      ctx.globalAlpha = 1;
      levelUps(ctx, stage, r);
    },
  };

  // Each level reached while it plays. A character's first is the one it was first seen at, not reached.
  function levelUps(ctx: CanvasRenderingContext2D, stage: Stage, r: number) {
    const since = crowd.at - seen, { width, height } = stage.size;
    if (!crowd.levels) dings.clear();
    else if (since > 0 && since < DAY) {
      for (const c of all) {
        const to = before(c.levels, crowd.at);
        for (let i = Math.max(1, before(c.levels, seen) + 1); i <= to; i++) dings.reached(c, c.levels[i][1]);
      }
    } else if (since !== 0) dings.clear();
    seen = crowd.at;
    const showing = dings.draw(ctx, (who) => {
      const at = placeAt(who as Character, crowd.at);
      if (!at) return null;
      const [x, y] = stage.toScreen(at.x, at.y);
      return x < -60 || y < -20 || x > width + 60 || y > height + 120 ? null : [x, y];
    }, r, width);
    if (showing) stage.redraw();
  }

  return { layer, crowd };
}
