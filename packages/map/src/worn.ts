// The roads everyone has worn into the world until a moment (crowd.ts): every
// step added up in light, so a road many took glows. Far out that is one
// picture of the whole world, kept as time goes on. Close up that picture
// blurs, so a sheet is drawn of the land in view, as sharp as the screen, a
// part each frame, and takes its place once it is whole.
import { BANDS, lastAt, type World } from "./journey";
import type { Stage } from "./stage";

export const BLOCK = 16;                // points a block: each has a box, so those out of view are skipped whole
const LINE = 64;                        // and the most drawn as one line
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
const KEEP_EVERY = 5 * DAY, KEPT = 6;   // a copy of it this often, to go back to, and no more than so many: each is some 26 MB
const SHEET_FROM = 38;                  // the scale, in the screen's own pixels, a sheet is drawn from
const SHEET_VIEWS = [1.25, 1.7];        // a sheet's sides, in the view's: less room round a large screen
const SHEET_MOST = 5120;                // and at most, in pixels
const SHEET_POINTS = 12000;             // points drawn a frame of a sheet not there yet, so that no frame waits long for it
const SHEET_FEWER = 6000;               // and while another still shows
const LAGS = 3 * 3600, WAITS = 300;     // while time runs, the roads are behind by up to so many seconds of it, or so many milliseconds: the way each has just come lies over them, and to draw on a picture costs a copy of all of it
const LEAD = 0.7;                       // of a new sheet's room beyond its half, given to the side the view is moving to
const RUSH = [0.8, 0.4];                // of the view's width a second: faster than this no sheet can keep up, and the world's picture has to do, until it is slower than that
const RESTS = 500, LATER = 8000;        // milliseconds time must have stood still for a sheet to be drawn anew with more detail, or after which it is anyway
const EDGE = 0.45;                      // of the room a sheet has round the view: once less is left, the next is begun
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
  bare: View[];                         // the parts of it still without the roads until the moment it has elsewhere (goal)
  shown: number;                        // when it first showed
  old: boolean;                         // drawn before the roads had more detail: shown until another is whole
};

