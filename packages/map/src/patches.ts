// The timeline's detail, loaded as it is looked at: close up, the patches of
// the world in view (timeline.ts makes them) put their
// points into the characters' roads, between the ones they came with.
import { type Character, refining, type Units } from "./crowd";
import { toFlat, type World } from "./journey";

const SLICE = 5;                        // milliseconds of a frame the roads are made anew for
const later = typeof requestAnimationFrame === "undefined" ? (fn: () => void) => void setTimeout(fn) : (fn: () => void) => void requestAnimationFrame(fn);
const FROM = 90;                        // the scale the detail is loaded from: 30 yards are 5 pixels
export const PATCH_YARDS = 4 * (1600 / 3);      // as the server's PATCH
const HIGHEST = 2000;                   // yards, above any ground
// A walk's points in one patch: the run's number, then its first point and the steps after it.
export type Line = [run: number, t: number, north: number, west: number, d: string];

// A patch's name is its continent, then how many patches north and west it lies.
export function patchBox(world: World, name: string): [number, number, number, number] | null {
  const [c, north, west] = name.split("_").map(Number);
  const a = toFlat(world, c, (north + 1) * PATCH_YARDS, (west + 1) * PATCH_YARDS), b = toFlat(world, c, north * PATCH_YARDS, west * PATCH_YARDS);
  if (!a || !b) return null;
  // On a ground that leans its hills stand up out of it to the north.
  const { cos, rise } = world.lean ?? { cos: 1, rise: 0 };
  return [a[0], (a[1] - HIGHEST * rise) * cos, b[0], b[1] * cos];
}

export function createPatches(all: Character[], world: World, units: Units, names: string[], load: (name: string) => Promise<Line[]>, onRefined: () => void) {
  const left = new Map(names.flatMap((name) => {
    const box = patchBox(world, name);
    return box ? [[name, box] as const] : [];
  }));
  let coming = 0, come: Line[] = [], pending: Line[] = [], working = false;
  // A little of it each frame, or the map stood still for most of a second.
  function work() {
    const steps = refining(world, all, units, pending);
    pending = [];
    working = true;
    const on = () => {
      const until = performance.now() + SLICE;
      while (performance.now() < until) {
        if (!steps.next().done) continue;
        working = false;
        onRefined();
        if (pending.length > 0) work();
        return;
      }
      later(on);
    };
    on();
  }
  return {
    // Asks for what a view (on the grid, at a scale) has that hasn't been.
    look(x0: number, y0: number, x1: number, y1: number, scale: number) {
      if (scale < FROM) return;
      for (const [name, [a, b, c, d]] of left) {
        if (a > x1 || b > y1 || c < x0 || d < y0) continue;
        left.delete(name);
        coming++;
        // One that fails (a night's files go when the next are made) leaves the roads as they came.
        load(name).then((lines) => void (come = come.concat(lines)), (e) => console.warn(`No detail for ${name}:`, e)).finally(() => {
          if (--coming > 0 || come.length === 0) return;
          pending = pending.concat(come);      // together, as each makes the roads anew
          come = [];
          if (!working) work();
        });
      }
    },
  };
}
