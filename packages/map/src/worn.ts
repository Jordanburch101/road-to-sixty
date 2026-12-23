// The roads everyone has worn into the world until a moment (crowd.ts): every
// step added up in light, so a road many took glows. Far out that is one
// picture of the whole world, kept as time goes on. Close up that picture
// blurs, so a sheet is drawn of the land in view, as sharp as the screen, a
// part each frame, and takes its place once it is whole.
import { BANDS, lastAt, type World } from "./journey";
import type { Stage } from "./stage";

export const BLOCK = 64;                // points a block: each has a box, so those out of view are skipped whole
// The points of every character, as decode() gives them.
export type Trail = { t: Float64Array; x: Float32Array; y: Float32Array; starts: Uint8Array; bands: Uint8Array; boxes: Float32Array; inside?: Uint8Array };

// Each block's box (x0, y0, x1, y1), its last line's far end counted.
export function boxesOf(x: ArrayLike<number>, y: ArrayLike<number>): Float32Array {
  const boxes = new Float32Array(Math.ceil(x.length / BLOCK) * 4);
  for (let b = 0; b * BLOCK < x.length; b++) {
    let [x0, y0, x1, y1] = [Infinity, Infinity, -Infinity, -Infinity];
    for (let i = b * BLOCK; i <= Math.min(x.length - 1, (b + 1) * BLOCK); i++) {
      x0 = Math.min(x0, x[i]);
      y0 = Math.min(y0, y[i]);
      x1 = Math.max(x1, x[i]);
      y1 = Math.max(y1, y[i]);
    }
    boxes.set([x0, y0, x1, y1], b * 4);
  }
  return boxes;
}

type View = { x0: number; y0: number; x1: number; y1: number };       // on the grid
export const outside = (boxes: Float32Array, block: number, v: View) =>
  boxes[block * 4] > v.x1 || boxes[block * 4 + 1] > v.y1 || boxes[block * 4 + 2] < v.x0 || boxes[block * 4 + 3] < v.y0;

const DAY = 24 * 3600;
const WORLD_SCALE = 28;                 // pixels a grid tile of the world's picture
const KEEP_EVERY = 5 * DAY;             // a copy of it this often, to go back to
const SHEET_FROM = 38;                  // the scale, in the screen's own pixels, a sheet is drawn from
const SHEET_VIEWS = [1.25, 1.7];        // a sheet's sides, in the view's: less room round a large screen
const SHEET_MOST = 5120;                // and at most, in pixels
const SHEET_POINTS = 50000;             // points looked at a frame while a sheet is drawn
const SHEET_FADE = 250;                 // milliseconds it takes to show

// Draws c's lines between two of its points. A point within `near` pixels of
// the last drawn adds nothing to see. `curved` rounds the corners off.
function trace(pen: CanvasRenderingContext2D, c: Trail, from: number, to: number, left: number, top: number, scale: number, near: number, curved: boolean, only: number | null = null) {
  // (only: 0, no more than the roads over the land; 1, those under it; and none of what was ridden on a boat)
  const skip = (n: number) => c.inside?.[n] === 2 || (only !== null && (c.inside?.[n] ?? 0) !== only);
  let band = -1, lx = 0, ly = 0;
  for (let i = from; i < to; i++) {
    if (c.bands[i] !== band) {
      if (band >= 0) pen.stroke();
      pen.strokeStyle = BANDS[(band = c.bands[i])];
      pen.beginPath();
      lx = (c.x[i] - left) * scale;
      ly = (c.y[i] - top) * scale;
      pen.moveTo(lx, ly);
    }
    const n = i + 1, x = (c.x[n] - left) * scale, y = (c.y[n] - top) * scale;
    if (c.starts[n] || skip(n)) pen.moveTo(x, y);
    else {
      const last = n === to || c.starts[n + 1] === 1 || c.bands[n] !== band || skip(n + 1);
      if (!last && (x - lx) ** 2 + (y - ly) ** 2 < near * near) continue;
      if (last || !curved) pen.lineTo(x, y);
      else pen.quadraticCurveTo(x, y, (x + (c.x[n + 1] - left) * scale) / 2, (y + (c.y[n + 1] - top) * scale) / 2);
    }
    lx = x;
    ly = y;
  }
  if (band >= 0) pen.stroke();
}

type Sheet = {
  canvas: HTMLCanvasElement;
  pen: CanvasRenderingContext2D;
  view: View;
  scale: number;                        // its pixels a grid tile
  until: number[];                      // the point each character's roads are drawn to
  next: number;                         // the character being drawn
  goal: number;                         // the moment it is being drawn to
  at: number;                           // the moment it was last whole at, or -1
  shown: number;                        // when it first showed
  old: boolean;                         // drawn before the roads had more detail: shown until another is whole
};

