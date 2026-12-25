// How a place under the ground is shown as it opens: the land over it, as it is drawn just now, breaks up and falls in, or lifts off, or
// a light runs through its rooms from the way in. Each is drawn from how far it has come (0 to 1) alone, so closing is opening run backwards,
// and it can turn round at any moment.
export type Style = "fade" | "crumble" | "lift" | "torch";
export type Spot = {
  key: string;
  // On the canvas drawn to, in its pixels: where the place lies.
  left: number; top: number; wide: number; tall: number;
  from: [number, number];             // where it starts, 0 to 1 across and down
  picture(ctx: CanvasRenderingContext2D): void;      // the place whole, where it lies
  way?: CanvasImageSource | null;     // the rooms alone (a cave's), which a light runs through
  dark: number;                       // how much it is night, 0 to 1
};
type Ground = { canvas: HTMLCanvasElement; x: number; y: number };       // the land, and where its corner lies on the canvas drawn to

const SIDE = 200;                     // cells of a light's way through the rooms, along the longer side
const clamp = (v: number) => Math.max(0, Math.min(1, v));
const smooth = (v: number) => v * v * (3 - 2 * v);
// Always the same for the same place, so a piece doesn't jump as it falls.
const chance = (n: number) => {
  const v = Math.sin(n * 127.1 + 11.7) * 43758.5453;
  return v - Math.floor(v);
};

