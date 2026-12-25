// The browser map's world (map.astro, timeline.astro), on two canvases: the
// camera and what moves it, the ground's tiles for the zoom, what moves on it
// (living.ts) and the names (names.ts). What is drawn on it is a Layer: one journey (stage.ts) or
// every character (crowd.ts). Positions are on the grid of journey.ts; the
// camera is the grid place at the middle of the canvas and scale, screen
// pixels a grid tile.
import type { World } from "./journey";
import { createNames } from "./names";
import type { Fleet } from "./fleet";
import { createLiving, type LightSwitches } from "./living";
import { createPictures } from "./pictures";
import { fromBlocks } from "./tiles";

const KEPT_TILES = 240;         // the most, of 512 pixels a side: of smaller ones as many more as cover the same
const SCREENS = 5;              // and how many screens of them: a phone has little room for more
const FADE = 220;               // milliseconds a tile takes to show over the wider one it replaces
const ROOM = { above: 84, below: 92 };   // pixels the page's panels cover, kept clear of the whole world
const RESTS = 250;              // milliseconds the map must lie still before the next closer tiles are fetched
const CLOSEST = 1400;           // the deepest zoom's scale
const SLIDES = 120;             // milliseconds the roads and names are slid along at the most before they are drawn again: they end at the page's edge

export type Layer = {
  // Where the camera goes while it follows; null when there is nothing to follow.
  place(): { x: number; y: number } | null;
  // Drawn under every name.
  lines(ctx: CanvasRenderingContext2D, stage: Stage): void;
  // Drawn over all of them.
  marks(ctx: CanvasRenderingContext2D, stage: Stage): void;
  // Where marks() will draw, in pixels, for the names to keep out of its way. Asked once a frame, before them.
  spots?(stage: Stage): Spot[];
  // Where a replay's road is under the land just now: what lies over it opens there.
  within?(): { x: number; y: number } | null;
  // Where the camera opens, for a layer that has a better place than the whole world.
  home?(size: { width: number; height: number }): { x: number; y: number; scale: number } | null;
  // Changes whenever what is drawn has moved, for onMove.
  stamp(): string;
};
// room: pixels the page's panels cover, above and below. still: nobody can move the map, so nothing is fetched for where they may go.
export type Options = { room?: { above: number; below: number }; still?: boolean };
export type Spot = { x: number; y: number; r: number };
export type Opened = { x0: number; y0: number; x1: number; y1: number; share: number };
export type Stage = {
  follow: boolean;
  named: boolean;               // whether the names show: not behind the loading screen
  readonly opened: Opened[];    // the cities and mountains open under the pointer: where, on the grid, and how far, 0 to 1
  readonly dark: number;        // how far into the night it is, 0 to 1
  resting: boolean;             // off the screen: nothing is drawn until it is back
  readonly sheet: HTMLCanvasElement;      // what the roads and names are drawn on
  readonly switches: LightSwitches;       // what of the sky and the living world shows
  readonly fleet: Fleet;        // the boats and zeppelins: what of them is under the pointer
  readonly camera: { x: number; y: number; scale: number };
  readonly zoom: number;        // 1 when the whole world just fits
  readonly size: { width: number; height: number; dpr: number };
  toScreen(x: number, y: number): [number, number];
  toGrid(px: number, py: number): [number, number];
  redraw(): void;
  fit(): void;
  zoomBy(factor: number): void;
  moveTo(x: number, y: number, scale?: number): void;
  // Asks for every picture the view needs, once it has been drawn: each done when it is there.
  prepare(): Promise<void>[];
};

// Draws again only inside what is open, by as much as it is: what is under the land shows there in full.
export function inOpened(ctx: CanvasRenderingContext2D, stage: Stage, draw: (share: number) => void) {
  for (const o of stage.opened) {
    const [x0, y0] = stage.toScreen(o.x0, o.y0), [x1, y1] = stage.toScreen(o.x1, o.y1);
    ctx.save();
    ctx.beginPath();
    ctx.rect(x0, y0, x1 - x0, y1 - y0);
    ctx.clip();
    draw(o.share);
    ctx.restore();
  }
}

