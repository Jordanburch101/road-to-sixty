// The home page's map (src/components/World.astro): everyone's roads from
// launch day to now, over and over, the whole world in view. It loads once
// the section is near the screen, and stands still while it isn't on it.
import { CLASSES } from "@road-to-sixty/ui/classColours";
import { createCrowd, decode, type Saved } from "@road-to-sixty/map/crowd";
import { tonight } from "@road-to-sixty/map/files";
import { openWorld } from "@road-to-sixty/map/ground";
import { createStage } from "@road-to-sixty/map/stage";
import { ART, NIGHTS } from "./files";

const DAY = 86400;
const LASTS = 45, HOLDS = 5;            // seconds the whole of it takes, and how long it stays at today
// Beside the day's numbers, for the home page: by the end of each day since launch, how many there were and how many at 60.
type Home = Saved & { days: [number, number][] };

export async function playWorld(root: HTMLElement) {
  const [world, saved] = await Promise.all([openWorld(ART), tonight(NIGHTS).then((t) => t.file<Home>("home"))]);
  const all = decode(world, saved), end = saved.until * saved.tick, canvas = root.querySelector("canvas")!;
  const icons = Object.fromEntries(Object.keys(CLASSES).map((key) => {
    const icon = new Image();
    icon.src = document.getElementById("icons")?.dataset[key.toLowerCase()] ?? "";
    return [key, icon];
  }));
  const { layer, crowd } = createCrowd(all, world, ART, icons, Object.fromEntries(Object.entries(CLASSES).map(([key, c]) => [key, c.colour])));
  const stage = createStage(canvas, world, ART, layer, () => {}, { room: { above: 24, below: 24 }, still: true });
  if (import.meta.env.DEV) window.mapStage = stage;
  // The roads are the show here, so no levels are announced over them; and clouds would hide what there is to see.
  crowd.levels = false;
  Object.assign(stage.switches, { towns: false, clouds: false, fleet: false });
  stage.sheet.style.transition = "opacity 0.6s";

  const part = (name: string) => root.querySelector<HTMLElement>(`[data-${name}]`)!;
  const date = new Intl.DateTimeFormat(undefined, { day: "numeric", month: "long" });
  function show() {
    const day = Math.min(saved.days.length - 1, Math.floor(crowd.at / DAY)), [begun, sixty] = saved.days[day] ?? [0, 0];
    part("day").textContent = `Day ${day + 1}`;
    part("date").textContent = date.format(new Date((saved.launch + crowd.at) * 1000));
    part("begun").textContent = begun.toLocaleString();
    part("sixty").textContent = sixty.toLocaleString();
    part("bar").style.scale = `${crowd.at / end} 1`;
    stage.redraw();
  }

  const still = matchMedia("(prefers-reduced-motion: reduce)");
  let seen = false, frame = 0, last = 0, held = 0;
  crowd.at = still.matches ? end : 0;
  function tick(now: number) {
    const since = Math.min(100, Math.max(0, now - last)) / 1000;
    last = now;
    if (crowd.at < end) crowd.at = Math.min(end, crowd.at + (since * end) / LASTS);
    else if ((held += since) > HOLDS) crowd.at = held = 0;
    // Faded while it goes back to launch day.
    stage.sheet.style.opacity = held > HOLDS - 0.6 ? "0" : "1";
    show();
    frame = requestAnimationFrame(tick);
  }
  // Always the whole world, whatever size the window or the phone is turned to.
  let wide = canvas.clientWidth;
  new ResizeObserver(() => {
    if (canvas.clientWidth !== wide) stage.fit();
    wide = canvas.clientWidth;
  }).observe(canvas);
  new IntersectionObserver(([entry]) => {
    if (entry.isIntersecting === seen) return;
    seen = entry.isIntersecting;
    stage.resting = !seen;
    cancelAnimationFrame(frame);
    if (!seen) return;
    last = performance.now();
    if (still.matches) show();
    else frame = requestAnimationFrame(tick);
  }).observe(root);
  show();
  root.dataset.ready = "";
}
