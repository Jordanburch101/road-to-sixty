// The names on the relief: lands and seas from far off, then the zones, then
// towns, and close up the small places, each where the game has it
// (scripts/relief/places.py). Smooth Map's Names.lua does the same in the game,
// with pictures of these letters (its assets' names.py): change all three.
import { FRIZ, loadFriz } from "./font";
import { toGrid, TILE_YARDS, type World } from "./journey";
import type { Spot, Stage } from "./stage";

// The two continents' names lie over the middle of their zones; these by hand, on the grid.
const SEAS: { text: string; x: number; y: number; size: number }[] = [
  { text: "The Great Sea", x: 57.2, y: 10.2, size: 26 },
  { text: "The Maelstrom", x: 57.2, y: 37.6, size: 19 },
  { text: "The Veiled\nSea", x: 25.2, y: 19.4, size: 16 },
  { text: "Zephras Isle", x: 56.9, y: 22.6, size: 16 },
];
const LANDS: Record<string, string[]> = { 0: ["Eastern", "Kingdoms"], 1: ["Kalimdor"] };
// The zoom each kind comes in over, and goes out over: of lands and zones in times the whole world's, which a large
// screen shows larger; of towns and places in pixels a grid tile.
const LAND_OUT = [1.25, 1.75], ZONE_IN = [1.25, 1.8], TOWN_IN = [58, 90], PLACE_IN = [230, 330];
const LETTERS = `"${FRIZ}", "Marcellus", serif`;

// How each kind of name is lettered. spaced: between letters, in letters' sizes; small: the height of every letter but a
// word's first, all of them capitals, as on the game's painted maps; glow: a soft light round it, as there
type Look = { fill: string; edge: string; wide: number; spaced: number; small?: number; glow?: string };
// The lettering painted on the game's own maps: dark ink in a warm glow, spaced capitals, and a town's in yellow.
const INK = { fill: "#3a2208", edge: "rgba(255,222,140,0.55)", wide: 0.14, glow: "rgba(255,214,120,0.95)", small: 0.8 };
// By night there is less light behind the ink: as bright as by day, the names stood out like signs.
const NIGHT = { fill: "#120a05", edge: "rgba(176,146,92,0.5)", glow: "rgba(150,122,74,0.85)" }, NIGHT_TOWN = { fill: "#cda63c", edge: "#1a0e05" };
const looks: Record<"sea" | "land" | "zone" | "town" | "place", Look> = {
  sea: { ...INK, spaced: 0.24 },
  land: { ...INK, spaced: 0.24 },
  zone: { ...INK, edge: "rgba(255,222,140,0.75)", wide: 0.18, spaced: 0.16 },
  town: { fill: "#ffd84a", edge: "#3a1f06", wide: 0.24, spaced: 0.1, small: 1 },
  place: { ...INK, fill: "#2a1604", edge: "rgba(255,228,158,0.9)", wide: 0.3, spaced: 0.07 },      // (so small, the ink needs more light behind it)
};

const COMES = 180;                // milliseconds in which one comes in where there was no room before

type Name = { text: string; x: number; y: number };
const ramp = (v: number, a: number, b: number) => Math.min(1, Math.max(0, (v - a) / (b - a)));

