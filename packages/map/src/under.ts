// Whether a road went over a mountain or through it. A journey is saved as
// places on the map, without heights, but the game's own buildings say where
// there are floors under the land (scripts/relief/floors.py): Blackrock
// Mountain's walkways, Ironforge, the Undercity, the mines. Near one, a road
// has several levels it could have been on; the one taken is the most likely
// way through all of them together: nobody climbs a cliff at a stride,
// stands on a slope too steep to stand on, or flies along a corridor, and in
// at a gate, where floor and land meet, costs nothing.
import type { Lean } from "./journey";

const YARDS = 1600 / 3;
const NONE: number[] = [];
const COARSE = 8;               // cells a side of the blocks that say at once whether any floor is near
const NEAR = 1;                 // cells round a place whose floors count as under it
const STEEP = 1.2;              // the rise a yard past which the game lets nobody walk (50 degrees)
const LIFT = 4;                 // the most a jump between levels costs: a lift, a fall, a portal

// What each odd thing costs a way. A floor is a little likelier than the land over it: a road that keeps just above a
// tunnel all along its length is in it; in a city under ruins (home) more so.
const COST = { climb: 0.06, steep: 0.7, flying: 2, floor: -0.1, home: -0.3, between: 0.35 };

export type Floors = {
  width: number;                // cells across the table, seen from straight above
  cells: number;                // a grid tile
  at: Uint32Array;              // each floor's cell, in order, and its height in half yards
  z: Int16Array;
  rows: Uint32Array;            // where each row of cells starts in those, and one more
  near: Uint8Array;             // by block: 1 where there is a floor in it or beside it
  across: number;               // blocks across
  close: Uint32Array;           // a bit for every two by two cells: whether a floor counts as under a place there
  pairs: number;                // of those across
  homes: [number, number, number, number][];     // where people live under the ground: x0, y0, x1, y1 on the grid
  known: Map<number, number[]>; // the heights under a cell, once looked up: roads run over the same ones again and again
};

// paved: where a city's streets are (journey.ts), whose floors are the ones to walk on. What lies under those is the city's own
// underside, and roads through it would all be taken for tunnels.
export function readFloors(buffer: ArrayBuffer, { width, cells, homes = [] }: { width: number; cells: number; homes?: Floors["homes"] }, paved?: (x: number, y: number) => boolean): Floors {
  const count = new Uint32Array(buffer, 0, 1)[0];
  let at = new Uint32Array(buffer, 4, count), z = new Int16Array(buffer, 4 + count * 4, count);
  if (paved) {
    const kept = new Uint8Array(count);
    at.forEach((cell, i) => (kept[i] = paved(((cell % width) + 0.5) / cells, (Math.floor(cell / width) + 0.5) / cells) ? 0 : 1));
    [at, z] = [at.filter((_, i) => kept[i] === 1), z.filter((_, i) => kept[i] === 1)];
  }
  const across = Math.ceil(width / COARSE) + 1, down = Math.ceil(at.length > 0 ? at[at.length - 1] / width / COARSE : 0) + 3, near = new Uint8Array(across * down);
  for (const cell of at) {
    const i = Math.floor((cell % width) / COARSE), j = Math.floor(cell / width / COARSE);
    for (let v = Math.max(0, j - 1); v <= j + 1; v++) for (let u = Math.max(0, i - 1); u <= i + 1; u++) near[v * across + u] = 1;
  }
  const rows = new Uint32Array(at.length > 0 ? Math.floor(at[at.length - 1] / width) + 2 : 1);
  for (let i = 0, r = 0; r < rows.length; r++) {
    while (i < at.length && at[i] < r * width) i++;
    rows[r] = i;
  }
  const pairs = (width >> 1) + 1, close = new Uint32Array(Math.ceil((pairs * (rows.length + 2 * NEAR + 2)) / 2 / 32) + 1);
  for (const cell of at) {
    const c = cell % width, r = Math.floor(cell / width);
    for (let v = Math.max(0, r - NEAR) >> 1; v <= (r + NEAR) >> 1; v++) for (let u = Math.max(0, c - NEAR) >> 1; u <= (c + NEAR) >> 1; u++) {
      const bit = v * pairs + u;
      close[bit >> 5] |= 1 << (bit & 31);
    }
  }
  return { width, cells, at, z, rows, near, across, close, pairs, homes, known: new Map() };
}

