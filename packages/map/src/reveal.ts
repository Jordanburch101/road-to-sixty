// How a place under the ground is shown as it opens: a light goes in at its gate and runs through its rooms, and what it has come to
// stays open. Drawn from how far it has come (0 to 1) alone, so closing is opening run backwards, and it can turn round at any moment.
export type Spot = {
  key: string;
  // On the canvas drawn to, in its pixels: where the place lies.
  left: number; top: number; wide: number; tall: number;
  from: [number, number];             // where the light goes in, as shares of its width and height
  picture(ctx: CanvasRenderingContext2D): void;      // the place whole, where it lies
  rooms: CanvasImageSource | null;    // its rooms alone; without them the light goes straight out to all sides
};
export type Way = { w: number; h: number; when: Float32Array };

const SIDE = 200;                     // cells of the light's way, along the place's longer side
const ROCK = 2.6;                     // how much slower it goes in rock than in a room
const clamp = (v: number) => Math.max(0, Math.min(1, v));
const smooth = (v: number) => v * v * (3 - 2 * v);

// When the light comes to each cell, 0 to about 1: along the rooms, not through their walls, and from them into the rock round about.
// inRoom: 1 for a cell of a room. It starts in the room nearest to where it goes in.
export function wayThrough(inRoom: Uint8Array, w: number, h: number, x0: number, y0: number): Way {
  const far = new Float32Array(w * h).fill(Infinity);
  let start = Math.max(0, Math.min(h - 1, y0)) * w + Math.max(0, Math.min(w - 1, x0)), near = Infinity;
  for (let i = 0; i < w * h; i++) if (inRoom[i]) {
    const d = Math.hypot((i % w) - x0, Math.floor(i / w) - y0);
    if (d < near) [near, start] = [d, i];
  }
  // The nearest first, by distance in whole steps.
  const lists: number[][] = [[start]];
  far[start] = 0;
  let most = 1;
  for (let d = 0; d < lists.length; d++) for (const i of lists[d] ?? []) {
    if (far[i] < d) continue;
    const x = i % w, y = (i - x) / w;
    for (let v = -1; v <= 1; v++) for (let u = -1; u <= 1; u++) {
      const X = x + u, Y = y + v, n = Y * w + X;
      if ((!u && !v) || X < 0 || Y < 0 || X >= w || Y >= h) continue;
      const to = Math.round(d + (u && v ? 14 : 10) * (inRoom[n] ? 1 : ROCK));
      if (to >= far[n]) continue;
      far[n] = to;
      if (inRoom[n]) most = Math.max(most, to);
      (lists[to] ??= []).push(n);
    }
  }
  // (a little uneven, as light on rock is, and what lies past the last room not long after it)
  return { w, h, when: far.map((d, i) => Math.min(1.25, d / most) + ((Math.imul(i, 2654435761) >>> 24) / 255 - 0.5) * 0.015) };
}

