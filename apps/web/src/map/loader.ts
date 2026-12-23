// The timeline's loading screen (src/components/MapLoader.astro), as the
// game's own: the land's name and a bar over the map, dim and out of focus,
// which comes into focus once everything of the first view is there.
import { loadFriz } from "@road-to-sixty/map/font";
import { ART } from "./files";

const FASTEST = 1600;                   // milliseconds the bar takes at least, so it is seen when all is cached
const TIP = 4500;                       // how long each tip stays
const FULL = 350, REVEAL = 1100;        // how long the bar stays full, and the screen takes to go

export function createLoader(root: HTMLElement) {
  const part = (name: string) => root.querySelector<HTMLElement>(`[data-${name}]`)!;
  const bar = part("bar"), tips = [...root.querySelectorAll<HTMLElement>("[data-tip]")];
  let goal = 0, shown = 0, last = performance.now(), frame = 0, arrived = () => {};
  function tick(now: number) {
    const since = Math.min(100, Math.max(0, now - last));
    last = now;
    shown = Math.min(goal, shown + Math.min(since / FASTEST, (goal - shown) * (1 - Math.exp(-since / 160)) + 0.0015));
    bar.style.setProperty("--full", String(shown));
    if (shown >= 1) return arrived();
    frame = requestAnimationFrame(tick);
  }
  frame = requestAnimationFrame(tick);
  let tip = 0;
  const turning = setInterval(() => {
    tips[tip].classList.remove("on");
    tips[(tip = (tip + 1) % tips.length)].classList.add("on");
  }, TIP);
  // The bar's pictures first, or it would come in pieces; but it isn't waited for long.
  const pictures = [...root.querySelectorAll("img")].map((image) => image.decode().catch(() => {}));
  void Promise.race([Promise.all([...pictures, loadFriz(ART).then(() => document.fonts.load('700 16px "Cinzel"'))]), pause(700)]).then(() => root.classList.add("in"));

  return {
    // How much is there, 0 to 1; it never goes back.
    to(share: number) {
      goal = Math.max(goal, Math.min(0.995, share));
    },
    // The land, behind the bar.
    land() {
      document.documentElement.classList.add("map-there");
    },
    // Everything is there: the bar fills, then `reveal` is told and the screen goes.
    async done(reveal: () => void) {
      await new Promise<void>((done) => {
        arrived = done;
        goal = 1;
      });
      await pause(FULL);
      reveal();
      root.classList.add("gone");
      document.documentElement.classList.add("map-shown");
      clearInterval(turning);
      await pause(REVEAL);
      root.hidden = true;
    },
    failed() {
      cancelAnimationFrame(frame);
      clearInterval(turning);
      root.classList.add("in", "failed");
    },
  };
}

const pause = (ms: number) => new Promise<void>((done) => setTimeout(done, ms));
// Waits for all of these, telling how many of them are in.
export async function each(all: Promise<unknown>[], tell: (share: number) => void) {
  let come = 0;
  await Promise.all(all.map((one) => one.catch(() => {}).then(() => tell(++come / all.length))));
}
// The next time the page has been drawn, for work in pieces that lets it be.
export const drawn = () => new Promise<void>((done) => requestAnimationFrame(() => setTimeout(done)));
