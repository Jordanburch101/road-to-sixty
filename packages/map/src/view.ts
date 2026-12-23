// One character's journey on the map (src/views/map.astro): the road in its
// level colours, its marks, and the replay's arrow, as a layer of stage.ts.
import { createDings } from "./ding";
import { BANDS, lastAt, landAround, thin, type Journey, type Mark, type World } from "./journey";
import { createStage, inOpened, type Layer, type Stage } from "./stage";

const FLIGHT = "#59bfff";
const GHOST = "#d9d9f2";
const THROUGH = 0.35;           // how much of a road under the land shows through it
const POP = 380;                // milliseconds a mark the replay has just reached takes to come up
const CHUNK = 400;              // points in a stretch drawn, and left out, as one

// The road thinned for a zoom: each stretch a line to stroke, with the box it is in.
type Stretch = { inside: boolean; path: Path2D; from: number; to: number; look: string; box: [number, number, number, number] };
type Shown = { mark: Mark; x: number; y: number; r: number };
type Reached = { i: number; part: number };     // the path's point the replay is at, and how far on to the next

export type View = Stage & {
  at: number | null;            // the replay's clock, or null for the whole road
  show: { lvl: boolean; die: boolean; in: boolean };
  markAt(px: number, py: number, reach?: number): Shown | null;       // the nearest within reach of its edge
};