// The heights under a place, one for each floor over another; the nearest cell's of each.
function under(f: Floors, x: number, y: number): number[] {
  const c = Math.floor(x * f.cells), r = Math.floor(y * f.cells), known = f.known.get(r * f.width + c);
  if (known) return known;
  const found: [number, number][] = [];
  for (let row = Math.max(0, r - NEAR); row <= r + NEAR && row + 1 < f.rows.length; row++) {
    const from = row * f.width + c - NEAR, to = from + 2 * NEAR;
    let lo = f.rows[row], hi = f.rows[row + 1];
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (f.at[mid] < from) lo = mid + 1;
      else hi = mid;
    }
    for (; f.at[lo] <= to; lo++) {
      const aside = f.at[lo] - from - NEAR;
      found.push([(row - r) ** 2 + aside ** 2, f.z[lo] / 2]);
    }
  }
  if (found.length > 1) found.sort((a, b) => a[0] - b[0]);
  const out: number[] = [];
  for (const [, z] of found) if (!out.some((o) => Math.abs(o - z) < 5)) out.push(z);
  f.known.set(r * f.width + c, out);
  return out;
}

// The states a road could have been in, point after point, in columns: millions of small objects took most of the time.
// from: the state of the point before that the cheapest way to this one came by.
type States = { z: Float64Array; cost: Float64Array; floor: Uint8Array; from: Int32Array };
const states = (n: number): States => ({ z: new Float64Array(n), cost: new Float64Array(n), floor: new Uint8Array(n), from: new Int32Array(n) });
let s = states(4096);           // (one for all roads: there are tens of thousands, most of them short)

