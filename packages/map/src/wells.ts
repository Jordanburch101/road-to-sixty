// The moonwells' glow: the light of each one's own water, breathing slowly, with ripples in it and a few motes rising. The files
// (relief-live/wells/) are scripts/relief/wellglow.py's: for each well its light, and two sets of ripples that come and go in turn.
import { hush } from "./fog";
import { createPictures } from "./pictures";

const LEAST = 1.2, FULL = 3;            // pixels of the page a well is from its middle to its rim, from which on its glow shows, and is all there
const LARGEST = 28;                     // units to the rim of the largest
const MOTES = 9, CLOSE = 7;             // how many rise from one, and from what size on

// i: its files' number; x, y: its middle, w: how far its light reaches, r: its water's rim, all in the picture's units; foul: one
// that was spoilt, whose light is green.
export type Well = [i: number, x: number, y: number, w: number, r: number, foul: number];

const hash = (i: number) => {
  const v = Math.sin(i * 91.7 + 3.1) * 43758.5;
  return v - Math.floor(v);
};

// How bright each of a well's pictures is at a second: its light, and its two ripples.
export function shineAt(second: number, i: number): [number, number, number] {
  const turn = second * 0.9 + i;
  return [0.84 + 0.16 * Math.sin(second * 0.8 + i * 1.7), 0.5 * Math.sin(turn) ** 2, 0.5 * Math.cos(turn) ** 2];
}

export function createWells(folder: string, again: () => void) {
  const canvas = document.createElement("canvas"), still = matchMedia("(prefers-reduced-motion: reduce)");
  const pictures = createPictures(24, again);
  let wells: Well[] | null = null, asked = false;
  const opened = performance.now() / 1000;

  function ready(): Well[] {
    if (!asked) {
      asked = true;
      void fetch(`${folder}/wells/wells.json`).then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status))))).then((all: Well[]) => {
        wells = all;
        again();
      }).catch((e) => console.warn("The moonwells' light did not load:", e));
    }
    return wells ?? [];
  }

  return {
    canvas,
    // As the lifts are drawn (lifts.ts). False when there are none in it, and nothing was drawn.
    draw(w: number, h: number, x0: number, y0: number, k: number, dpr: number): boolean {
      // (the largest: known before the file, so that it is only asked for once one can be seen)
      if ((LARGEST * k) / dpr < LEAST) return false;
      const seen = ready().filter(([, x, y, far, r]) => (r * k) / dpr > LEAST && x + far > x0 && y + far > y0 && x - far < x0 + w / k && y - far < y0 + h / k && !hush.hidden(x / 512, y / 512));      // (no glow on land not yet found)
      if (seen.length === 0) return false;
      const pen = canvas.getContext("2d")!, now = still.matches ? opened : performance.now() / 1000;
      if (canvas.width !== w || canvas.height !== h) Object.assign(canvas, { width: w, height: h });
      else pen.clearRect(0, 0, w, h);
      pen.globalCompositeOperation = "lighter";
      for (const [i, x, y, far, r, foul] of seen) {
        const shown = Math.min(1, ((r * k) / dpr - LEAST) / (FULL - LEAST)), side = far * 2 * k;
        shineAt(now, i).forEach((bright, n) => {
          const picture = pictures.get(`${folder}/wells/${i}${["", "a", "b"][n]}.webp`);
          if (!picture || bright < 0.01) return;
          pen.globalAlpha = bright * shown;
          pen.drawImage(picture, (x - far - x0) * k, (y - far - y0) * k, side, side);
        });
        if ((r * k) / dpr < CLOSE) continue;
        pen.fillStyle = foul ? "rgb(170, 255, 110)" : "rgb(205, 236, 255)";
        for (let n = 0; n < MOTES; n++) {
          // (each from another spot of the water every time it rises)
          const at = now * (0.1 + 0.06 * hash(n + i)) + hash(n * 7 + i), life = at % 1, round = hash(n * 3 + i + Math.floor(at)) * Math.PI * 2, out = Math.sqrt(hash(n * 5 + i + Math.floor(at))) * 0.8 * r;
          pen.globalAlpha = Math.sin(life * Math.PI) * 0.8 * shown;
          pen.beginPath();
          pen.arc((x + Math.cos(round) * out + Math.sin(now + n) * 0.3 - x0) * k, (y + Math.sin(round) * out * 0.82 - life * r * 1.5 - y0) * k, Math.min(2.2, 0.5 + ((r * k) / dpr) * 0.02) * dpr, 0, Math.PI * 2);
          pen.fill();
        }
      }
      pen.globalAlpha = 1;
      pen.globalCompositeOperation = "source-over";
      return true;
    },
  };
}