export function createStage(canvas: HTMLCanvasElement, world: World, base: string, layer: Layer, onMove: () => void, { room = ROOM, still: fixed = false }: Options = {}): Stage {
  // The ground is on a canvas of its own under the page's: the sea and the sky
  // move all the time, and the road over them needn't be drawn again for it.
  const under = document.createElement("canvas");
  under.setAttribute("aria-hidden", "true");
  under.style.cssText = "position:absolute;inset:0;width:100%;height:100%";
  canvas.before(under);
  // The roads and names are drawn on one of their own too, under the page's: a slow computer slides it along between two
  // drawings (as living.ts does its layers), and what is pointed at must stay where it is.
  const sheet = document.createElement("canvas");
  sheet.setAttribute("aria-hidden", "true");
  sheet.style.cssText = "position:absolute;inset:0;width:100%;height:100%;pointer-events:none";
  const ground = under.getContext("2d", { alpha: false })!, ctx = sheet.getContext("2d")!;
  let sheetAt: { x: number; y: number; scale: number } | null = null, sheetWhen = 0;      // where the camera was when it was drawn, and when
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  let width = 0, height = 0, dpr = 1;
  const camera = { x: 32, y: 30, scale: 16 };
  let goal: { x: number; y: number; scale: number } | null = null;    // where the camera is easing to
  let anchor: { px: number; py: number; gx: number; gy: number } | null = null;   // kept under the pointer while zooming
  let frame = 0, last = 0, stale = true;      // stale: the road's canvas is to be drawn
  let bare = true, landAt = "";               // bare: the ground's is, for a picture come in; and the view it was last drawn for
  let moved = "";

  // The camera ----------------------------------------------------------------

  const unit = world.unit ?? 1, [across, down] = world.ground.have[world.depth];
  const [x0, y0, x1, y1] = world.view ?? [0, 0, across * unit, down * unit], bounds = { x0, y0, x1, y1 };
  const whole = () => Math.min(width / (bounds.x1 - bounds.x0), Math.max(100, height - room.above - room.below) / (bounds.y1 - bounds.y0));
  const clampScale = (s: number) => Math.min(CLOSEST, Math.max(whole() * 0.8, s));
  const toScreen = (x: number, y: number): [number, number] => [(x - camera.x) * camera.scale + width / 2, (y - camera.y) * camera.scale + height / 2];
  const toGrid = (px: number, py: number): [number, number] => [(px - width / 2) / camera.scale + camera.x, (py - height / 2) / camera.scale + camera.y];

  // Terrain -------------------------------------------------------------------

  const tiles = fromBlocks(world.ground, base);
  const pictures = createPictures(() => {
    const across = (n: number) => (n * dpr) / (world.size * 0.64) + 1;       // (a tile is drawn at 0.64 of its size at the least)
    return Math.round(Math.min(KEPT_TILES * (512 / world.size) ** 2, Math.max(60, across(width) * across(height) * SCREENS)));
  }, () => refresh(), tiles.read);
  const tile = (z: number, x: number, y: number, load: boolean) =>
    (tiles.has(z, x, y) ? pictures.get(`${z}/${x}/${y}`, load) : null);

  const zoomFor = (scale: number) => Math.min(world.depth, Math.max(0, Math.ceil(world.depth + Math.log2((scale * dpr * unit) / world.size) - 0.35)));
  // While the camera eases to another zoom, the tiles it will end on are asked for at once, and those it only passes aren't.
  function ahead(z: number): boolean {
    if (!goal || stage.follow || zoomFor(goal.scale) === z) return false;
    const to = zoomFor(goal.scale), span = unit * 2 ** (world.depth - to), w = width / 2 / goal.scale, h = height / 2 / goal.scale;
    const x = anchor ? anchor.gx - (anchor.px - width / 2) / goal.scale : goal.x, y = anchor ? anchor.gy - (anchor.py - height / 2) / goal.scale : goal.y;
    for (let j = Math.floor((y - h) / span); j <= (y + h) / span; j++) for (let i = Math.floor((x - w) / span); i <= (x + w) / span; i++) tile(to, i, j, true);
    return true;
  }

  // While the map lies still, the next closer tiles about the pointer are fetched, or about the middle: a zoom in is
  // then sharp at once. Not for those who pay for every byte.
  const line = (navigator as { connection?: { saveData?: boolean; effectiveType?: string } }).connection, sparing = () => Boolean(line?.saveData || /[23]g/.test(line?.effectiveType ?? ""));
  let over: [number, number] | null = null, restsAt = "", rests = 0;
  canvas.addEventListener("pointermove", (e) => (over = e.pointerType === "mouse" ? [e.offsetX, e.offsetY] : null));
  canvas.addEventListener("pointerleave", () => (over = null));
  function warmNext() {
    const at = `${camera.x},${camera.y},${camera.scale}`;
    if (fixed || goal || at === restsAt) return;
    restsAt = at;
    clearTimeout(rests);
    rests = window.setTimeout(() => {
      const z = zoomFor(camera.scale) + 1;
      if (goal || stage.resting || z > world.depth || pictures.coming().length > 0 || sparing()) return void (restsAt = "");      // (looked at again with the next drawing)
      const span = unit * 2 ** (world.depth - z), [x, y] = toGrid(...(over ?? [width / 2, height / 2])), w = width / 4 / camera.scale, h = height / 4 / camera.scale;
      const step = world.ground.side, from = (v: number) => Math.floor(v / span / step) * step;
      for (let j = from(y - h); j <= (y + h) / span; j += step) for (let i = from(x - w); i <= (x + w) / span; i += step) tiles.warmBlock(z, i, j);
    }, RESTS);
  }

  function drawTerrain() {
    const z = zoomFor(camera.scale), passing = ahead(z);
    const span = unit * 2 ** (world.depth - z), side = 2 ** z - 1;
    const [gx0, gy0] = toGrid(0, 0), [gx1, gy1] = toGrid(width, height);
    // Edges on whole pixels of the screen, or the seams show.
    const px = (x: number) => Math.round(((x * span - camera.x) * camera.scale + width / 2) * dpr);
    const py = (y: number) => Math.round(((y * span - camera.y) * camera.scale + height / 2) * dpr);
    for (let y = Math.max(0, Math.floor(gy0 / span)); y <= Math.min(side, Math.floor(gy1 / span)); y++) {
      for (let x = Math.max(0, Math.floor(gx0 / span)); x <= Math.min(side, Math.floor(gx1 / span)); x++) {
        if (!tiles.has(z, x, y)) continue;
        const left = px(x), top = py(y), w = px(x + 1) - left, h = py(y + 1) - top;
        const image = tile(z, x, y, !passing);
        const fresh = image && !still.matches ? Math.min(1, pictures.age(image) / FADE) : 1;
        if (image && fresh === 1) {
          ground.drawImage(image, left, top, w, h);
          continue;
        }
        if (image) refresh();
        // Not here yet: its part of a wider tile that is, one of which is asked for too.
        for (let up = 1; up <= z; up++) {
          const part = 2 ** up, wide = tile(z - up, Math.floor(x / part), Math.floor(y / part), up === Math.min(3, z));
          if (!wide) continue;
          const cut = world.size / part;
          ground.drawImage(wide, (x % part) * cut, (y % part) * cut, cut, cut, left, top, w, h);
          break;
        }
        // Just here: it fades in over that.
        if (image) {
          ground.globalAlpha = fresh;
          ground.drawImage(image, left, top, w, h);
          ground.globalAlpha = 1;
        }
      }
    }
  }

  // Made once they are to show: they need the land's heights, which may come after the land itself.
  let lettered: ReturnType<typeof createNames> | null = null;
  const names = () => (lettered ??= createNames(world, base));

  // Frames --------------------------------------------------------------------

  function moveCamera(since: number) {
    const target = stage.follow ? layer.place() : null;
    const ease = (ms: number) => (still.matches ? 1 : 1 - Math.exp(-since / ms));
    if (goal) {
      camera.scale *= (goal.scale / camera.scale) ** ease(90);
      if (anchor) {
        camera.x = anchor.gx - (anchor.px - width / 2) / camera.scale;
        camera.y = anchor.gy - (anchor.py - height / 2) / camera.scale;
      } else if (!stage.follow) {
        camera.x += (goal.x - camera.x) * ease(90);
        camera.y += (goal.y - camera.y) * ease(90);
      }
      const there = anchor || stage.follow || Math.hypot(goal.x - camera.x, goal.y - camera.y) * camera.scale < 0.3;
      if (there && Math.abs(goal.scale / camera.scale - 1) < 0.001) goal = anchor = null;
      else redraw();
    }
    if (target) {
      camera.x += (target.x - camera.x) * ease(160);
      camera.y += (target.y - camera.y) * ease(160);
      if (Math.hypot(target.x - camera.x, target.y - camera.y) * camera.scale > 0.3) redraw();
    }
    camera.x = Math.min(bounds.x1, Math.max(bounds.x0, camera.x));
    camera.y = Math.min(bounds.y1, Math.max(bounds.y0, camera.y));
  }

  function draw(time: number) {
    frame = 0;
    const since = time - last < 100 ? time - last : 16;
    last = time;
    const all = stale;
    stale = false;
    moveCamera(since);
    // Not for the roads alone: a timeline that plays over a map at rest has those drawn anew each frame, and nothing else.
    const here = `${camera.x},${camera.y},${camera.scale},${under.width},${under.height}`;
    if (bare || here !== landAt) {
      bare = false;
      landAt = here;
      ground.fillStyle = world.ground.sea;
      ground.fillRect(0, 0, under.width, under.height);
      ground.imageSmoothingQuality = "high";
      drawTerrain();
    }
    warmNext();
    living.view({ ...camera, width, height, dpr }, layer.within?.() ?? null);
    if (!all) return;
    // Over a map at rest nothing else is drawn while a place opens: the roads, which are worked on for seconds after each move, held up its light.
    if (sheetAt && living.opening() && moved === `${camera.x},${camera.y},${camera.scale},${layer.stamp()}`) {
      redraw();
      return;
    }
    const wait = living.pace.step > 0 ? Math.min(SLIDES, living.pace.level.moving) : 0, k = sheetAt ? camera.scale / sheetAt.scale : 0;
    if (sheetAt && time - sheetWhen < wait && k > 0.8 && k < 1.25) {
      sheet.style.transform = `translate(${(sheetAt.x - camera.x) * camera.scale}px, ${(sheetAt.y - camera.y) * camera.scale}px) scale(${k})`;
      redraw();         // (and properly soon)
      return;
    }
    sheet.style.transform = "";
    sheetAt = { ...camera };
    sheetWhen = time;

    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, width, height);
    living.fleet.look({ x: camera.x * 512, y: camera.y * 512, per: 512 / camera.scale, width, height });
    const spots = layer.spots?.(stage) ?? [];
    layer.lines(ctx, stage);
    if (stage.named && stage.switches.lands) names().wide(ctx, stage);
    if (stage.named && names().near(ctx, stage, stage.switches, spots)) redraw();
    layer.marks(ctx, stage);
    const place = `${camera.x},${camera.y},${camera.scale},${layer.stamp()}`;
    if (place !== moved) onMove();      // (not for a picture come in)
    moved = place;
  }
  function next() {
    if (!frame && !stage.resting) frame = requestAnimationFrame(draw);
  }
  function refresh() {
    bare = true;
    next();
  }
  function redraw() {
    stale = true;
    next();
  }

  // Moving it -----------------------------------------------------------------

  function zoomAt(px: number, py: number, factor: number) {
    const scale = clampScale((goal?.scale ?? camera.scale) * factor);
    if (stage.follow) {
      anchor = null;
      goal = { x: camera.x, y: camera.y, scale };
    } else {
      const [gx, gy] = toGrid(px, py);
      anchor = { px, py, gx, gy };
      goal = { x: gx, y: gy, scale };
    }
    redraw();
  }
  canvas.addEventListener("wheel", (e) => {
    e.preventDefault();
    const by = Math.max(-240, Math.min(240, e.deltaY * (e.deltaMode === 1 ? 30 : 1)));
    zoomAt(e.offsetX, e.offsetY, Math.exp(-by * (e.ctrlKey ? 0.01 : 0.0022)));
  }, { passive: false });
  canvas.addEventListener("dblclick", (e) => zoomAt(e.offsetX, e.offsetY, 2));

  const held = new Map<number, { x: number; y: number }>();
  const fingers = () => {
    const [a, b] = [...held.values()];
    return b ? { apart: Math.hypot(a.x - b.x, a.y - b.y), x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 } : null;
  };
  canvas.addEventListener("pointerdown", (e) => {
    if (e.button !== 0) return;
    canvas.setPointerCapture(e.pointerId);
    held.set(e.pointerId, { x: e.offsetX, y: e.offsetY });
    goal = anchor = null;
    canvas.classList.add("grabbing");
  });
  canvas.addEventListener("pointermove", (e) => {
    const was = held.get(e.pointerId);
    if (!was || (was.x === e.offsetX && was.y === e.offsetY)) return;
    const before = fingers();
    held.set(e.pointerId, { x: e.offsetX, y: e.offsetY });
    const after = fingers();
    stage.follow = false;
    if (before && after && before.apart > 0) {    // two fingers: zoom about the middle of them, and move with it
      const [gx, gy] = toGrid(before.x, before.y);
      camera.scale = clampScale(camera.scale * (after.apart / before.apart));
      camera.x = gx - (after.x - width / 2) / camera.scale;
      camera.y = gy - (after.y - height / 2) / camera.scale;
    } else {
      camera.x -= (e.offsetX - was.x) / camera.scale;
      camera.y -= (e.offsetY - was.y) / camera.scale;
    }
    redraw();
  });
  const letGo = (e: PointerEvent) => {
    held.delete(e.pointerId);
    if (held.size === 0) canvas.classList.remove("grabbing");
  };
  canvas.addEventListener("pointerup", letGo);
  canvas.addEventListener("pointercancel", letGo);
  canvas.addEventListener("keydown", (e) => {
    const step = 120 / camera.scale;
    const by = ({ ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, -step], ArrowDown: [0, step] } as Record<string, number[]>)[e.key];
    if (by) {
      const from = goal && !anchor && !stage.follow ? goal : camera;
      stage.follow = false;
      stage.moveTo(from.x + by[0], from.y + by[1]);
    } else if (e.key === "+" || e.key === "=") stage.zoomBy(1.6);
    else if (e.key === "-") stage.zoomBy(1 / 1.6);
    else return;
    e.preventDefault();
  });

  const middle = (): [number, number] => [(bounds.x0 + bounds.x1) / 2, (bounds.y0 + bounds.y1) / 2 + (room.below - room.above) / 2 / whole()];
  let sized = false;
  new ResizeObserver(() => {
    if (canvas.clientWidth === 0) return;      // hidden: no scale fits a world into nothing
    width = canvas.clientWidth;
    height = canvas.clientHeight;
    dpr = Math.min(2, devicePixelRatio || 1);
    sheetAt = null;
    sheet.width = under.width = Math.round(width * dpr);
    sheet.height = under.height = Math.round(height * dpr);
    stale = bare = true;
    if (!sized && width > 0) {
      sized = true;
      const [x, y] = middle();
      Object.assign(camera, layer.home?.({ width, height }) ?? { x, y, scale: whole() });
    }
    cancelAnimationFrame(frame);
    draw(performance.now());      // at once: a resized canvas is empty
  }).observe(canvas);

  const stage: Stage = {
    follow: false,
    named: true,
    resting: false,
    get opened() {
      return living.opened();
    },
    get dark() {
      return living.dark();
    },
    sheet,
    get switches() {
      return living.switches;
    },
    get fleet() {
      return living.fleet;
    },
    camera,
    get zoom() {
      return camera.scale / whole();
    },
    get size() {
      return { width, height, dpr };
    },
    toScreen,
    toGrid,
    redraw,
    prepare: () => pictures.coming(),
    fit() {
      stage.follow = false;
      stage.moveTo(...middle(), whole());
    },
    zoomBy: (factor) => zoomAt(width / 2, height / 2, factor),
    moveTo(x, y, scale) {
      anchor = null;
      goal = { x: Math.min(bounds.x1, Math.max(bounds.x0, x)), y: Math.min(bounds.y1, Math.max(bounds.y0, y)), scale: clampScale(scale ?? goal?.scale ?? camera.scale) };
      redraw();
    },
  };
  const living = createLiving(world, `${base}/${world.ground.living}`, canvas, () => stage.resting, redraw);
  canvas.before(sheet);       // (over all of that)
  return stage;
}
