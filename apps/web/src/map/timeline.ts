// The world timeline's page: every character from the day the game launched,
// the clock that plays them, and what the panels say of the moment.
import { CLASSES } from "@road-to-sixty/ui/classColours";
import { wireMenu, wirePick, wireWorld } from "./controls";
import { census, createCrowd, idleAt, levelAt, placeAt } from "@road-to-sixty/map/crowd";
import { tonight } from "@road-to-sixty/map/files";
import { ART, NIGHTS } from "./files";
import { loadFriz } from "@road-to-sixty/map/font";
import { openLand } from "@road-to-sixty/map/ground";
import { bandOf, BANDS, landAround } from "@road-to-sixty/map/journey";
import { skyOver } from "@road-to-sixty/map/night";
import { hourIn, SERVER_ZONE } from "@road-to-sixty/map/sky";
import { createLoader, drawn, each } from "./loader";
import { createPatches, type Line } from "@road-to-sixty/map/patches";
import { createReader } from "@road-to-sixty/map/reader";
import { createStage } from "@road-to-sixty/map/stage";
import { createVeil } from "@road-to-sixty/map/veil";

const DAY = 86400;
const MINUTE = 60, HOUR = 3600;
// How much of the timeline a second plays: in seconds, as the menu says it, and as its button does.
const REAL = 1, SPEEDS: [number, string, string][] = [
  [REAL, "Real time", "Real time"],
  [MINUTE, "1 minute", "1 min/s"],
  [10 * MINUTE, "10 minutes", "10 min/s"],
  [HOUR, "1 hour", "1 hour/s"],
  [4 * HOUR, "4 hours", "4 hours/s"],
  [8 * HOUR, "8 hours", "8 hours/s"],
  [16 * HOUR, "16 hours", "16 hours/s"],
];

const $ = <T extends Element = HTMLElement>(id: string) => document.getElementById(id) as unknown as T;
const date = new Intl.DateTimeFormat(undefined, { weekday: "short", day: "numeric", month: "long" });
const clock = new Intl.DateTimeFormat(undefined, { hour: "2-digit", minute: "2-digit" });
const dayClock = new Intl.DateTimeFormat(undefined, { hour: "2-digit", minute: "2-digit", timeZone: "UTC" });      // of an hour alone
const ticking = new Intl.DateTimeFormat(undefined, { hour: "2-digit", minute: "2-digit", second: "2-digit" });
// "4 min", "16 hours", "40 days": about how long something takes.
function lasting(seconds: number): string {
  const [size, name] = seconds >= 2 * DAY ? [DAY, "days"] : seconds >= 1.5 * HOUR ? [HOUR, "hours"] : [MINUTE, "min"];
  return `${Math.max(1, Math.round(seconds / size))} ${name}`;
}

const loader = createLoader($("loading"));
// The bar's shares: the journeys' file, reading them, the pictures, and the roads worn so far.
const SHARE = { file: 0.5, read: 0.12, pictures: 0.26, roads: 0.12 };

