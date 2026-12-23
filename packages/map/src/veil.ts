// A layer that isn't there yet: the map draws on without it, and it fades in
// over the land when it is.
import type { Layer, Stage } from "./stage";

const FADE = 1200;                      // milliseconds

export function createVeil() {
  let inner: Layer | null = null, from = 0;
  const sheet = document.createElement("canvas"), pen = sheet.getContext("2d")!;
  function part(what: "lines" | "marks", ctx: CanvasRenderingContext2D, stage: Stage) {
    if (!inner) return;
    const share = Math.min(1, (performance.now() - from) / FADE);
    if (share === 1) return inner[what](ctx, stage);
    // Put together apart, then laid on as one, as each of its lines has a strength of its own.
    const { width, height } = ctx.canvas;
    if (sheet.width !== width || sheet.height !== height) Object.assign(sheet, { width, height });
    pen.setTransform(1, 0, 0, 1, 0, 0);
    pen.clearRect(0, 0, width, height);
    pen.setTransform(ctx.getTransform());
    inner[what](pen, stage);
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalAlpha = share;
    ctx.drawImage(sheet, 0, 0);
    ctx.restore();
    stage.redraw();
  }
  const layer: Layer = {
    place: () => inner?.place() ?? null,
    within: () => inner?.within?.() ?? null,
    stamp: () => inner?.stamp() ?? "",
    lines: (ctx, stage) => part("lines", ctx, stage),
    marks: (ctx, stage) => part("marks", ctx, stage),
  };
  return {
    layer,
    lift(to: Layer, stage: Stage) {
      inner = to;
      from = performance.now();
      stage.redraw();
    },
  };
}
