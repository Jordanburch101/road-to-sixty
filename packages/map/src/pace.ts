// How much a computer can take of what moves on the relief (living.ts). It is
// told of every frame while that is on the screen; when they come too
// seldom, the moving layers are drawn coarser and less often, a step at a
// time, until they come well again. All of them are soft, so the first steps
// hardly show.
export type Level = {
  fine: number;                 // of the screen's own pixels, how many a layer is drawn with, each way
  moving: number;               // milliseconds between two paintings while the map moves (it is slid along in between)
  resting: number;              // and while it doesn't
  frozen?: boolean;             // nothing moves by itself: it is drawn for a view, and stays
};
const LEVELS: Level[] = [
  { fine: 1, moving: 15, resting: 32 },
  { fine: 0.7, moving: 24, resting: 32 },
  { fine: 0.5, moving: 32, resting: 40 },
  { fine: 0.35, moving: 48, resting: 60 },
  { fine: 0.25, moving: 80, resting: 110 },
  { fine: 0.25, moving: 600, resting: 1000, frozen: true },
];
const FRAMES = 36, SPAN = 1500; // looked at together, or as many as come in so many milliseconds: the middle one, so a hitch while something loads counts for nothing
const AWAY = 6000;              // a gap longer than this is the page having been out of sight
const LATE = 30, VERY = 70, HOPELESS = 180;     // milliseconds a frame from which a step down is taken, two, and all of them
const EASY = 14, CALM = 12;     // and under which, for so many looks on end, a step up is tried
const SCREEN = 1.2, SLOWEST = 20;               // or under so many times the best there has been, as most screens show no frame in less than 16.7; but not over this
const AGAIN = 2;                // a step that was too much is tried again too, after so many times as long, and three times that whenever it is too much again: a crowd or a hitch goes by, and what it cost was never given back
const KEPT = "relief-pace";

export function createPace(store: Pick<Storage, "getItem" | "setItem"> | null = typeof sessionStorage === "undefined" ? null : sessionStorage) {
  let at = Math.min(LEVELS.length - 1, Math.max(0, Number(store?.getItem(KEPT)) || 0)), last = 0, easy = 0;
  let calm = CALM;              // looks on end that must be easy before a step up
  let floor = 0, again = AGAIN; // the finest step that has not been too much
  let best = Infinity;          // the shortest a frame has been taking
  const gaps: number[] = [];
  let span = 0;
  const to = (level: number) => {
    at = Math.min(LEVELS.length - 1, Math.max(0, level));
    store?.setItem(KEPT, String(at));
  };
  return {
    get level() {
      return LEVELS[at];
    },
    get step() {
      return at;
    },
    tick(now: number) {
      const gap = now - last;
      last = now;
      if (gap <= 0 || gap > AWAY) return void (gaps.length = span = 0);
      span += gap;
      if (gaps.push(gap) < FRAMES && (span < SPAN || gaps.length < 4)) return;
      const middle = gaps.sort((a, b) => a - b)[gaps.length >> 1];
      gaps.length = span = 0;
      best = Math.min(best, middle);
      if (middle > LATE) {
        if (at < floor) again *= 3;
        floor = Math.max(floor, at + 1);
        // (with nothing moving any computer looks fast, and to try again holds a hopeless one up for seconds: so ever more seldom)
        if (middle > HOPELESS) calm *= 8;
        easy = 0;
        to(at + (middle > HOPELESS ? LEVELS.length : middle > VERY ? 2 : 1));
      } else if (at > 0 && middle < Math.max(EASY, Math.min(best * SCREEN, SLOWEST))) {
        if (++easy >= (at > floor ? calm : calm * again)) {
          easy = 0;
          to(at - 1);
        }
      } else easy = 0;
    },
  };
}