// inside: only the roads under the land, close up, which are drawn fainter, as if seen through it (by share, 0 to 1).
// The other has the rest, and from far out all of them.
export function createWorn(all: Trail[], world: World, inside = false) {
  // The whole world -----------------------------------------------------------

  // The picture only grows as time goes on; going back starts again from the
  // last copy kept.
  const depth = Math.max(...world.ground.tiles[world.depth].map((k) => (Math.max(...k.split("_").map(Number)) + 1) * (world.unit ?? 1)));
  const picture = (width: number, height: number) => Object.assign(document.createElement("canvas"), { width, height });
  const side = inside ? 1 : depth * WORLD_SCALE, worn = picture(side, side), pen = worn.getContext("2d")!;
  const until = all.map(() => 0);
  const kept: { t: number; canvas: HTMLCanvasElement }[] = [];
  let wornAt = 0;
  function wear(to: number) {
    if (to < wornAt) {
      const from = kept.filter((k) => k.t <= to).at(-1);
      pen.globalCompositeOperation = "copy";
      pen.globalAlpha = 1;
      if (from) pen.drawImage(from.canvas, 0, 0);
      else pen.clearRect(0, 0, side, side);
      all.forEach((_, n) => (until[n] = from ? Math.max(0, lastAt(all[n].t, from.t)) : 0));
      wornAt = from?.t ?? 0;
    }
    while (wornAt < to) {
      const next = Math.min(to, (Math.floor(wornAt / KEEP_EVERY) + 1) * KEEP_EVERY);
      pen.globalCompositeOperation = "lighter";
      pen.globalAlpha = 0.04;
      pen.lineWidth = 1.1;
      pen.lineJoin = "round";
      all.forEach((c, n) => {
        const end = lastAt(c.t, next);
        if (end <= until[n]) return;
        trace(pen, c, until[n], end, 0, 0, WORLD_SCALE, 0.7, false);
        until[n] = end;
      });
      wornAt = next;
      if (next % KEEP_EVERY === 0 && !kept.some((k) => k.t === next)) {
        const copy = picture(side, side);
        copy.getContext("2d")!.drawImage(worn, 0, 0);
        kept.push({ t: next, canvas: copy });
        kept.sort((a, b) => a.t - b.t);
      }
    }
  }

  // The land in view ----------------------------------------------------------

  const any = all.some((c) => c.inside);
  let sheet: Sheet | null = null, coming: Sheet | null = null;
  const spare: HTMLCanvasElement[] = [];
  const drop = (s: Sheet | null) => s && spare.push(s.canvas);
  // A new sheet's size for a view, and its scale, which on a huge screen is less than the screen's own.
  function fitted(v: View, scale: number) {
    const side = Math.max(v.x1 - v.x0, v.y1 - v.y0), views = Math.min(SHEET_VIEWS[1], Math.max(SHEET_VIEWS[0], SHEET_MOST / (side * scale)));
    return { views, at: Math.min(scale, SHEET_MOST / (side * views)) };
  }
  // Whether a sheet holds a view, and is about as sharp as a new one would
  // be: held to the screen's scale instead, a huge screen's never would be.
  function holds(s: Sheet | null, v: View, scale: number) {
    if (!s || s.old || s.view.x0 > v.x0 || s.view.y0 > v.y0 || s.view.x1 < v.x1 || s.view.y1 < v.y1) return false;
    const sharper = fitted(v, scale).at / s.scale;
    return sharper < 1.35 && sharper > 0.6;
  }

  function begin(v: View, scale: number): Sheet {
    const { views, at } = fitted(v, scale), wide = (v.x1 - v.x0) * views, high = (v.y1 - v.y0) * views;
    const width = Math.ceil(wide * at), height = Math.ceil(high * at);
    const canvas = spare.pop() ?? picture(0, 0);
    Object.assign(canvas, { width, height });       // (which empties it)
    const [x0, y0] = [(v.x0 + v.x1 - wide) / 2, (v.y0 + v.y1 - high) / 2];
    return { canvas, pen: canvas.getContext("2d")!, view: { x0, y0, x1: x0 + wide, y1: y0 + high }, scale: at, until: all.map(() => 0), next: 0, goal: 0, at: -1, shown: 0, old: false };
  }
  // Draws a sheet on towards a moment, as far as one frame allows. True once it is there.
  function advance(s: Sheet, to: number, dpr: number): boolean {
    if (s.next === 0 && s.at === to) return true;       // (there already, and everyone need not be looked at again)
    if (s.next === 0) s.goal = to;
    const { pen } = s;
    pen.globalCompositeOperation = "lighter";
    // Far in, people's ways part, so each must show more by itself.
    pen.globalAlpha = Math.min(0.2, 0.03 * (s.scale / dpr / 38) ** 0.65);
    pen.lineWidth = Math.min(2, 1.1 + s.scale / dpr / 500) * dpr;
    pen.lineJoin = "round";
    for (let looked = 0; s.next < all.length; s.next++) {
      const c = all[s.next], end = lastAt(c.t, s.goal);
      while (s.until[s.next] < end) {
        const from = s.until[s.next], block = Math.floor(from / BLOCK), upTo = Math.min(end, (block + 1) * BLOCK);
        if (outside(c.boxes, block, s.view)) looked += 1;
        else {
          trace(pen, c, from, upTo, s.view.x0, s.view.y0, s.scale, 1.5 * dpr, true, any ? (inside ? 1 : 0) : null);
          looked += upTo - from;
        }
        s.until[s.next] = upTo;
        if (looked > SHEET_POINTS) return false;
      }
    }
    s.next = 0;
    s.at = s.goal;
    return s.at === to;
  }

  function draw(ctx: CanvasRenderingContext2D, stage: Stage, to: number, share = 1) {
    if (inside && !any) return;
    if (!inside) wear(to);
    const { camera, toScreen, toGrid } = stage, { width, height, dpr } = stage.size, scale = camera.scale * dpr;
    const [x0, y0] = toGrid(0, 0), [x1, y1] = toGrid(width, height), view = { x0, y0, x1, y1 };
    if (sheet && to < sheet.goal) sheet = (drop(sheet), null);
    if (coming && to < coming.goal) coming = (drop(coming), null);
    if (scale < SHEET_FROM) {
      drop(sheet);
      drop(coming);
      sheet = coming = null;
    } else {
      if (!holds(sheet, view, scale) && !holds(coming, view, scale)) {
        drop(coming);
        coming = begin(view, scale);
      }
      if (sheet && !sheet.old && !advance(sheet, to, dpr)) stage.redraw();
      if (coming) {
        advance(coming, to, dpr);
        if (coming.at >= 0) {
          coming.shown = sheet ? sheet.shown : performance.now();
          drop(sheet);
          sheet = coming;
          coming = null;
        }
        stage.redraw();
      }
    }
    const shown = sheet ? Math.min(1, (performance.now() - sheet.shown) / SHEET_FADE) : 0;
    if (sheet && shown < 1) stage.redraw();
    ctx.globalCompositeOperation = "lighter";
    const [left, top] = toScreen(0, 0);
    // Under a sheet the picture stays as a faint glow.
    ctx.globalAlpha = 0.8 * Math.min(1, Math.max(0.3, 1.4 - camera.scale / 220)) * (1 - 0.8 * shown);
    if (!inside) ctx.drawImage(worn, left, top, depth * camera.scale, depth * camera.scale);
    if (sheet) {
      const [sx, sy] = toScreen(sheet.view.x0, sheet.view.y0);
      ctx.globalAlpha = 0.9 * shown * share;
      ctx.drawImage(sheet.canvas, sx, sy, (sheet.view.x1 - sheet.view.x0) * camera.scale, (sheet.view.y1 - sheet.view.y0) * camera.scale);
    }
    ctx.globalCompositeOperation = "source-over";
    ctx.globalAlpha = 1;
  }
  // The roads have more points now. What is drawn stays, as it was right for
  // its size; what comes next counts from the same moments again.
  function refined() {
    all.forEach((c, n) => (until[n] = Math.max(0, lastAt(c.t, wornAt))));
    coming = (drop(coming), null);
    if (sheet) sheet.old = true;
  }
  // Wears the world's picture up to a moment a day at a time, so the page can
  // be drawn in between: at once, it stood still for a while.
  async function warm(to: number, pause: () => Promise<void>, tell: (share: number) => void) {
    // As many days as a frame has time for: at one a frame, a computer slow to draw waited on its drawing for each.
    for (let t = DAY, from = performance.now(); wornAt < to; t += DAY) {
      wear(Math.min(to, t));
      if (performance.now() - from < 12 && wornAt < to) continue;
      tell(wornAt / to);
      await pause();
      from = performance.now();
    }
  }
  return { draw, refined, warm };
}
