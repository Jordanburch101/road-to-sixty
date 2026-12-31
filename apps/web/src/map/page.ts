// The map page's controls around the canvas: the replay, the timeline, the
// layers and the marks' tooltip.
import { BANDS, bandOf, build, duration, lastAt, type Saved } from "@road-to-sixty/map/journey";
import { wireWorld } from "./controls";
import { ART } from "./files";
import { openWorld } from "@road-to-sixty/map/ground";
import { createView } from "@road-to-sixty/map/view";
import { fog } from "@road-to-sixty/map/fog";

const WHOLE = 600;                  // seconds the whole road takes at 1x
const SPEEDS = new Map([[1, "1×"], [2, "2×"], [4, "4×"], [8, "8×"], [0.25, "¼×"], [0.5, "½×"]]);
const FOLLOW_SCALE = 90;            // how close the replay starts

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const day = new Intl.DateTimeFormat(undefined, { day: "numeric", month: "long", year: "numeric" });

async function journeyOf(): Promise<Saved> {
  const answer = await fetch(`${ART}/journey.json`);
  if (!answer.ok) throw new Error(`journey.json: ${answer.status}`);
  return answer.json();
}

async function start() {
  const [world, saved] = await Promise.all([openWorld(ART), journeyOf()]);
  const journey = build(world, saved);
  const end = journey.clock[journey.clock.length - 1] ?? 0;
  const levelsAt = journey.levels.map((l) => l.at);
  const canvas = $<HTMLCanvasElement>("map"), bar = $<HTMLInputElement>("time"), play = $("play"), tip = $("tip");

  let playing = false, speed = 1, ticked = 0;

  // The fog of war's prototype looks (fog.ts): which, and the moment of the journey whose exploring it shows: the
  // replay's (so the fog lifts as each place is found), or the end of a level picked on the slider.
  let fogFollows = true;
  fog.mode = 12;
  const looks = [...document.querySelectorAll<HTMLButtonElement>(".fog-look")], fogBar = $<HTMLInputElement>("fog-level");
  const levelEnds = (n: number) => journey.levels.find((l) => l.level > n)?.t ?? Infinity;
  function setFogTime(t: number) { if (fog.time !== t) { fog.time = t; fog.changed(); } }
  function setFogLevel(n: number) { fogBar.value = String(n); $("fog-level-n").textContent = String(n); setFogTime(levelEnds(n)); }
  function setLook(n: number) { fog.mode = n; looks.forEach((b, i) => b.setAttribute("aria-pressed", String(i === n))); fog.changed(); }
  looks.forEach((b, i) => b.addEventListener("click", () => setLook(i)));
  fogBar.addEventListener("input", () => { fogFollows = false; $("fog-follow").setAttribute("aria-pressed", "false"); setFogLevel(Number(fogBar.value)); });
  $("fog-follow").addEventListener("click", () => { fogFollows = !fogFollows; $("fog-follow").setAttribute("aria-pressed", String(fogFollows)); show(); });
  addEventListener("keydown", (e: KeyboardEvent) => { if (e.target instanceof HTMLInputElement || e.ctrlKey || e.metaKey || e.altKey) return; if (e.key >= "0" && e.key <= "9") setLook(Number(e.key)); else if (e.key === "p") setLook(10); else if (e.key === "i") setLook(11); else if (e.key === "s") setLook(12); });
  const view = createView(canvas, world, journey, ART, () => {
    $("follow").setAttribute("aria-pressed", String(view.follow));
    hideTip();
  });
  if (import.meta.env.DEV) { window.mapStage = view; (window as unknown as { levelsAt: unknown }).levelsAt = journey.levels; }

  // The timeline, coloured as the road is.
  const stops = journey.levels.map((l, i) => `${BANDS[bandOf(l.level)]} ${(l.at / end) * 100}% ${((levelsAt[i + 1] ?? end) / end) * 100}%`);
  bar.style.setProperty("--bands", `linear-gradient(to right, ${stops.join(",")})`);
  bar.max = String(end);

  function show() {
    const at = view.at ?? end;
    const level = journey.levels[Math.max(0, lastAt(levelsAt, at))].level;
    const when = day.format(journey.t[Math.max(0, lastAt(journey.clock, at))] * 1000);
    $("level").textContent = `Level ${level}`;
    if (fogFollows) {
      setFogTime(view.at === null ? Infinity : journey.t[Math.max(0, lastAt(journey.clock, at))]);
      fogBar.value = String(level); $("fog-level-n").textContent = String(level);
    }
    $("date").textContent = when;
    bar.value = String(at);
    bar.style.setProperty("--part", `${(at / end) * 100}%`);
    bar.setAttribute("aria-valuetext", `Level ${level}, ${when}`);
    play.setAttribute("aria-label", playing ? "Pause" : "Play the journey");
    play.classList.toggle("on", playing);
  }
  function tick(now: number) {
    if (!playing) return;
    const since = Math.min(100, Math.max(0, now - ticked)) / 1000;
    ticked = now;
    view.at = (view.at ?? 0) + (since * speed * end) / WHOLE;
    if (view.at >= end) {
      playing = false;
      view.at = null;
    }
    show();
    view.redraw();
    if (playing) requestAnimationFrame(tick);
  }
  function setPlaying(on: boolean) {
    if (on === playing) return;
    playing = on;
    if (on) {
      if (view.at === null) {       // from the start, closing in on it
        view.at = 0;
        view.follow = true;
        view.moveTo(journey.x[0], journey.y[0], FOLLOW_SCALE);
      }
      ticked = performance.now();
      requestAnimationFrame(tick);
    }
    show();
  }
  play.addEventListener("click", () => setPlaying(!playing));
  document.addEventListener("keydown", (e: KeyboardEvent) => {
    if (e.key !== " " || (e.target as HTMLElement).closest("button, input, a")) return;
    e.preventDefault();
    setPlaying(!playing);
  });
  bar.addEventListener("input", () => {
    const at = Number(bar.value);
    view.at = at >= end ? null : at;
    show();
    view.redraw();
  });
  $("speed").addEventListener("click", () => {
    const all = [...SPEEDS.keys()];
    speed = all[(all.indexOf(speed) + 1) % all.length];
    $("speed").textContent = SPEEDS.get(speed)!;
  });

  wireWorld(view);
  $("follow").addEventListener("click", () => {
    view.follow = !view.follow;
    view.redraw();
  });
  for (const button of document.querySelectorAll<HTMLButtonElement>("[data-layer]")) {
    button.addEventListener("click", () => {
      const layer = button.dataset.layer as keyof typeof view.show;
      view.show[layer] = !view.show[layer];
      button.setAttribute("aria-pressed", String(view.show[layer]));
      view.redraw();
    });
  }

  function hideTip() {
    tip.hidden = true;
    canvas.classList.remove("pointing");
  }
  function point(e: PointerEvent) {
    const found = view.markAt(e.offsetX, e.offsetY, e.pointerType === "mouse" ? undefined : 14);
    const port = found || !view.switches.fleet ? null : view.fleet.at(e.offsetX, e.offsetY);
    if (!found && !port) return hideTip();
    const { x, y, r } = (found ?? port)!;
    $("tip-title").textContent = found ? found.mark.title : port!.title;
    $("tip-detail").textContent = found ? `${found.mark.kind === "lvl" ? "" : `Level ${found.mark.level}, `}${day.format(found.mark.t * 1000)}` : port!.lines.join("\n");
    tip.hidden = false;
    const left = Math.max(8, Math.min(canvas.clientWidth - tip.offsetWidth - 8, x - tip.offsetWidth / 2));
    const above = y - r - tip.offsetHeight - 8;
    tip.style.translate = `${left}px ${above > 8 ? above : y + r + 8}px`;
    canvas.classList.add("pointing");
  }
  canvas.addEventListener("pointermove", (e) => {
    if (e.buttons === 0) point(e);
  });
  let down = { x: 0, y: 0 };
  canvas.addEventListener("pointerdown", (e) => (down = { x: e.offsetX, y: e.offsetY }));
  canvas.addEventListener("pointerup", (e) => {     // a tap
    if (Math.hypot(e.offsetX - down.x, e.offsetY - down.y) > (e.pointerType === "mouse" ? 4 : 10)) point(e);
    else hideTip();
  });
  // (a finger leaves the map as it is lifted: what it tapped stays, until the next tap or a move)
  canvas.addEventListener("pointerleave", (e) => e.pointerType === "mouse" && hideTip());

  const count = (kind: string) => String(saved.events.filter((e) => e.k === kind).length);
  $("name").textContent = saved.name;
  $("about").textContent = `Level ${saved.level} ${saved.class.charAt(0)}${saved.class.slice(1).toLowerCase()}`;
  $<HTMLImageElement>("class").src = $("class").dataset[saved.class.toLowerCase()] ?? "";
  $("played").textContent = duration(saved.played);
  $("deaths").textContent = count("die");
  $("dungeons").textContent = count("in");
  show();
  $("loading").hidden = true;
  $("panels").hidden = false;
}

start().catch((error) => {
  console.error(error);
  $("loading").textContent = "The map's files aren't here. Make them with scripts/map-tiles.py and scripts/map-journey.lua, then reload.";
});