export function createReveal() {
  const sheet = () => document.createElement("canvas").getContext("2d")!;
  const place = sheet(), glow = sheet(), small = sheet(), light = sheet(), ways = new Map<string, Way>();
  let box = [0, 0, 1, 1];             // the part of the canvas worked on: the place, as far as it is on the page

  function clear(ctx: CanvasRenderingContext2D) {
    const [, , w, h] = box;
    if (ctx.canvas.width !== w || ctx.canvas.height !== h) Object.assign(ctx.canvas, { width: w, height: h });
    ctx.globalCompositeOperation = "source-over";
    ctx.clearRect(0, 0, w, h);
  }
  // Something that lies where the place does, on a sheet the size of the box.
  function put(ctx: CanvasRenderingContext2D, picture: Spot["picture"]) {
    clear(ctx);
    ctx.translate(-box[0], -box[1]);
    picture(ctx);
    ctx.setTransform(1, 0, 0, 1, 0, 0);
  }

  function wayFor(s: Spot): Way {
    const key = `${s.key} ${s.from.map((v) => v.toFixed(2))} ${s.rooms !== null}`, known = ways.get(key);
    if (known) return known;
    const k = SIDE / Math.max(s.wide, s.tall), w = Math.max(8, Math.round(s.wide * k)), h = Math.max(8, Math.round(s.tall * k)), inRoom = new Uint8Array(w * h);
    if (s.rooms) {
      const ctx = Object.assign(document.createElement("canvas"), { width: w, height: h }).getContext("2d", { willReadFrequently: true })!;
      ctx.drawImage(s.rooms, 0, 0, w, h);
      const { data } = ctx.getImageData(0, 0, w, h);
      for (let i = 0; i < inRoom.length; i++) inRoom[i] = data[i * 4 + 3] > 120 ? 1 : 0;
    } else inRoom.fill(1);
    const way = wayThrough(inRoom, w, h, Math.round(s.from[0] * (w - 1)), Math.round(s.from[1] * (h - 1)));
    ways.set(key, way);
    if (ways.size > 12) ways.delete(ways.keys().next().value!);
    return way;
  }

  return {
    // The place as far as the light has come. True if it is still on its way.
    draw(ctx: CanvasRenderingContext2D, s: Spot, p: number): boolean {
      const x0 = Math.max(0, Math.floor(s.left)), y0 = Math.max(0, Math.floor(s.top)), x1 = Math.min(ctx.canvas.width, Math.ceil(s.left + s.wide)), y1 = Math.min(ctx.canvas.height, Math.ceil(s.top + s.tall));
      if (p >= 1 || x1 - x0 < 2 || y1 - y0 < 2) {
        s.picture(ctx);
        return false;
      }
      box = [x0, y0, x1 - x0, y1 - y0];
      const way = wayFor(s), front = -0.12 + p * 1.5, seen = new ImageData(way.w, way.h), warm = new ImageData(way.w, way.h);
      for (let i = 0; i < way.when.length; i++) {
        const past = front - way.when[i];
        seen.data[i * 4 + 3] = 255 * smooth(clamp(past / 0.11));
        warm.data[i * 4] = 255;
        warm.data[i * 4 + 1] = 158;
        warm.data[i * 4 + 2] = 66;
        warm.data[i * 4 + 3] = 215 * Math.exp(-(((past - 0.07) / (past < 0.07 ? 0.05 : 0.16)) ** 2)) * clamp((1 - p) * 4);
      }
      const lay = (from: ImageData, on: CanvasRenderingContext2D) => {
        if (small.canvas.width !== way.w || small.canvas.height !== way.h) Object.assign(small.canvas, { width: way.w, height: way.h });
        small.putImageData(from, 0, 0);
        on.imageSmoothingQuality = "high";
        on.drawImage(small.canvas, s.left - x0, s.top - y0, s.wide, s.tall);
      };
      put(place, s.picture);
      clear(glow);
      lay(warm, glow);
      glow.globalCompositeOperation = "destination-in";
      glow.drawImage(place.canvas, 0, 0);
      place.globalCompositeOperation = "destination-in";
      lay(seen, place);
      ctx.drawImage(place.canvas, x0, y0);
      ctx.globalCompositeOperation = "lighter";
      ctx.globalAlpha = 0.75;
      ctx.drawImage(glow.canvas, x0, y0);
      ctx.globalAlpha = 1;
      ctx.globalCompositeOperation = "source-over";
      return true;
    },
    // The rooms' own light over the night, only where the place last drawn is open, and the light that goes through it.
    byNight(ctx: CanvasRenderingContext2D, rooms: Spot["picture"], alpha: number) {
      put(light, rooms);
      light.globalCompositeOperation = "destination-in";
      light.drawImage(place.canvas, 0, 0);
      ctx.globalAlpha = alpha;
      ctx.drawImage(light.canvas, box[0], box[1]);
      ctx.globalCompositeOperation = "lighter";
      ctx.globalAlpha = alpha * 0.6;
      ctx.drawImage(glow.canvas, box[0], box[1]);
      ctx.globalAlpha = 1;
      ctx.globalCompositeOperation = "source-over";
    },
  };
}