export function createReveals() {
  const sheet = () => document.createElement("canvas").getContext("2d", { willReadFrequently: false })!;
  const place = sheet(), land = sheet(), mask = sheet(), light = sheet();
  let warmed = false;                 // whether land holds a light's glow just now
  const ways = new Map<string, { w: number; h: number; when: Float32Array }>();
  let box = [0, 0, 1, 1];             // the part of the canvas worked on: the place, as far as it is on the page

  function clear(ctx: CanvasRenderingContext2D) {
    const [, , w, h] = box;
    if (ctx.canvas.width !== w || ctx.canvas.height !== h) Object.assign(ctx.canvas, { width: w, height: h });
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalAlpha = 1;
    ctx.globalCompositeOperation = "source-over";
    ctx.clearRect(0, 0, w, h);
  }

  // The place whole on a sheet of its own, in the dark by some.
  function placed(s: Spot, shade: number) {
    clear(place);
    place.translate(-box[0], -box[1]);
    s.picture(place);
    place.setTransform(1, 0, 0, 1, 0, 0);
    if (shade <= 0) return;
    place.globalCompositeOperation = "source-atop";
    place.fillStyle = `rgba(8,6,5,${shade})`;
    place.fillRect(0, 0, box[2], box[3]);
  }
  // Whether a spot of the box worked on is over the place itself: its picture made small once, to ask.
  let small: { key: string; w: number; h: number; a: Uint8ClampedArray } | null = null, now: Spot | null = null;
  function inHole(x: number, y: number) {
    const s = now!;
    if (small?.key !== s.key) {
      const tmp = sheet(), w = 48, h = Math.max(8, Math.min(96, Math.round((48 * s.tall) / s.wide)));
      Object.assign(tmp.canvas, { width: w, height: h });
      tmp.scale(w / s.wide, h / s.tall);
      tmp.translate(-s.left, -s.top);
      s.picture(tmp);
      small = { key: s.key, w, h, a: tmp.getImageData(0, 0, w, h).data };
    }
    const i = Math.floor(((x + box[0] - s.left) / s.wide) * small.w), j = Math.floor(((y + box[1] - s.top) / s.tall) * small.h);
    return i >= 0 && j >= 0 && i < small.w && j < small.h && small.a[(j * small.w + i) * 4 + 3] > 100;
  }
  function onlyThere(ctx: CanvasRenderingContext2D) {
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalAlpha = 1;
    ctx.globalCompositeOperation = "destination-in";
    ctx.drawImage(place.canvas, 0, 0);
    ctx.globalCompositeOperation = "source-over";
  }

  // A puff of dust, drawn once and laid as often as wanted.
  let dust: HTMLCanvasElement | null = null;
  function puff() {
    if (dust) return dust;
    const ctx = sheet(), g = (Object.assign(ctx.canvas, { width: 64, height: 64 }), ctx.createRadialGradient(32, 32, 2, 32, 32, 32));
    g.addColorStop(0, "rgba(186,164,134,0.5)");
    g.addColorStop(0.5, "rgba(170,148,118,0.2)");
    g.addColorStop(1, "rgba(160,138,108,0)");
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, 64, 64);
    return (dust = ctx.canvas);
  }

  // Leaves on the place's sheet what is seen of it: not what lies under the land still there.
  function notUnder(x: number, y: number, w: number, h: number, alpha: number) {
    place.globalCompositeOperation = "destination-out";
    place.globalAlpha = alpha;
    place.drawImage(land.canvas, x, y, w, h);
    place.globalAlpha = 1;
    place.globalCompositeOperation = "source-over";
  }

  function crumble(ctx: CanvasRenderingContext2D, s: Spot, ground: Ground, p: number) {
    const [bx, by] = box, across = Math.max(6, Math.min(16, Math.round(s.wide / 58))), down = Math.max(5, Math.min(16, Math.round((s.tall / s.wide) * across)));
    const cell = s.wide / across, thick = Math.max(3, Math.min(14, cell * 0.16));
    type P = [number, number];
    // Every other row half a piece along, as stones lie.
    const corner = (i: number, j: number): P => {
      const n = j * 37 + i, on = i > 0 && i < across + 1, in_ = j > 0 && j < down;
      const x = Math.max(0, Math.min(across, i - (j % 2) * 0.5 + (on ? (chance(n) - 0.5) * 0.62 : 0))), y = j + (in_ ? (chance(n + 500) - 0.5) * 0.62 : 0);
      return [s.left - bx + x * cell, s.top - by + (y / down) * s.tall];
    };
    // A side of a piece, broken: the same for both that share it, whichever way round it is walked.
    const side = (a: P, b: P, n: number, back: boolean): P[] => {
      const out = [0.3, 0.68].map((at, q): P => {
        const off = (chance(n * 3 + q + 40) - 0.5) * 0.3;
        return [a[0] + (b[0] - a[0]) * at - (b[1] - a[1]) * off, a[1] + (b[1] - a[1]) * at + (b[0] - a[0]) * off];
      });
      return back ? out.reverse() : out;
    };
    const [fx, fy] = s.from, most = Math.max(Math.hypot(fx, fy), Math.hypot(1 - fx, fy), Math.hypot(fx, 1 - fy), Math.hypot(1 - fx, 1 - fy)), ox = ground.x - bx, oy = ground.y - by;
    const falling: { piece: P[]; x: number; y: number; fell: number; crack: number; n: number }[] = [];
    for (let j = 0; j < down; j++) for (let i = 0; i <= across; i++) {
      const a = corner(i, j), b = corner(i + 1, j), c = corner(i + 1, j + 1), d = corner(i, j + 1), n = j * (across + 1) + i, flat = (i_: number, j_: number) => 1000 + j_ * 40 + i_, up = (i_: number, j_: number) => 5000 + j_ * 40 + i_;
      if (b[0] - a[0] < 1 && c[0] - d[0] < 1) continue;
      const piece = [a, ...side(a, b, flat(i, j), false), b, ...side(b, c, up(i + 1, j), false), c, ...side(d, c, flat(i, j + 1), true), d, ...side(a, d, up(i, j), true)];
      const x = (a[0] + b[0] + c[0] + d[0]) / 4, y = (a[1] + b[1] + c[1] + d[1]) / 4;
      const away = Math.hypot((x + bx - s.left) / s.wide - fx, (y + by - s.top) / s.tall - fy) / most, begins = 0.1 + away * 0.44 + chance(n) * 0.12;
      const fell = clamp((p - begins) / 0.32);
      if (fell < 1) falling.push({ piece, x, y, fell, crack: smooth(clamp((p - begins + 0.18) / 0.18)), n });
    }
    clear(land);
    // (those furthest down first, under what still stands)
    for (const { piece, x, y, fell, crack, n } of falling.sort((a, b) => b.fell - a.fell)) {
      const drop = fell * fell, size = (1 - 0.035 * crack) * (1 - 0.5 * drop), shiver = fell === 0 && crack > 0.3 ? 1.6 * (chance(n + Math.floor(p * 70)) - 0.5) : 0;
      land.setTransform(1, 0, 0, 1, x + shiver, y + drop * s.tall * 0.05 + shiver * 0.6);
      land.rotate((chance(n + 77) - 0.5) * 0.9 * drop);
      land.scale(size, size);
      land.translate(-x, -y);
      // (a hair wider while it is whole, or the seams would show before it breaks)
      const wider = crack === 0 ? 1.03 : 1, outline = (lower: number) => {
        land.beginPath();
        piece.forEach(([px, py], q) => land[q === 0 ? "moveTo" : "lineTo"](x + (px - x) * wider, y + (py - y) * wider + lower));
        land.closePath();
      };
      land.globalAlpha = 1 - smooth(clamp((fell - 0.6) / 0.4));
      if (crack > 0) {
        // the earth under the turf
        outline(thick * crack);
        land.fillStyle = "#2b1f16";
        land.fill();
      }
      outline(0);
      land.save();
      land.clip();
      land.drawImage(ground.canvas, ox, oy);
      if (drop > 0) {
        land.fillStyle = `rgba(10,7,5,${0.7 * drop})`;
        land.fillRect(x - cell * 2, y - cell * 2, cell * 4, cell * 4);
      }
      land.restore();
    }
    placed(s, 0.7 * (1 - smooth(p)));
    onlyThere(land);
    ctx.globalAlpha = clamp(p * 8);
    ctx.drawImage(place.canvas, bx, by);
    ctx.globalAlpha = 1;
    ctx.drawImage(land.canvas, bx, by);
    notUnder(0, 0, box[2], box[3], 1);
    // dust, out of the hole and past its edge
    const a = puff();
    for (const { x, y, fell, n } of falling) {
      if (fell === 0 || !inHole(x, y)) continue;
      const big = cell * (0.9 + 1.5 * fell);
      ctx.globalAlpha = 0.6 * Math.sin(Math.PI * fell) * (0.5 + 0.5 * chance(n + 300));
      ctx.drawImage(a, bx + x - big / 2, by + y - big / 2 - cell * 0.5 * fell, big, big);
    }
    ctx.globalAlpha = 1;
  }

  function lift(ctx: CanvasRenderingContext2D, s: Spot, ground: Ground, p: number) {
    const [bx, by, w, h] = box, up = p * p * (3 - 2 * p), gone = smooth(clamp((p - 0.35) / 0.65));
    placed(s, 0);
    clear(land);
    land.drawImage(ground.canvas, ground.x - bx, ground.y - by);
    onlyThere(land);
    placed(s, 0.7 * (1 - up));
    ctx.globalAlpha = clamp(p * 7);
    ctx.drawImage(place.canvas, bx, by);
    const size = 1 + 0.13 * up, x = bx + w / 2, y = by + h / 2, rise = -s.tall * 0.2 * up;
    // its shadow, on what it leaves
    clear(mask);
    mask.drawImage(land.canvas, 0, 0);
    mask.globalCompositeOperation = "source-in";
    mask.fillStyle = "#0a0705";
    mask.fillRect(0, 0, w, h);
    ctx.globalAlpha = 0.5 * clamp(p * 6) * (1 - gone);
    ctx.drawImage(mask.canvas, x - (w * size) / 2 + s.wide * 0.05 * up, y - (h * size) / 2 + s.tall * 0.05 * up, w * size, h * size);
    // the earth under its turf
    mask.fillStyle = "#33251a";
    mask.fillRect(0, 0, w, h);
    const deep = Math.max(4, Math.min(22, s.tall * 0.035)) * clamp(p * 3);
    ctx.globalAlpha = 1 - gone;
    for (let d = deep; d > 0; d -= 2) ctx.drawImage(mask.canvas, x - (w * size) / 2, y - (h * size) / 2 + rise + d, w * size, h * size);
    ctx.drawImage(land.canvas, x - (w * size) / 2, y - (h * size) / 2 + rise, w * size, h * size);
    notUnder(x - (w * size) / 2 - bx, y - (h * size) / 2 + rise - by, w * size, h * size, 1 - gone);
    ctx.globalAlpha = 1;
  }

  // When the light comes to each spot, 0 to 1: along the rooms, not through their walls, and from them into the rock round about.
  function wayThrough(s: Spot) {
    const known = ways.get(s.key);
    if (known) return known;
    const k = SIDE / Math.max(s.wide, s.tall), w = Math.max(8, Math.round(s.wide * k)), h = Math.max(8, Math.round(s.tall * k)), tmp = sheet();
    Object.assign(tmp.canvas, { width: w, height: h });
    if (s.way) tmp.drawImage(s.way, 0, 0, w, h);
    const a = tmp.getImageData(0, 0, w, h).data, far = new Float32Array(w * h).fill(Infinity), at = [Math.round(s.from[0] * (w - 1)), Math.round(s.from[1] * (h - 1))];
    // (from the room nearest where it starts)
    let start = at[1] * w + at[0], near = Infinity;
    if (s.way) for (let i = 0; i < w * h; i++) if (a[i * 4 + 3] > 120) {
      const d = Math.hypot((i % w) - at[0], Math.floor(i / w) - at[1]);
      if (d < near) [near, start] = [d, i];
    }
    // The nearest first, by distance in whole steps: rock is slow going.
    const lists: number[][] = [[start]];
    far[start] = 0;
    let most = 1;
    for (let d = 0; d < lists.length; d++) for (const i of lists[d] ?? []) {
      if (far[i] < d) continue;
      const x = i % w, y = (i - x) / w;
      for (let v = -1; v <= 1; v++) for (let u = -1; u <= 1; u++) {
        const X = x + u, Y = y + v, n = Y * w + X;
        if ((!u && !v) || X < 0 || Y < 0 || X >= w || Y >= h) continue;
        const room = !s.way || a[n * 4 + 3] > 120, cost = (u && v ? 14 : 10) * (room ? 1 : 2.6), to = Math.round(d + cost);
        if (to >= far[n]) continue;
        far[n] = to;
        if (room) most = Math.max(most, to);
        (lists[to] ??= []).push(n);
      }
    }
    const when = far.map((d, i) => Math.min(1.25, d / most) + (chance(i) - 0.5) * 0.015), way = { w, h, when };
    ways.set(s.key, way);
    if (ways.size > 12) ways.delete(ways.keys().next().value!);
    return way;
  }

  function torch(ctx: CanvasRenderingContext2D, s: Spot, p: number) {
    const [bx, by, w, h] = box, way = wayThrough(s), front = -0.12 + p * 1.5, small = new ImageData(way.w, way.h), warm = new ImageData(way.w, way.h);
    for (let i = 0; i < way.when.length; i++) {
      const past = front - way.when[i];
      small.data[i * 4 + 3] = 255 * smooth(clamp(past / 0.11));
      const glow = Math.exp(-(((past - 0.07) / (past < 0.07 ? 0.05 : 0.16)) ** 2));
      warm.data[i * 4] = 255;
      warm.data[i * 4 + 1] = 158;
      warm.data[i * 4 + 2] = 66;
      warm.data[i * 4 + 3] = 215 * glow * clamp((1 - p) * 4);
    }
    placed(s, 0);
    const lay = (from: ImageData, on: CanvasRenderingContext2D) => {
      Object.assign(mask.canvas, { width: way.w, height: way.h });
      mask.putImageData(from, 0, 0);
      on.imageSmoothingQuality = "high";
      on.drawImage(mask.canvas, s.left - bx, s.top - by, s.wide, s.tall);
    };
    clear(land);
    lay(warm, land);
    onlyThere(land);
    place.globalCompositeOperation = "destination-in";
    lay(small, place);
    ctx.drawImage(place.canvas, bx, by);
    ctx.globalCompositeOperation = "lighter";
    ctx.globalAlpha = 0.75;
    ctx.drawImage(land.canvas, bx, by, w, h);
    ctx.globalAlpha = 1;
    ctx.globalCompositeOperation = "source-over";
  }

  return {
    draw(ctx: CanvasRenderingContext2D, s: Spot, ground: Ground, style: Style, p: number) {
      const x0 = Math.max(0, Math.floor(s.left)), y0 = Math.max(0, Math.floor(s.top)), x1 = Math.min(ctx.canvas.width, Math.ceil(s.left + s.wide)), y1 = Math.min(ctx.canvas.height, Math.ceil(s.top + s.tall));
      if (x1 - x0 < 2 || y1 - y0 < 2) return;
      if (p >= 1 || style === "fade") {
        ctx.globalAlpha = p;
        s.picture(ctx);
        ctx.globalAlpha = 1;
        return;
      }
      box = [x0, y0, x1 - x0, y1 - y0];
      now = s;
      warmed = style === "torch";
      if (style === "crumble") crumble(ctx, s, ground, p);
      else if (style === "lift") lift(ctx, s, ground, p);
      else torch(ctx, s, p);
    },
    // The rooms' own light, over the night: only where the last draw has them open. picture draws them where they lie.
    glow(ctx: CanvasRenderingContext2D, picture: (ctx: CanvasRenderingContext2D) => void, alpha: number) {
      clear(light);
      light.translate(-box[0], -box[1]);
      picture(light);
      light.setTransform(1, 0, 0, 1, 0, 0);
      light.globalCompositeOperation = "destination-in";
      light.drawImage(place.canvas, 0, 0);
      ctx.globalAlpha = alpha;
      ctx.drawImage(light.canvas, box[0], box[1]);
      if (warmed) {
        ctx.globalCompositeOperation = "lighter";
        ctx.globalAlpha = alpha * 0.6;
        ctx.drawImage(land.canvas, box[0], box[1]);
        ctx.globalCompositeOperation = "source-over";
      }
      ctx.globalAlpha = 1;
    },
  };
}