export function createNames(world: World, base: string) {
  const zones = world.zones.flatMap((z) => {
    const at = toGrid(world, z.c, z.x, z.y);
    return at ? [{ text: z.name, x: at[0], y: at[1], wide: z.w / TILE_YARDS }] : [];
  }).sort((a, b) => b.wide - a.wide);
  const placed = (kind: string): Name[] => (world.places ?? []).flatMap((p) => {
    const at = p.kind === kind ? toGrid(world, p.c, p.x, p.y) : null;
    return at ? [{ text: p.text, x: at[0], y: at[1] }] : [];
  });
  const towns = placed("town"), places = placed("place");
  const lands = Object.entries(LANDS).map(([c, lines]) => {
    const own = world.zones.filter((z) => String(z.c) === c).map((z) => toGrid(world, z.c, z.x, z.y)!);
    const mid = (n: 0 | 1) => (Math.min(...own.map((p) => p[n])) + Math.max(...own.map((p) => p[n]))) / 2;
    return { lines, x: mid(0), y: mid(1) };
  });

  const still = matchMedia("(prefers-reduced-motion: reduce)");

  // What is lettered already this frame, the lands' and seas' first: a name that would run into one, however faint that is
  // as it goes, is left out until there is room.
  let taken: [number, number, number, number][] = [], wides: typeof taken = [];
  const crosses = (x: number, y: number, w: number, h: number) => taken.some((t) => x - w < t[2] && x + w > t[0] && y - h < t[3] && y + h > t[1]);
  function take(x: number, y: number, w: number, h: number) {
    if (crosses(x, y, w, h)) return false;
    taken.push([x - w, y - h, x + w, y + h]);
    return true;
  }
  // Where a name goes: at its own place, or moved up or down a little if something there would lie on it, or where another
  // name is. Where it went last is tried first, or it would hop to and fro as the map is zoomed. null: there is no room.
  // It gets there in a moment, rather than jump, as a replay lays its marks.
  const went = new Map<string, number>(), lies = new Map<string, { off: number; when: number; come: number; turn: number }>();
  let gliding = false, turn = 0;       // (turn: how many times they have been drawn)
  function settle(name: string, x: number, y: number, w: number, h: number, moves: number[], spots: Spot[]) {
    const last = went.get(name) ?? 0;
    let best = -1, least = Infinity;
    for (const n of [last, ...moves.keys()]) {
      const at = y + (moves[n] ?? 0);
      if (taken.some((t) => x - w < t[2] && x + w > t[0] && at - h < t[3] && at + h > t[1])) continue;
      const under = spots.reduce((sum, s) => sum + (Math.abs(s.x - x) < w + s.r - 3 && Math.abs(s.y - at) < h + s.r - 4 ? 1 : 0), 0);
      if (under < least) {
        best = n;
        least = under;
      }
      if (under === 0) break;
    }
    if (best < 0) {
      lies.delete(name);
      return null;
    }
    went.set(name, best);
    const to = moves[best] ?? 0, now = performance.now(), one = lies.get(name);
    // (one that wasn't there the last time is where it should be at once, and comes in softly. By turns, not by the clock: a slow
    // computer's are far apart, and each name began again at every one)
    const was = one && one.turn === turn - 1 ? one : null, off = was && !still.matches ? was.off + (to - was.off) * (1 - Math.exp(-(now - was.when) / 90)) : to;
    const there = Math.abs(to - off) < 0.4, come = still.matches ? 1 : was ? Math.min(1, was.come + (now - was.when) / COMES) : 0;
    // On its way it may not cross another: it is there at once if it would.
    const at = there || crosses(x, y + off, w, h) ? to : off;
    take(x, y + at, w, h);
    lies.set(name, { off: at, when: now, come, turn });
    if (at !== to || come < 1) gliding = true;
    return { at: y + at, come };
  }
  // (setting a font is dear too, so it is only done where letters are measured or drawn)
  function dress(pen: CanvasRenderingContext2D, size: number, spaced: number) {
    pen.font = `400 ${size}px ${LETTERS}`;
    pen.letterSpacing = `${size * spaced}px`;
  }
  // A text in runs of one size each: all of it, or each word's first letter and the smaller capitals after it.
  function runs(text: string, small?: number): [string, number][] {
    if (!small) return [[text, 1]];
    // (a little word, "of" or "the", is all small)
    return text.split(/(?<=[ \n-])/).flatMap((word): [string, number][] => (/^[a-z]/.test(word) ? [[word.toUpperCase(), small]] : [[word[0].toUpperCase(), 1], [word.slice(1).toUpperCase(), small]]));
  }
  // Lays a text out from x, and says where it ends.
  function lay(pen: CanvasRenderingContext2D, text: string, size: number, look: Look, x: number, each?: (run: string, x: number) => void) {
    for (const [run, tall] of runs(text, look.small)) {
      if (!run) continue;
      dress(pen, size * tall, look.spaced / tall);
      each?.(run, x);
      x += pen.measureText(run).width;
    }
    return x - size * look.spaced;                // (none after the last letter)
  }
  // How wide a text is at a size, measured once: it goes with the size.
  const widths = new Map<string, number>();
  const ruler = document.createElement("canvas").getContext("2d")!;     // (its own: on the map's, the letters' spacing stayed for the marks' numbers)
  function widthOf(text: string, size: number, look: Look) {
    let one = widths.get(text);
    if (one === undefined) widths.set(text, (one = lay(ruler, text, size, look, 0) / size));
    return one * size;
  }
  // Each name is drawn once, on a canvas of its own, and that laid on each frame: letters with an edge are among the
  // dearest things to draw. Sizes go in steps of a twelfth, and the picture is drawn a little larger or smaller between.
  const pictures = new Map<string, { canvas: HTMLCanvasElement; w: number; h: number }>();
  void loadFriz(base).then(() => (pictures.clear(), widths.clear()));
  let dark = 0;
  function letter(ctx: CanvasRenderingContext2D, text: string, x: number, y: number, size: number, look: Look, dpr: number) {
    if (dark < 1) print(ctx, text, x, y, size, look, dpr);
    if (dark === 0) return;
    const by = nights.get(look) ?? { ...look, ...(look.glow ? NIGHT : NIGHT_TOWN) }, was = ctx.globalAlpha;
    nights.set(look, by);
    ctx.globalAlpha = was * dark;         // (over the day's, which it hides as it comes)
    print(ctx, text, x, y, size, by, dpr);
    ctx.globalAlpha = was;
  }
  const nights = new Map<Look, Look>();
  function print(ctx: CanvasRenderingContext2D, text: string, x: number, y: number, size: number, look: Look, dpr: number) {
    const near = 2 ** (Math.ceil(Math.log2(size) * 8) / 8), key = `${text}|${near}|${look.fill}|${dpr}`;
    let one = pictures.get(key);
    if (!one) {
      if (pictures.size > 500) pictures.clear();
      const canvas = document.createElement("canvas"), pen = canvas.getContext("2d")!;
      const wide = lay(pen, text, near, look, 0), w = wide + near * 1.2, h = near * 2, base = h / 2 + near * 0.33;
      canvas.width = Math.ceil(w * dpr);
      canvas.height = Math.ceil(h * dpr);
      pen.scale(dpr, dpr);
      pen.textAlign = "left";
      pen.lineJoin = "round";
      pen.strokeStyle = look.edge;
      pen.lineWidth = near * look.wide;
      if (look.glow) {
        pen.shadowColor = look.glow;
        pen.shadowBlur = near * 0.32 * dpr;
      }
      // (every edge before any letter, or a letter's edge would lie on the one before it)
      lay(pen, text, near, look, near * 0.6, (run, x) => pen.strokeText(run, x, base));
      if (look.glow) lay(pen, text, near, look, near * 0.6, (run, x) => pen.strokeText(run, x, base));
      pen.shadowColor = "transparent";
      pen.fillStyle = look.fill;
      lay(pen, text, near, look, near * 0.6, (run, x) => pen.fillText(run, x, base));
      pictures.set(key, (one = { canvas, w, h }));
    }
    const k = size / near;
    ctx.drawImage(one.canvas, x - (one.w * k) / 2, y - (one.h * k) / 2, one.w * k, one.h * k);
  }
  const begin = (ctx: CanvasRenderingContext2D) => {
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.lineJoin = "round";
  };
  const end = (ctx: CanvasRenderingContext2D) => {
    ctx.globalAlpha = 1;
  };

  return {
    // The lands' and seas', over the roads.
    wide(ctx: CanvasRenderingContext2D, stage: Stage) {
      dark = stage.dark;
      const zoom = stage.zoom, strength = 1 - ramp(zoom, LAND_OUT[0], LAND_OUT[1]);
      taken = [];
      wides = taken;
      if (strength <= 0) return;
      begin(ctx);
      const room = Math.min(1.35, Math.max(0.42, stage.size.width / 1300)) * Math.min(1.4, zoom) ** 0.5;
      // (the lands first: a sea's name on a small screen gives way to them)
      const set = (lines: string[], x: number, y: number, size: number, apart: number, look: Look) => {
        const rows = lines.map((line, i) => ({ line, y: y + (i - (lines.length - 1) / 2) * size * apart, w: widthOf(line, size, look) / 2 + size * 0.35 }));
        if (rows.some((row) => crosses(x, row.y, row.w, size * 0.55))) return;
        for (const row of rows) {
          taken.push([x - row.w, row.y - size * 0.55, x + row.w, row.y + size * 0.55]);
          letter(ctx, row.line, x, row.y, size, look, stage.size.dpr);
        }
      };
      ctx.globalAlpha = strength * 0.95;
      for (const land of lands) set(land.lines, ...stage.toScreen(land.x, land.y), 38 * room, 1.12, looks.land);
      ctx.globalAlpha = strength * 0.8;
      for (const s of SEAS) set(s.text.split("\n"), ...stage.toScreen(s.x, s.y), s.size * room, 1.2, looks.sea);
      end(ctx);
    },
    // The zones' and towns', over those. True while one is still on its way, so there is more to draw.
    near(ctx: CanvasRenderingContext2D, stage: Stage, show: { lands?: boolean; towns?: boolean }, spots: Spot[]): boolean {
      gliding = false;
      turn++;
      taken = show.lands === false ? [] : [...wides];
      dark = stage.dark;
      const { scale } = stage.camera, { width, height } = stage.size, zoom = stage.zoom;
      begin(ctx);
      const seen = (x: number, y: number) => x > -120 && y > -30 && x < width + 120 && y < height + 30;
      // (a zone's name keeps clear of the towns' dots too)
      const dots = show.towns !== false && scale > TOWN_IN[0] ? towns.map((p) => stage.toScreen(p.x, p.y)).filter(([x, y]) => seen(x, y)).map(([x, y]) => ({ x, y, r: 8 })) : [];
      const all = dots.length > 0 ? [...spots, ...dots] : spots;
      if (show.lands !== false && zoom > ZONE_IN[0]) for (const z of zones) {
        const wide = z.wide * scale, strength = ramp(zoom, ZONE_IN[0], ZONE_IN[1]) * ramp(wide, 90, 140) * (1 - ramp(wide, 2200, 3400));
        if (strength <= 0) continue;
        const [x, y] = stage.toScreen(z.x, z.y);
        if (!seen(x, y)) continue;
        const size = Math.min(27, Math.max(13, wide / 15));
        const step = Math.min(size * 1.2, wide * 0.08), at = settle(`${z.text}|zone`, x, y, widthOf(z.text, size, looks.zone) / 2 + 7, size * 0.62, [0, -step, step, -step * 2, step * 2, -step * 3, step * 3], all);
        if (at === null) continue;
        ctx.globalAlpha = strength * at.come;
        letter(ctx, z.text, x, at.at, size, looks.zone, stage.size.dpr);
      }
      if (show.towns !== false) for (const [list, size, from, look] of [[towns, 15.5, TOWN_IN, looks.town], [places, 14, PLACE_IN, looks.place]] as const) {
        const strength = ramp(scale, from[0], from[1]);
        if (strength <= 0) continue;
        for (const p of list) {
          const [x, y] = stage.toScreen(p.x, p.y);
          if (!seen(x, y)) continue;
          // over its spot, or under it
          const at = settle(`${p.text}|${p.x},${p.y}`, x, y - size * 1.05, widthOf(p.text, size, look) / 2 + 4, size * 0.62, [0, size * 2.1, -size * 1.2, size * 3.2], spots);
          if (at === null) continue;
          ctx.globalAlpha = strength * 0.95 * at.come;
          letter(ctx, p.text, x, at.at, size, look, stage.size.dpr);
          ctx.fillStyle = dark > 0.5 && !look.glow ? NIGHT_TOWN.fill : look.fill;
          ctx.strokeStyle = look.edge;
          ctx.beginPath();
          ctx.arc(x, y, size * 0.17, 0, Math.PI * 2);
          ctx.lineWidth = size * 0.16;
          ctx.stroke();
          ctx.fill();
        }
      }
      end(ctx);
      return gliding;
    },
  };
}
