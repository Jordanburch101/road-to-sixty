// What moves on the relief, over its ground and under the roads: the sea with
// the Maelstrom in it, the lava and fel, the mist round Zephras Isle, and the
// cities that open under the pointer. The water and the mist are the relief
// viewer's own (scripts/relief/seaflow.js, whirl.js, islefog.js), plain
// scripts that webworld.py puts beside their pictures, loaded once the page
// has its first view: without them the ground is still, not broken.
import type { World } from "./journey";
import { createNight, dawnAt, lightFrom, nightCanvases, NOON, skyOver, type Sky } from "./night";
import { easing } from "./easing";
import { createFleet, type Stirs } from "./fleet";
import { createLifts } from "./lifts";
import { createBirds } from "./birds";
import { createFlyers } from "./flyers";
import { warmed } from "./warm";
import { createPace } from "./pace";
import { createPictures } from "./pictures";
import { createReveal } from "./reveal";
import { inOutline, type Outline } from "./outline";
import { createWells } from "./wells";
import { hush } from "./fog";

const UNIT = 512;               // the viewer's picture pixels a grid tile, which those scripts count in
const MARGIN = 64;              // pixels of all this drawn beyond the page's edges, to slide in as the map moves
const OPENS = 1500, SHUTS = 0.45;        // milliseconds in which a place opens, and the share of that in which it closes
const ARRIVES = 1200;           // and a layer to come in when it is first there
const EYE = [29300, 15700], RISES = 7000;       // the Maelstrom's place, and how long it takes to open (whirl.js has both)
const DUSK = 0.5, HOURLY = 0.16;                // seconds: how slowly the light goes after what it should be, when it is chosen, and by the clock
const WITHIN = 0.85;            // how much of a cave's light is left by night
const SHARPER = [2, 2.6];        // screen pixels a picture pixel: from where to where a city's sharper picture takes over from the map's own tiles
const SOON = 0.18;              // of the page's width: a city this wide is fetched before the pointer is on it

type Water = { sea: number[]; canvas: HTMLCanvasElement; under: boolean; quality: number; risen?: number; boats?: Stirs[]; eddy?: { ready: boolean } | null; hush?: ReturnType<typeof hush.still>; draw(cx: number, cy: number, scale: number, w: number, h: number, seconds: number, now: number): boolean };
type Mist = { sea: number[]; canvas: HTMLCanvasElement; ready: boolean; apart: boolean; seen(...box: number[]): boolean; draw(...view: number[]): boolean };
type Box = { x: number; y: number; w: number; h: number };
type City = Box & { name: string; cut: boolean; folder: string; piece: number; pixels: [number, number]; pieces: [number, number][]; open: number; cave?: boolean; come: number; from: [number, number]; asked?: number; outline?: Outline };       // come: how far it has opened, evenly; open: the same, eased; outline: where it opens, if not in all its box
// A city as it stands, closed, sharper than the map's own tiles have it ("closer" in cities-2.json).
type Closer = Pick<City, "x" | "y" | "w" | "h" | "folder" | "piece" | "pixels" | "pieces">;
type Cave = [file: string, name: string, x: number, y: number, w: number, h: number];
const CAVE = 1 << 20;           // a piece larger than any cave: each is one picture
type Scripts = {
  RELIEF_WATER?: object;
  RELIEF_FOG?: Box;
  seaFlow?: (meta: object, base: string, changed: () => void, fog: Box | undefined, fogBase: string, whirlBase: string) => Water | null;
  isleFog?: (meta: Box, base: string, ready: () => void) => Mist | null;
};
export type LightSwitches = {
  night: boolean;
  hour: number | null;          // the hour of the day the sky shows, in place of night
  depth: number;                // how much of that hour's light it takes, 0 to 1
  clouds: boolean;
  mists: boolean;
  waves: boolean;
  lands: boolean;               // the names (names.ts)
  towns: boolean;
  fleet: boolean;               // boats and zeppelins (fleet.ts), lifts (lifts.ts), and what flies the flight paths (flyers.ts)
};
export type View = { x: number; y: number; scale: number; width: number; height: number; dpr: number };

