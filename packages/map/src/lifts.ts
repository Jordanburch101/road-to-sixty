// The lifts of Thunder Bluff and Thousand Needles: two cars at each tower, one
// up while the other is down, moving as the game has them. The towers are in the map's own
// picture; each car has a mask over its whole way that hides it where the
// pole, a mesa or a roof stands before it. The files are Smooth Map Assets'
// lifts.py's, and Smooth Map's Lifts.lua does the same in the game: change both.
import { hush } from "./fog";
import { createPictures } from "./pictures";

const CELL = 256, SMALL = 64;           // pixels a car has on the sheets, four across and two down
const LEAST = 5, FULL = 8;              // pixels of the page a car is wide, from which on it shows, and is all there
const FALL = 9, DARK = 0.3;             // its shadow: units over the ground in which that fades, and how dark it is

// x, y: its floor at the bottom, up: how far up the picture it goes, shade: how light it is at the bottom, casts: whether
// its shadow is seen there, box: its mask's place, all in the picture's units. steps: at which second of its round it is how far up, 0 to 1.
export type Lift = { x: number; y: number; up: number; shade: number; casts: boolean; box: [number, number, number, number]; steps: [number, number][] };
type File = { wide: number; over: number; round: number; lifts: Lift[] };

// How far up one is at a second of its round.
export function upAt(steps: Lift["steps"], second: number): number {
  const i = steps.findIndex(([t], n) => n > 0 && second <= t);
  if (i < 0) return steps.at(-1)![1];
  const [t0, a] = steps[i - 1]!, [t1, b] = steps[i]!;
  return a + ((b - a) * (second - t0)) / Math.max(t1 - t0, 0.001);
}

export function createLifts(folder: string, again: () => void) {
  const canvas = document.createElement("canvas"), still = matchMedia("(prefers-reduced-motion: reduce)");
  const pictures = createPictures(12, again);
  let file: File | null = null, asked = false;
  const cut = document.createElement("canvas"), knife = cut.getContext("2d")!;          // one car, where its mask is laid on it
  const opened = Date.now() / 1000, now = () => (still.matches ? opened : Date.now() / 1000) % 1000000;

  function ready(): File | null {
    if (!asked) {
      asked = true;
      void fetch(`${folder}/lifts/lifts.json`).then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status))))).then((f: File) => {
        file = f;
        again();
      }).catch((e) => console.warn("The lifts did not load:", e));
    }
    return file;
  }

  return {
    canvas,
    // As the boats are drawn (fleet.ts): the canvas's left top corner is at x0, y0, with k of its pixels a unit and dpr one of the
    // page's. False when there are none in it, and nothing was drawn.
    draw(w: number, h: number, x0: number, y0: number, k: number, dpr: number): boolean {
      // (15.9 units a car: known before the file, so that it is only asked for once they can be seen)
      const shown = Math.min(1, Math.max(0, ((15.9 * k) / dpr - LEAST) / (FULL - LEAST)));
      if (shown === 0) return false;
      const all = ready();
      if (!all) return false;
      const seen = all.lifts.map((lift, n) => ({ lift, n })).filter(({ lift: { box: [x, y, wide, high] } }) => x + wide > x0 && y + high > y0 && x < x0 + w / k && y < y0 + h / k)
        .filter(({ lift }) => !hush.hidden(lift.x / 512, lift.y / 512));      // (none on land not yet found: it is still)
      if (seen.length === 0) return false;
      const size = all.wide * k, large = size > SMALL * 1.1 ? pictures.get(`${folder}/lifts/cars_${CELL}.webp`) : null, sheet = large ?? pictures.get(`${folder}/lifts/cars_${SMALL}.webp`), cell = large ? CELL : SMALL;
      if (!sheet) return false;
      const pen = canvas.getContext("2d")!;
      if (canvas.width !== w || canvas.height !== h) Object.assign(canvas, { width: w, height: h });
      else pen.clearRect(0, 0, w, h);
      pen.imageSmoothingQuality = knife.imageSmoothingQuality = "high";
      const side = Math.ceil(size) + 2, second = now() % all.round;
      for (const { lift, n } of seen) {
        const mask = pictures.get(`${folder}/lifts/mask_${n + 1}.webp`);
        if (!mask) continue;
        const up = upAt(lift.steps, second), high = up * lift.up, light = lift.shade + (1 - lift.shade) * Math.min(1, up * 1.6);
        const left = (lift.x - x0) * k - side / 2, top = (lift.y - high - all.over - y0) * k - side / 2;
        const lay = () => {
          if (cut.width !== side) cut.width = cut.height = side;
          knife.globalCompositeOperation = "copy";
          knife.drawImage(sheet, (n % 4) * cell, Math.floor(n / 4) * cell, cell, cell, (side - size) / 2, (side - size) / 2, size, size);
        };
        // The sun is in the north-west: the higher it hangs, the further off its shadow falls, and the fainter.
        const dark = !lift.casts ? 0 : DARK * shown * Math.exp(-high / FALL);
        if (dark > 0.01) {
          lay();
          knife.globalCompositeOperation = "source-in";
          knife.fillStyle = "#000";
          knife.fillRect(0, 0, side, side);
          pen.globalAlpha = dark;
          pen.drawImage(cut, (lift.x + 2 + high * 0.77 - x0) * k - side / 2, (lift.y - all.over + 2.5 + high * 0.63 - y0) * k - side * 0.4, side, side * 0.8);
        }
        lay();
        if (light < 1) {
          knife.globalCompositeOperation = "source-atop";
          knife.fillStyle = `rgba(0, 0, 0, ${1 - light})`;
          knife.fillRect(0, 0, side, side);
        }
        const [x, y, wide, tall] = lift.box;
        knife.globalCompositeOperation = "destination-in";
        knife.drawImage(mask, (x - x0) * k - left, (y - y0) * k - top, wide * k, tall * k);
        pen.globalAlpha = shown;
        pen.drawImage(cut, left, top);
      }
      pen.globalAlpha = 1;
      return true;
    },
  };
}
