// The parts of a road that were ridden on a boat: they have no line on the
// map (Jordan's choice). The addon marks a crossing between continents, but
// not a boat's way out of a harbour and in again, nor a ferry within one land;
// those are told by their pace. Nobody swims faster than about 10 yards a
// second, on the best of mounts, and a boat under way does 14 and more. So does a
// flight, which the timeline's roads don't mark: but that comes in over the
// land as fast, and a boat stops at its pier.
import type { Lean } from "./journey";
import { heightAt } from "./under";

const YARDS = 1600 / 3;                 // a grid tile's side
const LEVEL = 0.6;                      // yards: the sea lies at 0, and the heights' table has it so
const FAST = 11;                        // yards a second
const AROUND = 90;                      // yards the pace is taken over, as a point's time is only to the second or worse
const LEAST = 150;                      // yards, or it is no ride
const ENDS = 160;                       // yards more at either end: a boat is slow to start and to stop
const ISLET = 80;                       // yards of land a stretch of sea may have in it: a rock, or the end of a pier
const OPEN = 30;                        // yards from any land that half of it must be, or it is a gallop along a beach

// 1 for each point come to by boat from the one before. x and y are seen from straight above, z the road's heights;
// starts marks the points it jumped to, except those not on the open ground (in a building, or flying).
export function ridden(lean: Lean, x: ArrayLike<number>, y: ArrayLike<number>, z: ArrayLike<number>, t: ArrayLike<number>, starts: ArrayLike<number>, except: ArrayLike<number>): Uint8Array {
  const n = x.length, out = new Uint8Array(n), sea = (i: number) => Math.abs(z[i]) < LEVEL && !except[i];
  for (let from = 0; from < n; ) {
    if (!sea(from)) {
      from++;
      continue;
    }
    let to = from;
    for (let i = from + 1, land = 0; i < n && !starts[i] && !except[i] && land < ISLET; i++) {
      land += step(i);
      if (!sea(i)) continue;
      to = i;
      land = 0;
    }
    if (to > from) stretch(from, to);
    from = to + 1;
  }
  function step(i: number) {
    return Math.sqrt((x[i] - x[i - 1]) ** 2 + (y[i] - y[i - 1]) ** 2) * YARDS;
  }
  // Whether the road goes on from a point as fast, over the land: on (1) or back (-1).
  function flies(from: number, way: 1 | -1) {
    let i = from, far = 0;
    while (far < AROUND * 1.5) {
      const next = i + way, line = way === 1 ? next : i;       // (the point whose step it is)
      if (next < 0 || next >= n || starts[line]) break;
      far += step(line);
      i = next;
    }
    return far >= AROUND / 2 && far > FAST * Math.max(1, Math.abs(t[i] - t[from]));
  }
  function stretch(from: number, to: number) {
    const along = new Float64Array(to - from + 1);            // yards from its first point
    for (let i = 1; i < along.length; i++) along[i] = along[i - 1] + step(from + i);
    const last = along.length - 1;
    if (along[last] < LEAST) return;
    // the pace about each step, over some yards of it
    const fast = new Uint8Array(along.length);
    for (let i = 1, a = 0, b = 0; i <= last; i++) {
      const middle = (along[i - 1] + along[i]) / 2;
      while (a < i - 1 && along[a + 1] < middle - AROUND / 2) a++;
      while (b < last && (b < i || along[b] < middle + AROUND / 2)) b++;
      fast[i] = along[b] - along[a] > FAST * Math.max(1, t[from + b] - t[from + a]) ? 1 : 0;
    }
    for (let i = 1; i <= last; i++) {
      if (!fast[i]) continue;
      let end = i;
      while (end < last && fast[end + 1]) end++;
      let open = 0;
      for (let k = i; k <= end; k++) if (afloat(from + k)) open++;
      if (along[end] - along[i - 1] >= LEAST && open * 2 >= end - i + 1 && !(i === 1 && flies(from, -1)) && !(end === last && flies(to, 1))) {
        let a = i, b = end;
        while (a > 1 && along[i - 1] - along[a - 2] < ENDS) a--;
        while (b < last && along[b + 1] - along[end] < ENDS) b++;
        out.fill(1, from + a, from + b + 1);
      }
      i = end;
    }
  }
  function afloat(i: number) {
    const r = OPEN / YARDS;
    for (const [dx, dy] of [[r, 0], [-r, 0], [0, r], [0, -r]]) if (Math.abs(heightAt(lean, x[i] + dx, y[i] + dy)) >= LEVEL) return false;
    return true;
  }
  return out;
}

// Marks in out the way to a crossing between continents, or on from it, from its last point (way -1) or its first (1): only
// a boat or a zeppelin goes there under way, so what comes fast to that point was one, over land too. x and y as above; by is what they are marked with.
export function crossed(out: Uint8Array, x: ArrayLike<number>, y: ArrayLike<number>, t: ArrayLike<number>, starts: ArrayLike<number>, from: number, way: 1 | -1, by = 1) {
  const line = (i: number) => (way === 1 ? i + 1 : i), more = (i: number) => i + way >= 0 && i + way < x.length && !starts[line(i)];
  for (let i = from, slow = 0; more(i); ) {
    let to = i, far = 0;
    while (more(to) && far < AROUND) {
      const k = line(to);
      far += Math.hypot(x[k] - x[k - 1], y[k] - y[k - 1]) * YARDS;
      to += way;
    }
    // (and a little of the slow start of it, or its stop)
    if (far <= FAST * Math.max(1, Math.abs(t[to] - t[i])) && (i === from || (slow += far) > ENDS)) return;
    for (let k = i; k !== to; k += way) out[line(k)] = by;
    if (slow > 0) return;
    i = to;
  }
}
