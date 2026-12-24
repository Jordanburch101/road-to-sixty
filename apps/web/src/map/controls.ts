// The controls every map page has (src/components/MapControls.astro): zoom,
// the panel of options, and the menus and choices in and beside it.
import { loadFriz } from "@road-to-sixty/map/font";
import type { Stage } from "@road-to-sixty/map/stage";
import { ART } from "./files";

const all = <T extends HTMLElement>(what: string) => [...document.querySelectorAll<T>(what)];

export function wireWorld(stage: Stage) {
  const on = (id: string, fn: () => void) => document.getElementById(id)!.addEventListener("click", fn);
  on("in", () => stage.zoomBy(1.8));
  on("out", () => stage.zoomBy(1 / 1.8));
  on("fit", () => stage.fit());

  wirePanel("options", "button, input");
  const switches = stage.switches;
  for (const input of all<HTMLInputElement>("[data-switch]")) {
    input.addEventListener("change", () => {
      switches[input.dataset.switch as "clouds" | "mists" | "waves" | "fleet" | "lands" | "towns"] = input.checked;
      stage.redraw();
    });
  }
  wirePick("night", (night) => {
    switches.night = night === "true";
    stage.redraw();
  });
  // The canvas doesn't wait for a font: drawn again once the towns' has come.
  Promise.all([loadFriz(ART), document.fonts.load("16px Marcellus")]).then(() => stage.redraw()).catch(() => {});
}
// A click on the sign of a place where boats or zeppelins stop goes to where they lead. False if there is none there.
export function visitPort(stage: Stage, e: PointerEvent): boolean {
  const go = stage.switches.fleet && stage.fleet.at(e.offsetX, e.offsetY, () => false)?.go;
  if (!go) return false;
  const { x, y } = go();
  stage.follow = false;
  stage.moveTo(x, y);
  return true;
}

// A button that opens what is over it, and puts the keyboard on the first of
// `first` there. Escape or a press anywhere else closes it.
function wirePanel(id: string, first: string) {
  const root = document.getElementById(id)!, button = root.querySelector("button")!, menu = document.getElementById(`${id}-menu`)!;
  function show(open: boolean) {
    menu.hidden = !open;
    button.setAttribute("aria-expanded", String(open));
    if (open) menu.querySelector<HTMLElement>(first)?.focus({ focusVisible: false } as FocusOptions);
  }
  button.addEventListener("click", () => show(Boolean(menu.hidden)));
  document.addEventListener("keydown", (e) => {
    if (e.key !== "Escape" || menu.hidden) return;
    show(false);
    button.focus();
  });
  document.addEventListener("pointerdown", (e) => {
    if (!menu.hidden && !root.contains(e.target as Node)) show(false);
  });
  return { root, menu, show };
}

// Buttons side by side of which one is pressed: those with data-<key>.
export function wirePick(key: string, choose: (value: string) => void) {
  const buttons = all<HTMLButtonElement>(`button[data-${key}]`);
  for (const b of buttons) {
    b.addEventListener("click", () => {
      for (const other of buttons) other.setAttribute("aria-pressed", String(other === b));
      choose(b.dataset[key]!);
    });
  }
}

// A choice with a menu (src/components/MapMenu.astro). Its options are radio
// buttons, so the arrow keys try each in turn; a click chooses one and closes
// it. Returns the button's text, and each option's note, to write in.
export function wireMenu(id: string, options: string[], chosen: number, choose: (n: number) => void) {
  const { root, menu, show } = wirePanel(id, "input:checked");
  menu.addEventListener("keydown", (e) => {
    if (e.key !== "Enter") return;
    e.preventDefault();      // or it presses the button too, and opens it again
    show(false);
    root.querySelector("button")!.focus();
  });
  const notes = options.map((name, n) => {
    const row = document.createElement("label"), input = document.createElement("input"), note = document.createElement("small");
    Object.assign(input, { type: "radio", name: id, checked: n === chosen });
    input.addEventListener("change", () => choose(n));
    row.append(input, name, note);
    // A press chooses, then closes. (The arrow keys click too, with no detail, and leave it open.)
    row.addEventListener("click", (e) => e.detail > 0 && setTimeout(() => show(false)));
    menu.append(row);
    return note;
  });
  return { now: root.querySelector<HTMLElement>("[data-now]")!, notes };
}