async function start() {
  const come = { file: 0, read: 0, pictures: 0, roads: 0 };
  const tell = (part: keyof typeof SHARE) => (share: number) => {
    come[part] = share;
    loader.to(Object.entries(SHARE).reduce((sum, [name, all]) => sum + all * come[name as keyof typeof SHARE], 0));
  };
  const finding = tonight(NIGHTS), reader = createReader(NIGHTS, (part, share) => tell(part)(share));
  finding.catch(() => {});      // (met below, with the art on its way until then)

  // The land first, live behind the bar; the characters join it once they are all there.
  const { world, lifted } = await openLand(ART);
  const canvas = $<HTMLCanvasElement>("map"), shown = createVeil();
  let moved = () => {};
  const stage = createStage(canvas, world, ART, shown.layer, () => moved());
  if (import.meta.env.DEV) window.mapStage = stage;
  wireWorld(stage);
  // ONLY FOR TRYING THEM: which way a cave opens (stage.ts listens for the keys). Goes, with those, once one is chosen.
  const ways = document.createElement("div");
  ways.style.cssText = "opacity:1!important;position:fixed;left:12px;top:50%;transform:translateY(-50%);z-index:50;display:flex;flex-direction:column;gap:6px";
  for (const [key, name] of [["3", "Torchlight"], ["1", "Crumble"], ["2", "Lift"], ["4", "Fade"]] as const) {
    const button = document.createElement("button");
    button.textContent = name;
    button.style.cssText = `padding:10px 14px;border-radius:8px;border:1px solid #ffffff33;background:${key === "3" ? "#b45309" : "#0b0b10dd"};color:#fff;font:600 14px system-ui;cursor:pointer`;
    button.onclick = () => {
      window.dispatchEvent(new KeyboardEvent("keydown", { key }));
      for (const other of ways.children) (other as HTMLElement).style.background = other === button ? "#b45309" : "#0b0b10dd";
    };
    ways.append(button);
  }
  document.body.append(ways);
  stage.named = false;          // (out of focus behind the bar they are only smears)
  await drawn();
  await drawn();        // (it has its size, and has asked for what it draws)
  const fonts = [loadFriz(ART), ...['16px "Marcellus"', '700 16px "Cinzel"'].map((font) => document.fonts.load(font))];
  const painted = each([...stage.prepare(), ...fonts], tell("pictures")).then(() => {
    stage.redraw();
    loader.land();
  });

  await lifted;
  const night = await finding, { saved, all } = await reader.read(world, night, drawn), end = saved.until * saved.tick;
  const icons = Object.fromEntries(Object.keys(CLASSES).map((key) => {
    const icon = new Image();
    icon.src = $("icons").dataset[key.toLowerCase()] ?? "";
    return [key, icon];
  }));
  const colours = Object.fromEntries(Object.entries(CLASSES).map(([key, c]) => [key, c.colour]));
  const { layer, crowd } = createCrowd(all, world, ART, icons, colours);
  const bar = $<HTMLInputElement>("time"), play = $("play"), tip = $("tip");
  moved = () => {
    if (!stage.follow && crowd.followed) unfollow();
    point();      // whoever is under the pointer now
  };
  crowd.look = createPatches(all, world, saved, night.patches, (name) => night.file<Line[]>(name), () => {
    crowd.refined();
    stage.redraw();
  }).look;

  // How busy the world was, along the timeline: by its root, as launch night towers over the rest.
  const STEPS = 240, busy = Array.from({ length: STEPS }, (_, i) => {
    // (over the step, not at one moment of it, or the nights make a comb of it)
    let n = 0;
    for (let k = 0; k < 4; k++) n += all.filter((c) => idleAt(c, ((i + k / 4) / STEPS) * end) === 0).length;
    return n / 4;
  });
  const most = Math.max(1, ...busy);
  $("busy").setAttribute("d", `M0 24${busy.map((n, i) => `L${(i / (STEPS - 1)) * 1000} ${24 - Math.sqrt(n / most) * 22}`).join("")}L1000 24Z`);

  const ladder = $("ladder");
  const steps = Array.from({ length: 60 }, (_, i) => {
    const step = document.createElement("i");
    step.style.background = BANDS[bandOf(i + 1)]!;
    ladder.append(step);
    return step;
  });
  // The levels of one colour, 60 apart from the fifties: what the pointer over the chart counts.
  const GROUPS = [[1, 9], [10, 19], [20, 29], [30, 39], [40, 49], [50, 59], [60, 60]];
  const groupText = ([from, to]: number[], levels: number[]) => {
    const n = levels.slice(from, to + 1).reduce((a, b) => a + b, 0);
    return `${from === to ? `Level ${from}` : `Levels ${from} to ${to}`}: ${n.toLocaleString()} ${n === 1 ? "character" : "characters"}`;
  };
  let levels: number[] = new Array(61).fill(0), over = 0;      // the latest counts, and the level under the pointer or 0
  function showGroup() {
    const group = GROUPS.find(([from, to]) => over >= from && over <= to), note = $("ladder-tip");
    note.hidden = !group;
    ladder.classList.toggle("over", Boolean(group));
    if (!group) return;
    const [from, to] = group;
    steps.forEach((step, i) => step.classList.toggle("on", i + 1 >= from && i + 1 <= to));
    $("ladder-colour").style.background = BANDS[bandOf(from)];
    $("ladder-band").textContent = groupText(group, levels);
    $("ladder-level").textContent = `Level ${over}: ${levels[over].toLocaleString()}`;
    $("ladder-level").hidden = from === to;
    const middle = ((from + to - 1) / 2 / 60) * ladder.clientWidth;
    note.style.left = `${Math.max(0, Math.min(ladder.clientWidth - note.offsetWidth, middle - note.offsetWidth / 2))}px`;
  }
  const overLevel = (e: PointerEvent) => {
    const box = ladder.getBoundingClientRect();
    over = Math.min(60, Math.max(1, Math.ceil(((e.clientX - box.left) / box.width) * 60)));
    showGroup();
  };
  ladder.addEventListener("pointermove", overLevel);
  ladder.addEventListener("pointerdown", overLevel);
  ladder.addEventListener("pointerleave", () => {
    over = 0;
    showGroup();
  });

  let playing = false, speed = 4 * HOUR, ticked = 0, told = 0;
  bar.max = String(end);
  function show(now = performance.now()) {
    const t = crowd.at, when = new Date((saved.launch + t) * 1000);
    showSky(saved.launch + t);
    bar.value = String(t);
    bar.style.setProperty("--part", `${(t / end) * 100}%`);
    $("busy-until").setAttribute("width", String((t / end) * 1000));
    $("day").textContent = `Day ${Math.min(Math.ceil(end / DAY), Math.floor(t / DAY) + 1)}`;
    $("date").textContent = `${date.format(when)}, ${(speed === REAL ? ticking : clock).format(when)}`;
    bar.setAttribute("aria-valuetext", `Day ${Math.floor(t / DAY) + 1}, ${date.format(when)}`);
    play.setAttribute("aria-label", playing ? "Pause" : "Play from launch");
    play.classList.toggle("on", playing);
    // The counts ask every character: ten times a second is plenty to read.
    if (playing && now - told < 100) return;
    told = now;
    const c = census(all, t), tall = Math.max(8, ...c.levels);
    $("begun").textContent = c.begun.toLocaleString();
    $("playing").textContent = c.playing.toLocaleString();
    // Once someone is 60 the highest never changes again, so from then on it counts them.
    $("top-name").textContent = c.top >= 60 ? "Level 60s" : "Highest";
    $("top").textContent = c.top >= 60 ? c.levels[60].toLocaleString() : String(c.top || 1);
    steps.forEach((step, i) => {
      step.style.height = c.levels[i + 1] > 0 ? `${Math.max(4, Math.sqrt(c.levels[i + 1] / tall) * 100)}%` : "0";
    });
    levels = c.levels;
    ladder.setAttribute("aria-label", `Characters by level. ${GROUPS.map((g) => groupText(g, levels)).join(". ")}`);
    if (over > 0) showGroup();
  }
  function tick(now: number) {
    if (!playing) return;
    const since = Math.min(100, Math.max(0, now - ticked)) / 1000;
    ticked = now;
    crowd.at = Math.min(end, crowd.at + since * speed);
    if (crowd.at >= end) playing = false;
    show(now);
    stage.redraw();
    if (playing) requestAnimationFrame(tick);
  }
  function setPlaying(on: boolean) {
    if (on === playing) return;
    playing = on;
    if (on) {
      if (crowd.at >= end) crowd.at = 0;
      ticked = performance.now();
      requestAnimationFrame(tick);
    }
    show();
  }
  play.addEventListener("click", () => setPlaying(!playing));
  document.addEventListener("keydown", (e) => {
    if (e.key !== " " || (e.target as HTMLElement).closest("button, input, a")) return;
    e.preventDefault();
    setPlaying(!playing);
  });
  bar.addEventListener("input", () => {
    crowd.at = Number(bar.value);
    show();
    stage.redraw();
  });

  const speeds = wireMenu("speed", SPEEDS.map(([, name]) => name), SPEEDS.findIndex(([seconds]) => seconds === speed), (n) => {
    speed = SPEEDS[n][0];
    speeds.now.textContent = SPEEDS[n][2];
    show();
    stage.redraw();
  });
  SPEEDS.forEach(([seconds, , short], n) => {
    speeds.notes[n].textContent = lasting(end / seconds);
    if (seconds === speed) speeds.now.textContent = short;
  });

  // Day and night: by the servers' clock, or always one of them.
  let sky = "server";
  const relight = () => {
    showSky(saved.launch + crowd.at);
    stage.redraw();
  };
  wirePick("light", (light) => {
    sky = light;
    relight();
  });
  const hourText = (hour: number) => dayClock.format(Math.floor(hour * 60) * 60000);
  function showSky(unix: number) {
    const hour = sky === "server" ? hourIn(SERVER_ZONE, unix) : null, switches = stage.switches;
    // Night comes and goes by itself up to 4 hours a second. Faster, it would only flash, so it stays day while it plays.
    Object.assign(switches, { hour, night: sky === "night", depth: !playing || speed <= 4 * HOUR ? 1 : 0 });
    $("clock").hidden = hour === null;
    if (hour === null) return;
    const dark = skyOver(hour)[3] >= 0.5;
    $("sky-sun").toggleAttribute("hidden", dark);
    $("sky-moon").toggleAttribute("hidden", !dark);
    $("clock-time").textContent = hourText(hour);
  }
  for (const input of document.querySelectorAll<HTMLInputElement>("[data-show]")) {
    input.addEventListener("change", () => {
      crowd[input.dataset.show as "roads" | "levels"] = input.checked;
      stage.redraw();
    });
  }
  for (const button of document.querySelectorAll<HTMLButtonElement>("[data-colour]")) {
    button.addEventListener("click", () => {
      crowd.colour = button.dataset.colour as typeof crowd.colour;
      for (const b of document.querySelectorAll<HTMLButtonElement>("[data-colour]")) b.setAttribute("aria-pressed", String(b === button));
      stage.redraw();
    });
  }

  // A character under the pointer, and following one: a click, until the map is dragged.
  function hideTip() {
    tip.hidden = true;
    canvas.classList.remove("pointing");
  }
  function unfollow() {
    crowd.followed = null;
    stage.follow = false;
    $("following").hidden = true;
    stage.redraw();
  }
  let pointer: { x: number; y: number } | null = null;
  function point() {
    // A character first, then a boat.
    const found = pointer && crowd.nearest(pointer.x, pointer.y), port = pointer && !found && stage.switches.fleet ? stage.fleet.at(pointer.x, pointer.y) : null;
    if (!found && !port) return hideTip();
    const { x, y, r } = (port ?? found)!;
    if (port) {
      $("tip-title").textContent = port.title;
      $("tip-detail").textContent = port.lines.join("\n");
    } else if (found) {
      $("tip-title").textContent = `Level ${levelAt(found.c, crowd.at)} ${CLASSES[found.c.class]?.name ?? ""}`;
      $("tip-detail").textContent = `${idleAt(found.c, crowd.at) === 0 ? "Playing now" : "Logged out here"}. Click to follow.`;
    }
    tip.hidden = false;
    const left = Math.max(8, Math.min(canvas.clientWidth - tip.offsetWidth - 8, x - tip.offsetWidth / 2));
    const above = y - r - tip.offsetHeight - 8;
    tip.style.translate = `${left}px ${above > 8 ? above : y + r + 8}px`;
    canvas.classList.add("pointing");
  }
  canvas.addEventListener("pointermove", (e) => {
    pointer = e.buttons === 0 ? { x: e.offsetX, y: e.offsetY } : null;
    point();
  });
  canvas.addEventListener("pointerleave", () => {
    pointer = null;
    hideTip();
  });
  let down = { x: 0, y: 0 };
  canvas.addEventListener("pointerdown", (e) => (down = { x: e.offsetX, y: e.offsetY }));
  canvas.addEventListener("pointerup", (e) => {
    if (Math.hypot(e.offsetX - down.x, e.offsetY - down.y) > (e.pointerType === "mouse" ? 4 : 10)) return;
    const found = crowd.nearest(e.offsetX, e.offsetY, e.pointerType === "mouse" ? undefined : 22);
    if (!found) return;
    crowd.followed = found.c;
    stage.follow = true;
    $("following-name").textContent = `Following a ${(CLASSES[found.c.class]?.name ?? "character").toLowerCase()}`;
    $("following").hidden = false;
    if (stage.camera.scale < 60) stage.moveTo(stage.camera.x, stage.camera.y, 90);
    stage.redraw();
  });
  $("unfollow").addEventListener("click", unfollow);

  $("simulated").hidden = saved.simulated === 0;
  $("simulated-count").textContent = saved.simulated.toLocaleString();

  // All of it, before any of it is shown: the art, and the roads until now.
  await Promise.all([painted, crowd.ready, ...Object.values(icons).map((icon) => icon.decode().catch(() => {})), crowd.warm(end, drawn, tell("roads"))]);
  crowd.at = end;
  show();
  // On a phone it opens on the continent most have been on in the last day.
  const lately = all.filter((c) => idleAt(c, end) < 86400), on = new Map<number, number>();
  for (const c of lately) on.set(c.runs.at(-1)!.c, (on.get(c.runs.at(-1)!.c) ?? 0) + 1);
  const busiest = [...on].sort((a, b) => b[1] - a[1])[0]?.[0], one = lately.find((c) => c.runs.at(-1)!.c === busiest), at = one && placeAt(one, end);
  const home = world.lean && at ? landAround(world, at, stage.size, 100, 215) : null;
  if (home) {
    Object.assign(stage.camera, home);
    stage.redraw();
    await drawn();
    await drawn();
    await Promise.all(stage.prepare());
  }
  await loader.done(() => {
    stage.named = true;
    shown.lift(layer, stage);
    $("panels").hidden = false;
  });
}

start().catch((error) => {
  console.error(error);
  loader.failed();
});