export function createLiving(world: World, folder: string, page: HTMLCanvasElement, resting: () => boolean, turned: () => void) {
  const holder = document.createElement("div"), top = document.createElement("canvas"), pen = top.getContext("2d")!;
  holder.setAttribute("aria-hidden", "true");
  holder.style.cssText = "position:absolute;inset:0;overflow:hidden;pointer-events:none";
  const whole = `position:absolute;left:${-MARGIN}px;top:${-MARGIN}px;width:calc(100% + ${MARGIN * 2}px);height:calc(100% + ${MARGIN * 2}px)`;
  top.style.cssText = whole;
  holder.append(top);
  page.before(holder);
  const still = matchMedia("(prefers-reduced-motion: reduce)"), sea = (world.ground.sea.match(/\d+/g) ?? []).map(Number);
  let night: ReturnType<typeof createNight> | null = null;
  const switches: LightSwitches = { night: false, hour: null, depth: 1, clouds: true, mists: true, waves: true, lands: true, towns: true, fleet: true };
  const light = easing(9);      // the sky's five numbers, the three of where its light comes from, and the morning's mist
  let sky: Sky = NOON, skyWas = 0, told = 0, toldDark = 0;
  const pictures = createPictures(56, () => paint(true));
  let water: Water | null = null, mist: Mist | null = null, cities: City[] = [], closer: Closer[] = [];
  // Under the mist and the night, as the ground is.
  const boats = document.createElement("canvas"), fleet = createFleet(folder, () => {
    paint(true);
    turned();
  });
  boats.style.cssText = `${whole};display:none`;
  top.after(boats);
  const lamps = document.createElement("canvas");       // the boats' and zeppelins' lit windows and lamps, over the night
  lamps.style.cssText = `${whole};display:none`;
  // The rooms of an opened cave, over the night: under the ground it is as light then as by day.
  const underLight = document.createElement("canvas"), roomPen = underLight.getContext("2d")!;
  underLight.style.cssText = `${whole};display:none`;
  const flyers = createFlyers(folder, () => paint(true));
  flyers.canvas.style.cssText = `${whole};display:none`;
  boats.after(flyers.canvas);
  const birds = createBirds(folder, () => paint(true));         // (over the lifts and the boats, under what is larger)
  birds.canvas.style.cssText = `${whole};display:none`;
  const lifts = createLifts(folder, () => paint(true));
  lifts.canvas.style.cssText = `${whole};display:none`;
  boats.after(lifts.canvas, birds.canvas);
  const wells = createWells(folder, () => paint(true));          // (over the night: it is their own light)
  wells.canvas.style.cssText = `${whole};display:none;mix-blend-mode:screen`;
  boats.after(wells.canvas);
  const pace = createPace(), reveal = createReveal();
  let lets: Record<string, { in: [number, number][]; way?: string }> = {};       // the ways into each, and for a city the file of its rooms (relief/ways.py)
  let opening = false, openedAt = 0;        // whether one is on its way, and when they were last drawn
  let risen = 0;                            // how far the Maelstrom has opened
  let shown = "";                           // which of the switches it was last drawn with
  let judged = Infinity;                    // from when: a page still loading stutters on any computer
  let misty = [0, 0];                       // where the mist's canvas lies on the page
  let drawn: View | null = null;            // the view all this was last drawn for
  let within: [number, number] | null = null;
  let view: View | null = null, pointer: [number, number] | null = null, last = 0, waiting = 0;

  const script = (src: string) => new Promise<void>((done, failed) => {
    const tag = document.createElement("script");
    tag.src = `${folder}/${src}`;
    tag.onload = () => done();
    tag.onerror = () => failed(new Error(tag.src));
    document.head.append(tag);
  });
  const breath = () => new Promise<void>((done) => requestAnimationFrame(() => setTimeout(done)));
  async function load() {
    try {
      await fill();
    } finally {
      judged = performance.now() + 1500;
    }
  }
  async function fill() {
    const ready = warmed();
    await breath();       // (the land first)
    const found = fetch(`${folder}/cities-2.json`).then((r) => r.json()).then((list: (City & { closer?: boolean })[]) => {
      closer = list.filter((c) => c.closer);
      cities = list.filter((c) => !c.closer).map((c) => ({ ...c, open: 0, come: 0, from: [0.5, 0.5] }));
    });
    found.catch(() => {});
    // (after the cities, or theirs would take the place of these)
    found.then(() => fetch(`${folder}/caves.json`)).then((r) => (r.ok ? r.json() : [])).then((list: Cave[]) => {
      cities = [...cities, ...list.map(([file, name, x, y, w, h]) => ({ name: `cave ${name}`, x, y, w, h, folder: `caves/${file}`, cut: false, piece: CAVE, pixels: [w, h] as [number, number], pieces: [[0, 0]] as [number, number][], open: 0, come: 0, from: [0.5, 0.5] as [number, number], cave: true }))];
    }).catch((e) => console.warn("The caves did not load:", e));
    fetch(`${folder}/ways-2.json`).then((r) => (r.ok ? r.json() : {})).then((w: typeof lets) => (lets = w)).catch((e) => console.warn("The ways into the caves did not load:", e));
    // (what follows a ? is a new one each time a script changes in the art's folder, or browsers would keep the last for a month)
    await Promise.all(["water/water.js", "whirl/whirl.js", "water/seaflow.js?wake", "fog/isle.js", "fog/islefog.js"].map(script));
    await ready;
    const canvases = await nightCanvases(breath, layerSize());
    const all = window as unknown as Scripts, again = () => paint(true);
    if (all.RELIEF_WATER && all.seaFlow) water = all.seaFlow(all.RELIEF_WATER, `${folder}/water/`, again, all.RELIEF_FOG, `${folder}/`, `${folder}/whirl/`);
    await breath();
    if (all.RELIEF_FOG && all.isleFog) mist = all.isleFog(all.RELIEF_FOG, `${folder}/`, again);
    if (water) {
      water.sea = sea;
      water.canvas.style.cssText = whole;
      holder.prepend(water.canvas);
    }
    if (mist) {
      mist.sea = sea;
      mist.canvas.style.position = "absolute";
      flyers.canvas.after(mist.canvas);       // (under the night)
    }
    paint(true);
    await breath();
    if (canvases) night = createNight(folder, () => paint(true), canvases);
    if (night) for (const canvas of [night.shade, night.air, night.glow]) {
      if (!canvas) continue;
      canvas.style.cssText += `;${whole}`;
      holder.append(canvas);
    }
    if (night) holder.append(underLight, lamps, wells.canvas);
    paint(true);
    await night?.loading.catch(() => {});
  }

  page.addEventListener("pointermove", (e) => {
    if (e.pointerType !== "mouse") return;
    pointer = [e.offsetX, e.offsetY];
    if (!waiting) next();
  });
  page.addEventListener("pointerleave", () => (pointer = null));
  // A finger doesn't hover: a tap opens the city under it, and one elsewhere closes it. Kept as a place, as the map goes on being moved.
  let tapped: [number, number] | null = null, down: [number, number] | null = null;
  page.addEventListener("pointerdown", (e) => (down = e.pointerType === "mouse" || !e.isPrimary ? null : [e.offsetX, e.offsetY]));
  page.addEventListener("pointerup", (e) => {
    if (!down || !view || Math.hypot(e.offsetX - down[0], e.offsetY - down[1]) > 8) return;
    tapped = [view.x * UNIT + ((e.offsetX - view.width / 2) * UNIT) / view.scale, view.y * UNIT + ((e.offsetY - view.height / 2) * UNIT) / view.scale];
    down = null;
    if (!waiting) next();
  });
  // Shown at last, a layer comes in softly rather than at once.
  const come = new Set<HTMLCanvasElement>();
  function appear(canvas: HTMLCanvasElement | null | undefined) {
    if (!canvas || come.has(canvas) || canvas.style.display === "none") return;
    come.add(canvas);
    if (!still.matches) canvas.animate([{ opacity: 0 }, { opacity: 1 }], { duration: ARRIVES, easing: "ease-out" });
  }

  // The pixels of a layer at its finest, its margin counted. (As paint() has it, or it would be made again at once.)
  function layerSize(): [number, number] {
    const { width, height, dpr } = view!, f = Math.min(1, (1.5 / dpr) * pace.level.fine);
    return [Math.round(Math.round((width + MARGIN * 2) * dpr) * f), Math.round(Math.round((height + MARGIN * 2) * dpr) * f)];
  }

  // moved: the view or a picture in it has changed, so nothing waits its turn.
  // Painting it for each frame of a moving map would cost a fast screen's computer dear: in between it is slid along.
  function paint(moved: boolean) {
    if (!view) return;
    const now = performance.now(), since = now - last, { fine, moving, resting: calm, frozen } = pace.level;
    if (since < (moved ? moving : calm) && slid()) {
      // (they are few and light to draw, and what flies is seen to jump long before the sea is: so at every chance)
      if (!moved && fine === 1 && drawn === view && flew) fly();
      if (!moved && opening && drawn === view) {
        const { x, y, dpr } = view, w = Math.round((view.width + MARGIN * 2) * dpr), h = Math.round((view.height + MARGIN * 2) * dpr), scale = (view.scale * dpr) / UNIT;
        openCities(x * UNIT - w / 2 / scale, y * UNIT - h / 2 / scale, scale, w, h, dpr);
      }
      return;
    }
    last = now;
    drawn = view;
    for (const part of holder.children) (part as HTMLElement).style.transform = "";
    const { x, y, dpr } = view, w = Math.round((view.width + MARGIN * 2) * dpr), h = Math.round((view.height + MARGIN * 2) * dpr);
    const cx = x * UNIT, cy = y * UNIT, scale = (view.scale * dpr) / UNIT, seconds = still.matches || frozen ? 100 : 100 + now / 1000;
    let stirred = false;
    if (water) {
      // (one from before it knew of boats has none)
      if (water.boats) water.boats = switches.fleet ? fleet.stirs(w, h, cx - w / 2 / scale, cy - h / 2 / scale, scale, dpr) : [];
      water.quality = Math.min(1, (1.5 / dpr) * fine);
      water.hush = hush.still();      // (its waves die away over land and sea not yet found: they are still)
      water.risen = rise(water, Math.abs(EYE[0] - cx) < w / 2 / scale && Math.abs(EYE[1] - cy) < h / 2 / scale, since, Boolean(frozen));
      water.canvas.style.display = switches.waves && water.draw(cx, cy, scale, w, h, seconds, 0) ? "block" : "none";
      stirred = Boolean(water.boats) && water.canvas.style.display === "block";
    }
    const x0 = cx - w / 2 / scale, y0 = cy - h / 2 / scale;
    openCities(x0, y0, scale, w, h, dpr);
    const sail = switches.fleet && fleet.draw(boats, w, h, x0, y0, scale, dpr, stirred, lamps, sky[3]);
    boats.style.display = sail ? "block" : "none";
    lamps.style.display = sail && sky[3] > 0 ? "block" : "none";
    fly();
    // (Zephras Isle's moving mist only once it is found: till then the still fog painted round it is all there is)
    const isle = (window as unknown as Scripts).RELIEF_FOG, unfound = isle && hush.hidden((isle.x + isle.w / 2) / UNIT, (isle.y + isle.h / 2) / UNIT);
    if (mist && unfound) mist.canvas.style.display = "none";
    else if (mist) drawMist(mist, x0, y0, x0 + w / scale, y0 + h / scale, scale, dpr, seconds, fine);
    turnSky(now);
    // (the names are lit by it)
    if (Math.abs(sky[3] - toldDark) > 0.03 || (sky[3] !== toldDark && (sky[3] === 0 || sky[3] === 1))) {
      toldDark = sky[3];
      turned();
    }
    const open = cities.filter((c) => c.open > 0).map((c) => ({ name: c.name, share: c.open }));
    // (the roads in it show as it opens)
    const most = Math.max(0, ...cities.map(roadsIn));
    if (most !== told) {
      told = most;
      turned();
    }
    night?.draw({ left: x0 / UNIT, top: y0 / UNIT, tile: view.scale * dpr, w, h, seconds, from: light.now.slice(5, 8), dawn: light.now[8], sky, clouds: switches.clouds, mists: switches.mists, dpr, fine: Math.min(1, (1.5 / dpr) * fine), still: still.matches || Boolean(frozen), open, moving: sail && sky[3] > 0 ? fleet.lamps(w, h, x0, y0, scale, dpr) : [] });
    for (const part of [water?.canvas, mist?.canvas, night?.shade, night?.air, night?.glow]) if (part?.style.display === "block") appear(part);
  }

  // The creatures on the flight paths, the lifts and the birds, for the view the rest was last drawn for.
  let flew = false;
  function fly() {
    if (!drawn) return;
    const { x, y, dpr } = drawn, w = Math.round((drawn.width + MARGIN * 2) * dpr), h = Math.round((drawn.height + MARGIN * 2) * dpr), scale = (drawn.scale * dpr) / UNIT;
    flew = switches.fleet && flyers.draw(w, h, x * UNIT - w / 2 / scale, y * UNIT - h / 2 / scale, scale, dpr, cities.filter((c) => c.open > 0));
    flyers.canvas.style.display = flew ? "block" : "none";
    const lifted = switches.fleet && lifts.draw(w, h, x * UNIT - w / 2 / scale, y * UNIT - h / 2 / scale, scale, dpr);
    lifts.canvas.style.display = lifted ? "block" : "none";
    const winged = switches.fleet && birds.draw(w, h, x * UNIT - w / 2 / scale, y * UNIT - h / 2 / scale, scale, dpr);
    birds.canvas.style.display = winged ? "block" : "none";
    const glow = wells.draw(w, h, x * UNIT - w / 2 / scale, y * UNIT - h / 2 / scale, scale, dpr);
    wells.canvas.style.display = glow ? "block" : "none";
    flew ||= lifted || winged || glow;
  }

  // The Maelstrom opens the first time it can be seen: not behind the loading screen, nor off the page's edge. A frame
  // that comes late holds it up, rather than skipping some of it. Where nothing moves it is simply there.
  function rise(sea: Water, seen: boolean, since: number, frozen: boolean): number {
    const root = document.documentElement.classList, covered = root.contains("map-there") && !root.contains("map-shown");
    if (still.matches || frozen) risen = 1;
    else if (risen < 1 && seen && !covered && sea.eddy?.ready) risen = Math.min(1, risen + Math.min(since, 100) / RISES);
    return risen;
  }

  // Moves what is drawn to where the view is now. False if it was drawn for one too far off, whose edge would show.
  function slid(): boolean {
    if (!view || !drawn || view.width !== drawn.width || view.height !== drawn.height || view.dpr !== drawn.dpr) return false;
    const k = view.scale / drawn.scale, dx = (drawn.x - view.x) * view.scale, dy = (drawn.y - view.y) * view.scale;
    const room = (MARGIN + view.width / 2) * k - view.width / 2, tall = (MARGIN + view.height / 2) * k - view.height / 2;
    if (Math.abs(dx) > room || Math.abs(dy) > tall || k > 1.25) return false;
    const by = k === 1 && dx === 0 && dy === 0 ? "" : `translate(${dx}px, ${dy}px) scale(${k})`;
    for (const part of holder.children) {
      const { style } = part as HTMLElement, [left, up] = part === mist?.canvas ? misty : [-MARGIN, -MARGIN];
      // about the middle of the page, wherever the part itself lies
      if (by) style.transformOrigin = `${view.width / 2 - left}px ${view.height / 2 - up}px`;
      style.transform = by;
    }
    return true;
  }

  // The sky, where its light comes from and the morning's mist, all of a piece after what they should be.
  function turnSky(now: number) {
    const { night: chosen, hour, depth } = switches, at = hour ?? (chosen ? 22.5 : 12), over = skyOver(at);
    const to = [...over.map((v, i) => NOON[i] + (v - NOON[i]) * (hour === null ? 1 : depth)), ...lightFrom(at), dawnAt(at)];
    const since = still.matches || skyWas === 0 ? Infinity : Math.min(pace.level.frozen ? 1 : 0.1, (now - skyWas) / 1000);
    skyWas = now;
    light.go(to, since / (hour === null ? DUSK : HOURLY));
    sky = light.now.slice(0, 5);
  }

  function drawMist(m: Mist, x0: number, y0: number, x1: number, y1: number, scale: number, dpr: number, seconds: number, fine: number) {
    const box = (window as unknown as Scripts).RELIEF_FOG!;
    const a = Math.max(box.x, x0), b = Math.max(box.y, y0), c = Math.min(box.x + box.w, x1), d = Math.min(box.y + box.h, y1), s = m.canvas.style;
    const show = m.ready && c > a && d > b && m.seen(a, b, c, d);
    s.display = show ? "block" : "none";
    if (!show) return;
    const w = (c - a) * scale, h = (d - b) * scale;
    misty = [((a - x0) * scale) / dpr - MARGIN, ((b - y0) * scale) / dpr - MARGIN];
    s.left = `${misty[0]}px`;
    s.top = `${misty[1]}px`;
    s.width = `${w / dpr}px`;
    s.height = `${h / dpr}px`;
    m.apart = Boolean(water?.under);
    // (to sizes a good step apart: a canvas is made anew for each, and at the page's edge it is another every frame)
    const step = (v: number) => Math.max(64, Math.ceil((v * fine) / 1.5 / 128) * 128);
    m.draw(a, b, c, d, step(w), step(h), seconds);
  }

  // Whether the roads in a place show in full. To draw them again for each step of its opening held up every frame of it, where there
  // are many: they come once it is open.
  const roadsIn = (c: City) => (c.come === 1 ? 1 : 0);
  const pieceOf = (c: Pick<City, "folder">, i: number, j: number) => pictures.get(`${folder}/${c.folder}/${i}_${j}.webp`);
  // A piece of a place, where it lies on the page: its edges on whole pixels, or the joins show.
  function lay(to: CanvasRenderingContext2D, c: Closer, i: number, j: number, picture: CanvasImageSource, left: number, up: number, k: number) {
    const a = Math.round(left + i * c.piece * k), b = Math.round(up + j * c.piece * k);
    to.drawImage(picture, a, b, Math.round(left + Math.min(c.pixels[0], (i + 1) * c.piece) * k) - a, Math.round(up + Math.min(c.pixels[1], (j + 1) * c.piece) * k) - b);
  }
  // The cities' sharper pictures, closed, each piece as it comes. False if there are none in view, or the map is not that close.
  function drawCloser(x0: number, y0: number, scale: number, w: number, h: number): boolean {
    const share = Math.min(1, (scale - SHARPER[0]!) / (SHARPER[1]! - SHARPER[0]!));
    let any = false;
    if (share > 0) for (const c of closer) {
      const left = (c.x - x0) * scale, up = (c.y - y0) * scale, k = (c.w * scale) / c.pixels[0], side = c.piece * k;
      for (const [i, j] of c.pieces) {
        if (left + i * side > w || up + j * side > h || left + (i + 1) * side < 0 || up + (j + 1) * side < 0) continue;
        const picture = pieceOf(c, i, j);
        if (!picture) continue;
        pen.globalAlpha = share;
        lay(pen, c, i, j, picture, left, up, k);
        any = true;
      }
    }
    pen.globalAlpha = 1;
    return any;
  }
  let sharper = false;          // whether any of that was drawn last time
  function openCities(x0: number, y0: number, scale: number, w: number, h: number, dpr: number) {
    const now = performance.now(), since = Math.min(50, now - openedAt), some = cities.some((c) => c.come > 0), atOnce = still.matches || Boolean(pace.level.frozen);
    openedAt = now;
    opening = false;
    if (top.width !== w || top.height !== h) Object.assign(top, { width: w, height: h });
    else if (some || sharper) pen.clearRect(0, 0, w, h);
    sharper = drawCloser(x0, y0, scale, w, h);
    const at = pointer && [x0 + ((pointer[0] + MARGIN) * dpr) / scale, y0 + ((pointer[1] + MARGIN) * dpr) / scale];
    // (of several there, the one it is nearest the middle of, for its size: caves lie side by side, and their boxes overlap)
    // (a quarter of a city opens in its own outline, and before anything whose box reaches over it)
    const off = (c: City, p: number[]) => c.outline ? (inOutline(p[0]!, p[1]!, c.outline) ? 0 : 1) : Math.max(Math.abs((p[0] - c.x) / c.w - 0.5), Math.abs((p[1] - c.y) / c.h - 0.5));
    const under = (p: number[] | null) => p && cities.reduce<City | null>((best, c) => (off(c, p) <= 0.5 && (!best || off(c, p) < off(best, p)) ? c : best), null);
    const over = under(at ?? tapped), entered = under(within);
    const dark = sky[3];
    let lit = false;
    for (const c of cities) {
      const left = (c.x - x0) * scale, up = (c.y - y0) * scale, wide = c.w * scale;
      const inView = left < w && up < h && left + wide > 0 && up + c.h * scale > 0;
      // (from far off a city is a speck, and the pointer is always on one; and none opens on land not yet found)
      const wanted = (c === over || c === entered) && wide > w * 0.05 && !hush.hidden((c.x + c.w / 2) / UNIT, (c.y + c.h / 2) / UNIT);
      if (!inView || (!wanted && c.open === 0 && wide < w * SOON)) {
        c.open = c.come = 0;
        c.asked = undefined;
        continue;
      }
      const parts = c.pieces.map(([i, j]) => ({ i, j, picture: c.cave ? pictures.get(`${folder}/${c.folder}.webp`) : pieceOf(c, i, j) }));
      if (parts.some((p) => !p.picture)) continue;           // it opens whole, once all of it is there
      const ways = c.cave ? c.folder.split("/")[1].split("-")[0] : c.name, { in: gates, way: rooms_ } = lets[ways] ?? {};
      if (c.come === 0 && wanted) {
        // (by the gate nearest to where it is pointed at, or gone into; there itself if none is known)
        const p = c === over ? (at ?? tapped)! : within!, [px, py] = [Math.max(0, Math.min(1, (p[0] - c.x) / c.w)), Math.max(0, Math.min(1, (p[1] - c.y) / c.h))];
        const to = (g: [number, number]) => Math.hypot((g[0] - px) * c.w, (g[1] - py) * c.h);
        c.from = gates?.reduce((a, b) => (to(b) < to(a) ? b : a)) ?? [px, py];
      }
      const inside = wanted || c.come > 0 ? (c.cave ? `${c.folder}-lit.webp` : rooms_) : undefined, rooms = inside ? pictures.get(`${folder}/${inside}`) : null;
      // (its rooms are waited for, but not for ever)
      if (c.come === 0 && inside && !rooms && !atOnce && now - (c.asked ??= now) < 1500) continue;
      c.come = Math.max(0, Math.min(1, c.come + (atOnce ? 1 : since / OPENS) * (wanted ? 1 : -1 / SHUTS)));
      c.open = c.come * c.come * (3 - 2 * c.come);
      if (c.come === 0) continue;
      const k = wide / c.pixels[0];
      const coming = reveal.draw(pen, { key: c.folder, left, top: up, wide, tall: c.h * scale, from: c.from, rooms, picture(to) {
        for (const { i, j, picture } of parts) lay(to, c, i, j, picture!, left, up, k);
      } }, c.come);
      opening ||= coming;
      if (c.cave && dark > 0 && rooms) {
        if (!lit) {
          if (underLight.width !== w || underLight.height !== h) Object.assign(underLight, { width: w, height: h });
          else roomPen.clearRect(0, 0, w, h);
          lit = true;
        }
        const laid = (to: CanvasRenderingContext2D) => to.drawImage(rooms, Math.round(left), Math.round(up), Math.round(left + wide) - Math.round(left), Math.round(up + c.h * scale) - Math.round(up));
        if (coming) reveal.byNight(roomPen, laid, dark * WITHIN);
        else {
          roomPen.globalAlpha = dark * WITHIN;
          laid(roomPen);
        }
      }
    }
    underLight.style.display = lit ? "block" : "none";
  }

  // On by itself while it is on the screen. With less movement asked for, only until nothing is opening or closing.
  function next() {
    waiting = requestAnimationFrame((now) => {
      waiting = 0;
      if (resting()) return;
      // (the timeline's own loading goes on after the land is there)
      const root = document.documentElement.classList;
      if (root.contains("map-there") && !root.contains("map-shown")) judged = Math.max(judged, now + 1500);
      if (now > judged) pace.tick(now);
      paint(false);
      if (!still.matches || pointer || drawn !== view) next();
    });
  }
  return {
    switches,
    pace,
    fleet,
    dark: () => sky[3],
    // Whether a place is opening or closing just now.
    opening: () => opening,
    // What is open just now, on the grid, and how far.
    opened: () => cities.filter((c) => roadsIn(c) > 0).map((c) => ({ x0: c.x / UNIT, y0: c.y / UNIT, x1: (c.x + c.w) / UNIT, y1: (c.y + c.h) / UNIT, share: roadsIn(c) })),
    // Told of every view the ground is drawn for, in the same frame.
    // inside: where a replay's road is under the land just now, which opens over it.
    view(v: View, inside: { x: number; y: number } | null = null) {
      const at: typeof within = inside && [inside.x * UNIT, inside.y * UNIT];
      const first = !view, shows = `${switches.night},${switches.clouds},${switches.mists},${switches.waves},${switches.fleet}`;
      // Told of each frame of a timeline that plays, too: over a map at rest the sea keeps its own time, or it would be
      // drawn twice as often as it is for one that stands still.
      const same = view !== null && shows === shown && v.x === view.x && v.y === view.y && v.scale === view.scale && v.width === view.width && v.height === view.height && v.dpr === view.dpr && String(at) === String(within);
      shown = shows;
      view = v;
      within = at;
      if (first) load().catch((e) => console.warn("The relief's water and mist did not load:", e));
      paint(!same || still.matches || Boolean(pace.level.frozen));
      if (!waiting) next();
    },
  };
}