// inside: only the roads under the land, close up, which are drawn fainter, as if seen through it (by share, 0 to 1).
// The other has the rest, and from far out all of them.
export function createWorn(all: Trail[], world: World, inside = false) {
  // The whole world -----------------------------------------------------------

  // The picture only grows as time goes on; going back starts again from the
  // last copy kept.
  const depth = Math.max(...world.ground.have[world.depth].slice(0, 2).map(Number)) * (world.unit ?? 1);
  const picture = (width: number, height: number) => Object.assign(document.createElement("canvas"), { width, height });
  const side = inside ? 1 : depth * WORLD_SCALE, worn = picture(side, side), pen = worn.getContext("2d")!;
  const until = all.map(() => 0);
  const kept: { t: number; canvas: HTMLCanvasElement }[] = [];
  let wornAt = 0;
  const every = Math.max(1, Math.ceil(Math.max(0, ...all.map((c) => c.t.at(-1) ?? 0)) / KEEP_EVERY / (KEPT + 1))) * KEEP_EVERY;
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
      const next = Math.min(to, (Math.floor(wornAt / every) + 1) * every);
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
      if (next % every === 0 && !kept.some((k) => k.t === next)) {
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

  // from: a sheet that shows some of that view already, at about the size it is wanted. What they share is taken over, and
  // only the rest drawn: all of it anew, from the first day on, took the longer the later the day.
  // The browser only notes down what is drawn on a canvas nobody sees, and does all of it once it is laid on another: a
  // sheet drawn a little each frame then stood the page still for up to two seconds. This has it done now.
  const tiny = picture(1, 1), touch = tiny.getContext("2d")!;
  function settle(canvas: HTMLCanvasElement) {
    touch.drawImage(canvas, 0, 0, 1, 1, 0, 0, 1, 1);
    tiny.width = 1;                   // (and let go of it, or the next line drawn would first copy it)
  }
  function begin(v: View, scale: number, from: Sheet | null): Sheet {
    const { views, at: wanted } = fitted(v, scale), by = from ? wanted / from.scale : 0;
    const shares = from !== null && !from.old && from.at >= 0 && from.next === 0 && from.bare.length === 0 && by > 0.8 && by < 1.25;
    const at = shares ? from.scale : wanted, wide = (v.x1 - v.x0) * views, high = (v.y1 - v.y0) * views;
    const width = Math.ceil(wide * at), height = Math.ceil(high * at);
    const canvas = spare.pop() ?? picture(0, 0);
    Object.assign(canvas, { width, height });       // (which empties it)
    let [x0, y0] = [(v.x0 + v.x1 - wide) / 2, (v.y0 + v.y1 - high) / 2];
    if (shares) {
      // With most of its room on the side the view is moving to: from the middle of the last one it went that way.
      const lead = (to: number, room: number) => Math.max(-1, Math.min(1, to / (room / 2 || 1))) * (room / 2) * LEAD;
      x0 += lead((v.x0 + v.x1 - from!.view.x0 - from!.view.x1) / 2, wide - (v.x1 - v.x0));
      y0 += lead((v.y0 + v.y1 - from!.view.y0 - from!.view.y1) / 2, high - (v.y1 - v.y0));
    }
    const s: Sheet = { canvas, pen: canvas.getContext("2d")!, view: { x0, y0, x1: x0 + wide, y1: y0 + high }, scale: at, until: all.map(() => 0), next: 0, goal: 0, at: -1, bare: [], shown: 0, old: false };
    if (!shares) return s;
    // On its very pixels, or what was taken over would blur.
    const right = Math.round((x0 - from.view.x0) * at), down = Math.round((y0 - from.view.y0) * at);
    [x0, y0] = [from.view.x0 + right / at, from.view.y0 + down / at];
    s.view = { x0, y0, x1: x0 + width / at, y1: y0 + height / at };
    const [a, b, c, d] = [Math.max(0, -right), Math.max(0, -down), Math.min(width, from.canvas.width - right), Math.min(height, from.canvas.height - down)];
    if (a >= c || b >= d) return s;
    s.pen.drawImage(from.canvas, -right, -down);
    // Above and below what they share, then to its left and right.
    s.bare = [[0, 0, width, b], [0, d, width, height], [0, b, a, d], [c, b, width, d]].filter(([l, t, r, u]) => r > l && u > t)
      .map(([l, t, r, u]) => ({ x0: x0 + l / at, y0: y0 + t / at, x1: x0 + r / at, y1: y0 + u / at }));
    s.goal = from.at;
    if (s.bare.length === 0) taken(s);
    return s;
  }
  // The sheet has all until its goal: from there on each road goes on as in any other.
  function taken(s: Sheet) {
    all.forEach((c, n) => (s.until[n] = Math.max(0, lastAt(c.t, s.goal))));
    s.next = 0;
    s.at = s.goal;
  }
  // Draws a sheet on towards a moment, as far as one frame allows. True once it is there.
  function advance(s: Sheet, to: number, dpr: number, most = SHEET_POINTS): boolean {
    if (s.next === 0 && s.at === to) return true;       // (there already, and everyone need not be looked at again)
    const { pen } = s, bare = s.bare.length > 0, seen = bare ? s.bare : [s.view];
    const unseen = (c: Trail, block: number) => seen.every((v) => outside(c.boxes, block, v));
    if (s.next === 0 && !bare) s.goal = to;
    pen.save();
    if (bare) {
      pen.beginPath();
      for (const v of s.bare) {
        const [l, t] = [Math.round((v.x0 - s.view.x0) * s.scale), Math.round((v.y0 - s.view.y0) * s.scale)];
        pen.rect(l, t, Math.round((v.x1 - s.view.x0) * s.scale) - l, Math.round((v.y1 - s.view.y0) * s.scale) - t);
      }
      pen.clip();
    }
    pen.globalCompositeOperation = "lighter";
    // Far in, people's ways part, so each must show more by itself.
    pen.globalAlpha = Math.min(0.2, 0.03 * (s.scale / dpr / 38) ** 0.65);
    pen.lineWidth = Math.min(2, 1.1 + s.scale / dpr / 500) * dpr;
    pen.lineJoin = "round";
    for (let looked = 0; s.next < all.length; s.next++) {
      const c = all[s.next], end = lastAt(c.t, s.goal);
      while (s.until[s.next] < end) {
        const from = s.until[s.next], line = Math.min(end, (Math.floor(from / LINE) + 1) * LINE);
        let block = Math.floor(from / BLOCK), upTo = Math.min(end, (block + 1) * BLOCK);
        if (unseen(c, block)) looked += 0.01;
        else {
          while (upTo < line && !unseen(c, ++block)) upTo = Math.min(end, (block + 1) * BLOCK);
          trace(pen, c, from, upTo, s.view.x0, s.view.y0, s.scale, 1.5 * dpr, true, any ? (inside ? 1 : 0) : null);
          looked += upTo - from;
        }
        s.until[s.next] = upTo;
        if (looked > most) {
          pen.restore();
          return false;
        }
      }
    }
    pen.restore();
    s.next = 0;
    if (bare) {
      s.bare = [];
      taken(s);
      return false;
    }
    s.at = s.goal;
    return s.at === to;
  }

  let drawnTo = 0, drawnAt = 0, movedAt = 0;
  // How fast the view goes over the land, evened out over a fifth of a second.
  let speed = 0, rushes = false, was = { x: 0, y: 0, at: 0 };
  function rushing({ x, y }: { x: number; y: number }, wide: number): boolean {
    const at = performance.now(), took = at - was.at;
    if (took < 1) return rushes;          // (asked twice for one frame)
    // (a jump, as by a hearthstone or a click, is no rush, nor is what went by unseen)
    const went = Math.hypot(x - was.x, y - was.y) / wide, now = took > 250 ? 0 : (went * 1000) / took;
    speed += (now - speed) * (1 - Math.exp(-Math.min(took, 250) / 200));
    was = { x, y, at };
    return (rushes = speed > RUSH[rushes ? 1 : 0]!);
  }
  let able = 1;                         // how much of a frame's share this computer has time for
  let finer = 0;                        // since when the roads have had more points than the sheet was drawn with, or 0
  // The moment the roads are drawn until: while time runs on, not every frame's.
  function settled(to: number, stage: Stage): number {
    const now = performance.now();
    if (to > drawnTo && to - drawnTo < LAGS && now - drawnAt < WAITS) {
      stage.redraw();         // (should time stop here, they still come after it)
      return drawnTo;
    }
    if (to !== drawnTo) drawnAt = movedAt = now;
    return (drawnTo = to);
  }
  function draw(ctx: CanvasRenderingContext2D, stage: Stage, now: number, share = 1) {
    if (inside && !any) return;
    const to = settled(now, stage);
    if (!inside) wear(to);
    const { camera, toScreen, toGrid } = stage, { width, height, dpr } = stage.size, scale = camera.scale * dpr;
    const [x0, y0] = toGrid(0, 0), [x1, y1] = toGrid(width, height), view = { x0, y0, x1, y1 };
    // With more detail the sheet is drawn anew, all of it. While time runs that is for later: detail came every second or
    // two to a map that followed someone, and each time all the roads since launch were drawn again, which took the longer the later it was.
    if (finer > 0) {
      const now = performance.now();
      if (now - movedAt > RESTS || now - finer > LATER) {
        if (sheet) sheet.old = true;
        finer = 0;
      } else stage.redraw();
    }
    if (sheet && to < sheet.goal) sheet = (drop(sheet), null);
    if (coming && to < coming.goal) coming = (drop(coming), null);
    const rush = rushing(camera, x1 - x0);
    if (rush) stage.redraw();
    if (scale < SHEET_FROM || (rush && !holds(sheet, view, scale))) {
      drop(sheet);
      drop(coming);
      sheet = coming = null;
    } else {
      // The next is begun a little before the view runs off this one; but not while this is being drawn on, or there would be nothing to take over.
      const room = ((fitted(view, scale).views - 1) / 2) * EDGE, [across, down] = [(x1 - x0) * room, (y1 - y0) * room], wider = { x0: x0 - across, y0: y0 - down, x1: x1 + across, y1: y1 + down };
      if (rush) coming = (drop(coming), null);
      else if (!holds(sheet, coming ? view : wider, scale) && !holds(coming, view, scale) && !(sheet && !sheet.old && sheet.next > 0 && holds(sheet, view, scale))) {
        drop(coming);
        coming = begin(view, scale, sheet);
      }
      if (sheet && !sheet.old && !advance(sheet, to, dpr)) stage.redraw();
      if (coming) {
        const began = performance.now();
        advance(coming, to, dpr, (sheet ? SHEET_FEWER : SHEET_POINTS) * able);
        settle(coming.canvas);
        // (a computer slow at it is given less at a time)
        const took = performance.now() - began;
        able = took > 16 ? Math.max(0.35, able * 0.75) : took < 9 ? Math.min(2, able * 1.15) : able;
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
    const full = 0.8 * Math.min(1, Math.max(0.3, 1.4 - camera.scale / 220));
    ctx.globalAlpha = full * (1 - 0.8 * shown);
    if (!inside) ctx.drawImage(worn, left, top, depth * camera.scale, depth * camera.scale);
    if (sheet) {
      const [sx, sy] = toScreen(sheet.view.x0, sheet.view.y0), [ex, ey] = toScreen(sheet.view.x1, sheet.view.y1);
      // Where the view has run off the sheet, in full, until the next is there.
      if (!inside && (sx > 0 || sy > 0 || ex < width || ey < height)) {
        ctx.save();
        ctx.beginPath();
        ctx.rect(0, 0, width, height);
        ctx.rect(sx, sy, ex - sx, ey - sy);
        ctx.clip("evenodd");
        ctx.globalAlpha = full * 0.8 * shown;
        ctx.drawImage(worn, left, top, depth * camera.scale, depth * camera.scale);
        ctx.restore();
      }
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
    finer ||= performance.now();
    if (!sheet) return;
    // (the points are counted anew: those until where each road was drawn)
    const { next, goal, at } = sheet;
    all.forEach((c, n) => (sheet!.until[n] = Math.max(0, lastAt(c.t, next > 0 && n > next ? at : goal))));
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