export function createView(canvas: HTMLCanvasElement, world: World, journey: Journey, base: string, onMove: () => void): View {
  const walked = journey.x.length > 0;
  let shown: Shown[] = [];

  // The road ------------------------------------------------------------------

  // One thinned copy a power of two of scale, made when first needed: no
  // line is further than about half a pixel from the road as walked.
  const roads = new Map<number, Stretch[]>();
  function road(): Stretch[] {
    const power = Math.min(10, Math.max(3, Math.ceil(Math.log2(camera.scale))));
    const made = roads.get(power);
    if (made) return made;
    const list: Stretch[] = [];
    const { x, y, runs } = journey;
    for (const run of runs) {
      if (run.ride) continue;
      const look = run.flight ? "flight" : run.ghost ? "ghost" : String(run.band);
      for (let from = run.from; from < run.to; from += CHUNK) {
        const to = Math.min(run.to, from + CHUNK);
        const box: Stretch["box"] = [Infinity, Infinity, -Infinity, -Infinity], path = new Path2D();
        thin(x, y, from, to, 0.5 / 2 ** power).forEach((i, n) => {
          if (n === 0) path.moveTo(x[i], y[i]);
          else path.lineTo(x[i], y[i]);
          box[0] = Math.min(box[0], x[i]);
          box[1] = Math.min(box[1], y[i]);
          box[2] = Math.max(box[2], x[i]);
          box[3] = Math.max(box[3], y[i]);
        });
        list.push({ path, from, to, look, box, inside: run.inside === true });
      }
    }
    roads.set(power, list);
    return list;
  }

  function reached(): Reached {
    const end = journey.x.length - 1;
    if (view.at === null) return { i: end, part: 0 };
    const i = Math.max(0, lastAt(journey.clock, view.at));
    if (i >= end) return { i: end, part: 0 };
    const step = journey.clock[i + 1] - journey.clock[i];
    return { i, part: step > 0 ? (view.at - journey.clock[i]) / step : 0 };
  }
  // A crossing by boat or zeppelin has no line (Jordan's choice), but the arrow sails it in the replay, on a curve
  // out to sea as the addon's do: its middle point.
  const bend = (a: number, b: number) => {
    const { x, y } = journey, dx = x[b] - x[a], dy = y[b] - y[a];
    return [(x[a] + x[b]) / 2 + dy * 0.14, (y[a] + y[b]) / 2 - dx * 0.14];
  };
  const crossings = new Set(journey.crossings.map((c) => c.from));
  // The points that start a line of their own: the road jumped to them.
  const starts = new Set(journey.runs.filter((r, i) => i === 0 || r.from !== journey.runs[i - 1].to).map((r) => r.from));
  function arrowAt({ i, part }: Reached) {
    const { x, y } = journey;
    if (part === 0 || i + 1 >= x.length) return { x: x[i], y: y[i] };
    if (crossings.has(i)) {
      const [bx, by] = bend(i, i + 1), u = 1 - part;
      return { x: u * u * x[i] + 2 * u * part * bx + part * part * x[i + 1], y: u * u * y[i] + 2 * u * part * by + part * part * y[i + 1] };
    }
    // A hearthstone or a death: there at once, not across the land between.
    if (starts.has(i + 1)) return part < 0.5 ? { x: x[i], y: y[i] } : { x: x[i + 1], y: y[i + 1] };
    return { x: x[i] + (x[i + 1] - x[i]) * part, y: y[i] + (y[i + 1] - y[i]) * part };
  }

  const colour = (look: string) => (look === "flight" ? FLIGHT : look === "ghost" ? GHOST : BANDS[Number(look)]);
  function drawRoad(ctx: CanvasRenderingContext2D, now: Reached, arrow: { x: number; y: number }) {
    const { width, height, dpr } = stage.size;
    const [gx0, gy0] = toGrid(-20, -20), [gx1, gy1] = toGrid(width + 20, height + 20);
    const s = camera.scale * dpr, { x, y } = journey;
    const line = Math.min(3, 1.3 + Math.max(0, Math.log2(camera.scale / 16)) * 0.3) / camera.scale;
    ctx.save();
    ctx.setTransform(s, 0, 0, s, (width / 2) * dpr - camera.x * s, (height / 2) * dpr - camera.y * s);
    ctx.lineJoin = ctx.lineCap = "round";
    const seen: { path: Path2D; look: string; inside: boolean }[] = [];
    for (const part of road()) {
      if (part.from > now.i) break;
      if (part.box[0] > gx1 || part.box[2] < gx0 || part.box[1] > gy1 || part.box[3] < gy0) continue;
      if (part.to <= now.i) {
        seen.push(part);
        continue;
      }
      const path = new Path2D();      // the stretch being walked
      path.moveTo(x[part.from], y[part.from]);
      for (let i = part.from + 1; i <= now.i; i++) path.lineTo(x[i], y[i]);
      path.lineTo(arrow.x, arrow.y);
      seen.push({ path, look: part.look, inside: part.inside });
    }
    // Dark under the line, so a pale road reads on snow and sand; not zoomed far out, where it would be all edge.
    if (camera.scale > 40) {
      ctx.strokeStyle = "rgba(0,0,0,0.45)";
      ctx.lineWidth = line + 2 / camera.scale;
      for (const part of seen) if (part.look !== "flight" && !part.inside) ctx.stroke(part.path);
    }
    for (const part of seen) {
      ctx.strokeStyle = colour(part.look);
      ctx.globalAlpha = part.look === "flight" ? 0.45 : part.look === "ghost" ? 0.5 : 0.92;
      if (part.inside) ctx.globalAlpha *= THROUGH;
      ctx.lineWidth = part.look === "flight" ? line * 0.75 : line;
      ctx.stroke(part.path);
    }
    ctx.restore();
    // and in full where the mountain over it is open
    const inside = seen.filter((p) => p.inside);
    if (inside.length > 0) inOpened(ctx, stage, (share) => {
      ctx.setTransform(s, 0, 0, s, (width / 2) * dpr - camera.x * s, (height / 2) * dpr - camera.y * s);
      ctx.lineJoin = ctx.lineCap = "round";
      for (const [wide, dark] of [[line + 2 / camera.scale, true], [line, false]] as const) for (const part of inside) {
        ctx.globalAlpha = share * (dark ? 0.45 : 0.92);
        ctx.strokeStyle = dark ? "#000" : colour(part.look);
        ctx.lineWidth = wide;
        ctx.stroke(part.path);
      }
    });
  }

  // What the replay has reached since it was last drawn: a level has the game's own light and its number, and any mark
  // comes up with a spring. Moved by hand it only shows how things were then.
  const dings = createDings(base), reachedAt = new Map<Mark, number>(), end = journey.clock[journey.clock.length - 1] ?? 0, who = {};
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  let seen: number | null = null;
  function follow() {
    const { at } = view, since = at === null || seen === null ? -1 : at - seen;
    if (at !== null && since > 0 && since < end / 60) {
      for (const l of journey.levels) if (l.at > seen! && l.at <= at && l.at > 0) dings.reached(who, l.level);
      for (const m of journey.marks) if (m.at > seen! && m.at <= at) reachedAt.set(m, performance.now());
    } else if (since !== 0) {
      dings.clear();
      reachedAt.clear();
    }
    seen = at;
  }
  const grown = (m: Mark) => {
    const from = reachedAt.get(m), p = from === undefined || still.matches ? 1 : (performance.now() - from) / POP;
    if (p >= 1) return 1;
    return 1 + 2.7 * (p - 1) ** 3 + 1.7 * (p - 1) ** 2;
  };

  // Marks ---------------------------------------------------------------------

  const weight = (m: Mark) => (m.kind === "lvl" ? (m.level % 10 === 0 ? 6 : m.level % 5 === 0 ? 4 : 1) : m.kind === "in" ? 3 : 2);
  const FROM: Record<number, number> = { 6: 0, 4: 22, 3: 26, 2: 55, 1: 70 };    // the scale each weight shows from
  // The ones that matter most first: a later one that would cover one drawn is left out.
  const order = [...journey.marks].sort((a, b) => weight(b) - weight(a) || a.t - b.t);
  function settle() {
    const { width, height } = stage.size;
    shown = [];
    for (const mark of order) {
      const w = weight(mark);
      if (!view.show[mark.kind] || camera.scale < FROM[w] || (view.at !== null && mark.at > view.at)) continue;
      const [x, y] = toScreen(mark.x, mark.y);
      if (x < -20 || y < -20 || x > width + 20 || y > height + 20) continue;
      const r = w === 6 ? 12 : mark.kind === "lvl" ? 10 : 8.5;
      if (shown.some((s) => (s.x - x) ** 2 + (s.y - y) ** 2 < (s.r + r - 3) ** 2)) continue;
      shown.push({ mark, x, y, r });
    }
  }
  function drawMarks(ctx: CanvasRenderingContext2D) {
    for (const { mark, x, y, r: full } of [...shown].reverse()) {
      const r = full * grown(mark);
      if (r < 0.5) continue;
      const tint = mark.kind === "die" ? "#ff6a5e" : mark.kind === "in" ? "#b08cff" : BANDS[Math.min(BANDS.length - 1, Math.floor(mark.level / 10))];
      ctx.beginPath();
      ctx.arc(x, y, r, 0, Math.PI * 2);
      ctx.fillStyle = mark.kind === "die" ? "#2a0d0f" : mark.kind === "in" ? "#1d1430" : "#0c0b10";
      ctx.fill();
      ctx.lineWidth = 1.75;
      ctx.strokeStyle = tint;
      ctx.stroke();
      if (mark.kind === "lvl") {
        ctx.font = `600 ${r + 1}px "Geist Variable", system-ui, sans-serif`;
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.fillStyle = "#f7f4ee";
        ctx.fillText(String(mark.level), x, y + 0.5);
      } else if (mark.kind === "die") {
        skull(ctx, x, y, r * 0.58);
      } else {
        door(ctx, x, y, r * 0.45, tint);
      }
    }
  }
  function door(ctx: CanvasRenderingContext2D, x: number, y: number, a: number, tint: string) {
    ctx.beginPath();
    ctx.moveTo(x - a, y + a * 1.1);
    ctx.lineTo(x - a, y - a * 0.2);
    ctx.arc(x, y - a * 0.2, a, Math.PI, 0);
    ctx.lineTo(x + a, y + a * 1.1);
    ctx.closePath();
    ctx.fillStyle = tint;
    ctx.fill();
  }
  function skull(ctx: CanvasRenderingContext2D, x: number, y: number, r: number) {
    ctx.fillStyle = "#f7e3e0";
    ctx.beginPath();
    ctx.arc(x, y - r * 0.2, r, 0, Math.PI * 2);
    ctx.rect(x - r * 0.55, y + r * 0.4, r * 1.1, r * 0.75);
    ctx.fill();
    ctx.fillStyle = "#2a0d0f";
    ctx.beginPath();
    ctx.arc(x - r * 0.4, y - r * 0.1, r * 0.27, 0, Math.PI * 2);
    ctx.arc(x + r * 0.4, y - r * 0.1, r * 0.27, 0, Math.PI * 2);
    ctx.fill();
  }

  function drawArrow(ctx: CanvasRenderingContext2D, now: Reached, arrow: { x: number; y: number }) {
    const [px, py] = toScreen(arrow.x, arrow.y), { x, y } = journey;
    // Facing the way it last went, over a few points so it doesn't twitch.
    let back = now.i;
    while (back > 0 && now.i - back < 40 && !starts.has(back) && Math.hypot(arrow.x - x[back], arrow.y - y[back]) * camera.scale < 8) back--;
    ctx.save();
    ctx.translate(px, py);
    ctx.rotate(Math.atan2(arrow.y - y[back], arrow.x - x[back]) + Math.PI / 2);
    ctx.beginPath();
    ctx.moveTo(0, -11);
    ctx.lineTo(8, 9);
    ctx.lineTo(0, 4.5);
    ctx.lineTo(-8, 9);
    ctx.closePath();
    ctx.lineJoin = "round";
    ctx.lineWidth = 4;
    ctx.strokeStyle = "#17141d";
    ctx.stroke();
    ctx.fillStyle = "#ffd100";
    ctx.fill();
    ctx.restore();
  }

  const layer: Layer = {
    place: () => (walked ? arrowAt(reached()) : null),
    spots() {
      settle();
      if (!walked) return shown;
      const at = arrowAt(reached()), [x, y] = toScreen(at.x, at.y);
      return [...shown, { x, y, r: 11 }];
    },
    within() {
      if (!walked || view.at === null) return null;
      const now = reached(), on = journey.runs.findLast((r) => r.from <= now.i);
      return on?.inside ? arrowAt(now) : null;
    },
    home: (size) => (walked ? landAround(world, arrowAt(reached()), size) : null),
    lines(ctx) {
      const now = reached();
      if (walked) drawRoad(ctx, now, arrowAt(now));
    },
    marks(ctx) {
      const now = reached(), arrow = walked ? arrowAt(now) : null;
      follow();
      drawMarks(ctx);
      if (!arrow) return;
      drawArrow(ctx, now, arrow);
      const busy = dings.draw(ctx, () => toScreen(arrow.x, arrow.y), 17, stage.size.width);
      if (busy || [...reachedAt.values()].some((t) => performance.now() - t < POP)) stage.redraw();
    },
    stamp: () => String(view.at),
  };
  const stage = createStage(canvas, world, base, layer, onMove);
  const { camera, toScreen, toGrid } = stage;
  // (onto the stage itself, whose own code reads follow and style from it)
  const view: View = Object.defineProperties(stage, Object.getOwnPropertyDescriptors({
    at: null as number | null,
    show: { lvl: true, die: true, in: true },
    markAt(px: number, py: number, reach = 3) {
      const off = (s: Shown) => Math.hypot(s.x - px, s.y - py);
      return shown.reduce<Shown | null>((best, s) => (off(s) < s.r + reach && (!best || off(s) < off(best)) ? s : best), null);
    },
  })) as View;
  return view;
}