// The height of each point of a road, and whether it is under the land there. x and y are its places on the grid seen
// from straight above, t when; starts marks the points it jumped to; flying, if known, those in the air.
export function levels(lean: Lean, f: Floors | undefined, x: ArrayLike<number>, y: ArrayLike<number>, t: ArrayLike<number>, starts: ArrayLike<number>, flying?: ArrayLike<number>) {
  const n = x.length, z = new Float32Array(n), inside = new Uint8Array(n), step = 1 / lean.steps;
  // What has been gathered of a way: its states, where each point's begin, and the point it starts at.
  let many = 0, first = 0;
  const begins: number[] = [];
  // The likeliest way through it, from its last point back.
  function settle() {
    if (begins.length === 0) return;
    const last = begins.length - 1;
    let k = begins[last];
    for (let j = k + 1; j < many; j++) if (s.cost[j] < s.cost[k]) k = j;
    for (let i = last; i >= 0; i--) {
      z[first + i] = s.z[k];
      inside[first + i] = s.floor[k];
      k = s.from[k];
    }
    begins.length = many = 0;
  }
  // One more state of point i, its last yet, with the cheapest way to it from those of the point before: a to b.
  function add(height: number, floor: 0 | 1, cost: number, i: number, a: number, b: number) {
    if (many === s.cost.length) {
      const more = states(many * 2);
      more.z.set(s.z);
      more.cost.set(s.cost);
      more.floor.set(s.floor);
      more.from.set(s.from);
      s = more;
    }
    let best = b > a ? Infinity : 0, from = a;
    if (b > a) {
      const free = 8 + far(i) * 1.2;
      for (let j = a; j < b; j++) {
        const climb = height - s.z[j], over = Math.max(0, Math.abs(climb) - free) * (climb < 0 ? 0.5 : 1);
        const way = s.cost[j] + (floor || s.floor[j] ? Math.min(LIFT, over * COST.climb) : 0);
        if (way < best) {
          best = way;
          from = j;
        }
      }
    }
    s.z[many] = height;
    s.floor[many] = floor;
    s.cost[many] = cost + best;
    s.from[many++] = from;
  }
  // (by hand: Math.hypot is many times slower)
  const far = (i: number) => Math.sqrt((x[i] - x[i - 1]) ** 2 + (y[i] - y[i - 1]) ** 2) * YARDS;
  for (let i = 0; i < n; i++) {
    const land = heightAt(lean, x[i], y[i]);
    z[i] = land;
    if (!f) continue;
    if (starts[i]) settle();
    const before = begins.length > 0 ? begins[begins.length - 1] : 0, end = many;       // the states of the point before
    if (f.near[Math.floor((y[i] * f.cells) / COARSE) * f.across + Math.floor((x[i] * f.cells) / COARSE)] !== 1) {
      // Out on open land, which is where the way before it must have come out.
      if (begins.length > 0) {
        begins.push(many);
        add(land, 0, 0, i, before, end);
        settle();
      }
      continue;
    }
    const bit = (Math.floor(y[i] * f.cells) >> 1) * f.pairs + (Math.floor(x[i] * f.cells) >> 1);
    const floors = (f.close[bit >> 5] >>> (bit & 31)) & 1 ? under(f, x[i], y[i]) : NONE;
    // No floor just here, and it was on none: it is on the land, whatever lies near.
    if (floors.length === 0) {
      let some = false;
      for (let j = before; j < end && !some; j++) some = s.floor[j] === 1;
      if (!some) {
        settle();
        continue;
      }
    }
    let a = before, b = end;
    if (begins.length === 0) {
      first = i;
      if (i > 0 && !starts[i]) {
        first = i - 1;
        begins.push(0);
        add(z[i - 1], 0, 0, i - 1, 0, 0);
        [a, b] = [0, 1];
      }
    }
    const took = i > 0 ? t[i] - t[i - 1] : 0, gone = i > 0 ? far(i) : 0, air = flying ? flying[i] === 1 : gone > 40 && took > 0 && gone / took > 16;
    const steep = !air && Math.sqrt((heightAt(lean, x[i] + step, y[i]) - heightAt(lean, x[i] - step, y[i])) ** 2 + (heightAt(lean, x[i], y[i] + step) - heightAt(lean, x[i], y[i] - step)) ** 2) / (2 * step * YARDS) > STEEP;
    let home = false;
    if (floors.length > 0) for (const h of f.homes) if (x[i] >= h[0] && x[i] <= h[2] && y[i] >= h[1] && y[i] <= h[3]) home = true;
    const here = many;
    begins.push(here);
    add(land, 0, steep ? COST.steep : 0, i, a, b);
    for (const h of floors) if (h < land - 5) add(h, 1, (home ? COST.home : COST.floor) + (air ? COST.flying : 0), i, a, b);
    // Between floors, as over a cavern's lava where its bridge is a chain: on at the height it had.
    if (!air) for (let j = a; j < b; j++) {
      if (!s.floor[j] || s.z[j] >= land - 5) continue;
      let taken = false;
      for (let k = here; k < many && !taken; k++) taken = s.floor[k] === 1 && Math.abs(s.z[k] - s.z[j]) < 12;
      if (!taken) add(s.z[j], 1, COST.between, i, a, b);
    }
  }
  settle();
  return { z, inside };
}

// The land's height, between the four samples round a place; 0 off the table, as the sea is.
export function heightAt({ up, steps }: Lean, x: number, y: number): number {
  if (!up) return 0;
  const u = x * steps - 0.5, v = y * steps - 0.5, i = Math.floor(u), j = Math.floor(v);
  if (i < 0 || j < 0 || i + 1 >= up.width || j + 1 >= up.height) return 0;
  const a = j * up.width + i, b = a + up.width, across = u - i, down = v - j;
  return (up.yards[a] * (1 - across) + up.yards[a + 1] * across) * (1 - down) + (up.yards[b] * (1 - across) + up.yards[b + 1] * across) * down;
}
