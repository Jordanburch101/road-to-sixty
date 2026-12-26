// The mist the skyships of Zephras Isle float on: wisps that come and go
// round the hull, as in the game, and a trail of them left in the air behind
// one under way, which thins out where it hangs. For a plain canvas, over
// and under the ship's own picture (fleet.ts).
const SHAPES = 4, SIDE = 128;           // how many shapes a wisp can have, and their pixels
const ROUND = 26, LASTS = 6;            // wisps about the hull, and seconds each is there
const TRAIL = 24, STEP = 7;             // wisps behind it, and the ship's yards from each to the next

// The same number for the same two, from 0 to 1.
export const chance = (a: number, b: number) => {
  const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453;
  return v - Math.floor(v);
};

let shapes: HTMLCanvasElement[] | null = null;
// Each is many soft rounds strewn about a line: a small bank of cloud, thin at its ends.
function drawn(): HTMLCanvasElement[] {
  return (shapes ??= Array.from({ length: SHAPES }, (_, n) => {
    const one = Object.assign(document.createElement("canvas"), { width: SIDE, height: SIDE }), pen = one.getContext("2d")!;
    for (let i = 0; i < 30; i++) {
      const u = i / 29, thick = Math.sin(Math.PI * u), x = SIDE * (0.2 + 0.6 * u), y = SIDE * (0.5 + 0.05 * Math.sin(u * 5 + n * 1.9) + 0.3 * thick * (chance(n, i) - 0.5)), r = SIDE * (0.06 + 0.15 * thick * (0.5 + chance(i, n + 9)));
      const soft = pen.createRadialGradient(x, y, 0, x, y, r);
      soft.addColorStop(0, "rgba(244,249,255,0.17)");
      soft.addColorStop(0.5, "rgba(236,244,253,0.08)");
      soft.addColorStop(1, "rgba(232,241,252,0)");
      pen.fillStyle = soft;
      pen.fillRect(x - r, y - r, r * 2, r * 2);
    }
    return one;
  }));
}

export type Wisp = { back: number; aside: number; wide: number; strong: number; spin: number; shape: number; trails: boolean };
// The wisps of one just now, in the ship's own yards: how far behind its middle, how far to its right, how wide and how thick.
// come: yards it has gone since its last stop (what is further behind was never left); going: how much of the trail is there;
// far: how far along its course it is, by which each wisp of the trail stays where it was left.
export function wisps(seed: number, seconds: number, far: number, come: number, going: number): Wisp[] {
  const out: Wisp[] = [];
  for (let i = 0; i < ROUND; i++) {
    const at = seconds / LASTS + i / ROUND, turn = Math.floor(at), u = at - turn, a = chance(i + seed * 40, turn), b = chance(i + 70, turn + seed * 40), side = i % 2 ? 1 : -1;
    // (fuller amidships than at bow and stern, as the hull is)
    const back = -44 + 84 * a, full = Math.sqrt(Math.max(0, 1 - (back / 50) ** 2));
    out.push({ back: back + u * 12, aside: side * (3 + 11 * full * (0.5 + 0.5 * b) + u * 4), wide: 30 + 16 * b + 8 * u, strong: 0.64 * Math.sin(Math.PI * u), spin: (a - 0.5) * 0.9, shape: Math.floor(b * SHAPES), trails: false });
  }
  if (going > 0.01) for (let i = 0, last = Math.floor(far / STEP); i < TRAIL; i++) {
    const n = last - i, behind = far - n * STEP, back = 24 + behind, u = behind / (TRAIL * STEP);
    if (behind > come || u >= 1) continue;
    out.push({ back, aside: (chance(n, seed) - 0.5) * (14 + 16 * u), wide: 28 + 38 * u, strong: 0.48 * going * Math.min(1, u * 9) * (1 - u) ** 1.4, spin: (chance(n, seed + 5) - 0.5) * 1.2, shape: Math.floor(chance(seed, n) * SHAPES), trails: true });
  }
  return out;
}

// Lays one, turned along its way: at x and y of the canvas, so many pixels wide.
export function lay(pen: CanvasRenderingContext2D, { shape, spin }: Wisp, x: number, y: number, wide: number, turn: number, lean: number) {
  pen.save();
  pen.translate(x, y);
  pen.scale(1, lean);
  pen.rotate(turn + spin);
  pen.drawImage(drawn()[shape]!, -wide / 2, -wide / 2, wide, wide);
  pen.restore();
}
