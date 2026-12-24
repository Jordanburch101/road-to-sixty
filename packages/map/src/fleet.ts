// The boats and zeppelins between the lands, each on its way along its own
// course, and a sign at every place they stop. The courses are the game's own
// near land, with a way found for them over the open sea (relief/fleet.py).
// Where each is just now the game tells nobody: they keep a timetable of ours
// by the clock, the same as the Smooth Map addon's (its Fleet.lua), so a boat
// is at the same place in both.
import { createPictures } from "./pictures";

const YARD = 1600 / 3 / 512;            // yards a unit of the picture (living.ts's UNIT)
const LEAN = Math.cos((35 * Math.PI) / 180);
const SPEED = 30, STOP = 60;            // yards a second, and seconds at a pier
const TURNS = 32, ACROSS = 8, SMALL = 128, FOAM = 256;    // headings, how many side by side on a sheet, and its pixels for each
// From the game's models (fleet_render.py says them): the yards each picture is wide, and where its middle is from the
// model's own, which is what goes along the course: forward of it by -x, to its right by y, and up.
const WIDE = { ship: 150.56, elf: 135.57, zeppelin: 93.41 };
const MIDDLE = { ship: [-7.07, 0.62, 26.01], elf: [-1.11, -3.94, 24.03], zeppelin: [-7.65, -7.78, 1.24] };
const LEAST = 0.4;                      // pixels of the page a yard of them is at least: from far off they are over their true size
const WAKE = { ship: 2, elf: 2.2, zeppelin: 0 };          // how many times as wide the wake's picture is
const SHOWS = [17, 22];                 // units a pixel covers: all there from the first, none from the second
const SAME = 260;                       // units within which stops are one place
const SIGN = 28;                        // pixels
const STEP = 15, SWING = 3;             // yards between the places its heading is worked out at, and over how many of them to each side it is evened out, twice
const ROUNDS = 24;                      // yards to each side by which a corner of its course is rounded off
const FADES = 260;                      // milliseconds one heading's picture takes to pass into the next's

type Kind = keyof typeof WIDE;
type Side = "alliance" | "horde" | "neutral";
// By the game's number for each path: what goes there, for whom, and its stops in order.
const ROUTES: Record<number, [Kind, Side, ...string[]]> = {
  241: ["ship", "neutral", "Ratchet", "Booty Bay"],
  292: ["ship", "alliance", "Menethil Harbor", "Theramore"],
  293: ["elf", "alliance", "Rut'theran Village", "Auberdine"],
  303: ["elf", "alliance", "Feathermoon Stronghold", "The Forgotten Coast", "Feathermoon Stronghold"],
  11167: ["ship", "alliance", "Menethil Harbor", "Southshore", "Auberdine"],
  11391: ["ship", "neutral", "Gadgetzan", "Powderfuse Port"],
  11616: ["ship", "alliance", "Auberdine", "Stormwind Harbor"],
  285: ["zeppelin", "horde", "Grom'gol", "Orgrimmar"],
  301: ["zeppelin", "horde", "Grom'gol", "Undercity"],
  302: ["zeppelin", "horde", "Orgrimmar", "Undercity"],
  11398: ["zeppelin", "alliance", "Dalaran", "Valanaar Skydocks"],
  11457: ["zeppelin", "horde", "Thunder Bluff", "Valanaar"],
};

// The file: by path, its stops (which of the points) and its points, in the picture's units.
export type Courses = Record<string, { stops: number[]; points: [number, number][] }>;
// far: yards from the first point to each; turns: which way it faces at each STEP or so; round: seconds it takes in all; first: how far into it one is at 0.
export type Route = { kind: Kind; side: Side; names: string[]; stops: number[]; points: [number, number][]; far: number[]; round: number; first: number; turns: number[] };
export type Place = { name: string; side: Side; x: number; y: number; stops: { route: Route; stop: number }[] };

export function readCourses(courses: Courses): Route[] {
  return Object.entries(courses).filter(([path]) => path in ROUTES).map(([path, { stops, points }]) => {
    const [kind, side, ...names] = ROUTES[Number(path)]!, ring = [...points, points[0]!], far = [0];
    for (let i = 1; i < ring.length; i++) far.push(far[i - 1]! + Math.hypot(ring[i]![0] - ring[i - 1]![0], (ring[i]![1] - ring[i - 1]![1]) / LEAN) * YARD);
    const round = far.at(-1)! / SPEED + STOP * stops.length;
    const r: Route = { kind, side, names, stops, points: ring, far, round, first: (Number(path) * 37) % round, turns: [] };
    r.turns = headings(r);
    return r;
  });
}

// Where one is on its course: how far along, the stop it is at (or null) and the one it goes to next; and for how long it has lain or gone.
export function whereabouts(r: Route, seconds: number): { far: number; at: number | null; to: number; since: number } {
  let t = (seconds + r.first) % r.round;
  const long = r.far.at(-1)!;
  for (let i = 0; i < r.stops.length; i++) {
    const to = (i + 1) % r.stops.length, from = r.far[r.stops[i]!]!;
    if (t < STOP) return { far: from, at: i, to, since: t };
    t -= STOP;
    const leg = (r.far[r.stops[to]!]! - from + long) % long || long;
    if (t < leg / SPEED) return { far: (from + t * SPEED) % long, at: null, to, since: t };
    t -= leg / SPEED;
  }
  return { far: r.far[r.stops[0]!]!, at: 0, to: 1 % r.stops.length, since: 0 };
}

// The point of its course that far along.
function point(r: Route, far: number): [number, number] {
  const long = r.far.at(-1)!;
  far = ((far % long) + long) % long;
  let low = 0, high = r.far.length - 2;
  while (low < high) {
    const middle = Math.ceil((low + high) / 2);
    if (r.far[middle]! <= far) low = middle;
    else high = middle - 1;
  }
  const [x0, y0] = r.points[low]!, [x1, y1] = r.points[low + 1]!, part = (far - r.far[low]!) / Math.max(r.far[low + 1]! - r.far[low]!, 0.001);
  return [x0 + (x1 - x0) * part, y0 + (y1 - y0) * part];
}

// Which way one faces along its course, in headings and parts of one, going on past a whole round where it turns so far: from
// each step to the next, evened out over the steps about it. So it swings even where it goes back the way it came.
function headings(r: Route): number[] {
  const long = r.far.at(-1)!, n = Math.max(1, Math.round(long / STEP)), raw: number[] = [];
  for (let i = 0; i < n; i++) {
    const [x0, y0] = point(r, (i * long) / n), [x1, y1] = point(r, ((i + 1) * long) / n), last = raw.at(-1) ?? 0;
    raw.push(Math.hypot(x1 - x0, y1 - y0) < 1 ? last : last + apart((Math.atan2(-(y1 - y0) / LEAN, x1 - x0) / (2 * Math.PI)) * TURNS, last));
  }
  const whole = raw[n - 1]! + apart(raw[0]!, raw[n - 1]!) - raw[0]!;         // (all it has turned by the time it is back)
  let turns = raw;
  for (let pass = 0; pass < 2; pass++) {
    const from = turns;
    turns = from.map((_, i) => {
      let sum = 0;
      for (let j = i - SWING; j <= i + SWING; j++) sum += from[((j % n) + n) % n]! + Math.floor(j / n) * whole;
      return sum / (SWING * 2 + 1);
    });
  }
  return [...turns, turns[0]! + whole];
}

// Where one is that far along, and which way it faces, in headings and parts of one: 0 is east, and they go round to the
// north. A course is straight lines with corners: it swings round them, a little inside each, but keeps to its piers.
export function along(r: Route, far: number): { x: number; y: number; turn: number } {
  const long = r.far.at(-1)!, pier = Math.min(...r.stops.map((s) => Math.abs(((far - r.far[s]! + long * 1.5) % long) - long / 2))), by = Math.min(ROUNDS, pier);
  const [x, y] = point(r, far), [xa, ya] = point(r, far - by), [xb, yb] = point(r, far + by);
  // (each heading is that of the middle of its step)
  const n = r.turns.length - 1, at = (((far / long) * n - 0.5) % n + n) % n, i = Math.floor(at), turn = (((r.turns[i]! + (r.turns[i + 1]! - r.turns[i]!) * (at - i)) % TURNS) + TURNS) % TURNS;
  return { x: (xa + 2 * x + xb) / 4, y: (ya + 2 * y + yb) / 4, turn: (turn + TURNS) % TURNS };
}
// How far one heading is from another, to the left or (below 0) the right.
export function apart(to: number, from: number): number {
  return ((((to - from) % TURNS) + TURNS * 1.5) % TURNS) - TURNS / 2;
}

// How far from its place the middle of its picture is, for a picture that wide, right and down.
export function middle(kind: Kind, turn: number, size: number): [number, number] {
  const [x, y, up] = MIDDLE[kind] as [number, number, number], k = size / WIDE[kind], round = (2 * Math.PI * turn) / TURNS + Math.PI;    // (their bows are at -x)
  const east = x * Math.cos(round) - y * Math.sin(round), north = x * Math.sin(round) + y * Math.cos(round);
  return [east * k, -(north * LEAN + up * Math.sqrt(1 - LEAN * LEAN)) * k];
}

// What the sea's shader is told of a boat (seaflow.js): its place in the picture's units and the way it goes, south down the
// page; how many times its true size it is drawn, how much it is under way, how far aside its course was 150 yards back, and
// how many yards it has come.
export type Stirs = { x: number; y: number; on: [number, number]; size: number; going: number; bend: number; come: number };
export function stirs(r: Route, seconds: number, size: number): Stirs {
  const is = whereabouts(r, seconds), long = r.far.at(-1)!, back = (yards: number) => along(r, (is.far - yards * size + long * 2) % long);
  const { x, y, turn } = along(r, is.far), way = (2 * Math.PI * turn) / TURNS, on: [number, number] = [Math.cos(way), -Math.sin(way)];
  const ground = (p: { x: number; y: number }) => [(p.x - x) * YARD, ((p.y - y) * YARD) / LEAN] as const;
  const was = ground(back(150)), lies = is.at !== null;
  // (it gathers way over some seconds, and what it stirred up dies down after it has stopped)
  const going = lies ? Math.exp(-is.since / 4) : 1 - Math.exp(-is.since / 3);
  return { x, y, on, size, going, bend: (was[0] * -on[1] + was[1] * on[0]) / size, come: (lies ? 400 : 20 + (is.since * SPEED) / size) };
}

export function placesOf(routes: Route[]): Place[] {
  const places: Place[] = [];
  for (const route of routes) route.stops.forEach((at, stop) => {
    const [x, y] = route.points[at]!, name = route.names[stop]!;
    const same = places.find((p) => p.name === name && Math.abs(p.x - x) + Math.abs(p.y - y) < SAME);
    if (same) same.stops.push({ route, stop });
    else places.push({ name, side: route.side, x, y, stops: [{ route, stop }] });
  });
  return places;
}

const goes = (r: Route) => (r.kind === "zeppelin" ? "Zeppelin" : "Boat");
// Where one gets to from a place, a line for each way: "Boat to Southshore, then Auberdine".
export function waysFrom(place: Place): string[] {
  return [...new Set(place.stops.map(({ route, stop }) => {
    const on: string[] = [];
    for (let i = 1; i < route.stops.length; i++) {
      const name = route.names[(stop + i) % route.stops.length]!;
      if (name !== place.name && name !== on.at(-1)) on.push(name);
    }
    return `${goes(route)} to ${on.join(", then ")}`;
  }))];
}

// What is under the pointer: where on the page, how large, what to say of it, and for a stop where its next way leads, on the grid.
export type Found = { x: number; y: number; r: number; title: string; lines: string[]; sign: boolean; go?: () => { x: number; y: number } };
// The page: its middle in units, how many a pixel covers, and its size.
type Sight = { x: number; y: number; per: number; width: number; height: number };

// again: something has come, and all is to be drawn anew.
export function createFleet(folder: string, unit: number, again: () => void) {
  const pictures = createPictures(48, again), still = matchMedia("(prefers-reduced-motion: reduce)");
  let routes: Route[] = [], places: Place[] = [], asked = false, sight: Sight | null = null;
  const went = new Map<Place, number>();
  const opened = Date.now() / 1000, now = () => (still.matches ? opened : Date.now() / 1000) % 1000000;
  const strength = (per: number) => Math.min(1, Math.max(0, (SHOWS[1]! - per) / (SHOWS[1]! - SHOWS[0]!)));

  // Asked for once the map is close enough for them.
  function ready(): boolean {
    if (!asked) {
      asked = true;
      void fetch(`${folder}/fleet/courses.json`).then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status))))).then((courses: Courses) => {
        routes = readCourses(courses);
        places = placesOf(routes);
        again();
      }).catch((e) => console.warn("The boats did not load:", e));
    }
    return routes.length > 0;
  }
  const sheet = (name: string, load = true) => pictures.get(`${folder}/fleet/${name}.webp`, load);
  // A picture all in black, for a shadow, made once.
  const blacks = new WeakMap<HTMLCanvasElement, HTMLCanvasElement>();
  function black(of: HTMLCanvasElement) {
    let one = blacks.get(of);
    if (!one) {
      one = Object.assign(document.createElement("canvas"), { width: of.width, height: of.height });
      const pen = one.getContext("2d")!;
      pen.drawImage(of, 0, 0);
      pen.globalCompositeOperation = "source-in";
      pen.fillRect(0, 0, of.width, of.height);
      blacks.set(of, one);
    }
    return one;
  }
  // Which heading's picture each shows, and the one it had before while that goes. The next is taken a little early, once it has come.
  const shows = new Map<Route, { turn: number; was: number | null; since: number }>();
  function showing(r: Route, far: number, ready: (turn: number) => boolean) {
    const soon = Math.round(along(r, far + SPEED * 0.3).turn) % TURNS, time = performance.now();
    let one = shows.get(r);
    // (out of sight meanwhile, it is not seen to turn)
    if (!one || Math.abs(apart(soon, one.turn)) > 4) shows.set(r, (one = { turn: soon, was: null, since: 0 }));
    if (one.was !== null && time - one.since > FADES) one.was = null;
    if (one.was === null && Math.abs(apart(along(r, far + SPEED * 0.3).turn, one.turn)) > 0.6 && ready(soon)) Object.assign(one, { was: one.turn, turn: soon, since: time });
    return { ...one, come: one.was === null ? 1 : (time - one.since) / FADES };
  }
  // Lays a picture of one heading as if it had another: turned as the ground is, which leans.
  function turned(pen: CanvasRenderingContext2D, by: number) {
    const a = (2 * Math.PI * by) / TURNS;
    pen.transform(Math.cos(a), -LEAN * Math.sin(a), Math.sin(a) / LEAN, Math.cos(a), 0, 0);
  }
  const sizeOf = (r: Route, per: number) => WIDE[r.kind] * Math.max(LEAST, 1 / YARD / per);     // pixels of the page
  function cell(pen: CanvasRenderingContext2D, from: HTMLCanvasElement, side: number, turn: number, x: number, y: number, size: number) {
    pen.drawImage(from, (turn % ACROSS) * side, Math.floor(turn / ACROSS) * side, side, side, x - size / 2, y - size / 2, size, size);
  }

  return {
    // The boats and zeppelins, on a canvas whose left top corner is at x0, y0, with k of its pixels a unit and dpr one of the page's.
    // False when there are none in it, and nothing was drawn.
    // stirred: the sea has their wakes already.
    draw(canvas: HTMLCanvasElement, w: number, h: number, x0: number, y0: number, k: number, dpr: number, stirred: boolean): boolean {
      const per = dpr / k, shown = strength(per);
      if (shown === 0 || !ready()) return false;
      const time = now(), seen = routes.flatMap((r, i) => {
        const at = whereabouts(r, time), { x, y, turn } = along(r, at.far), size = sizeOf(r, per) * dpr, [right, down] = middle(r.kind, turn, size), left = (x - x0) * k + right, top = (y - y0) * k + down;
        return left > -size * 2 && top > -size * 2 && left < w + size * 2 && top < h + size * 2 ? [{ r, i, at, turn, size, left, top }] : [];
      });
      if (seen.length === 0) return false;
      const pen = canvas.getContext("2d")!;
      if (canvas.width !== w || canvas.height !== h) Object.assign(canvas, { width: w, height: h });
      else pen.clearRect(0, 0, w, h);
      pen.imageSmoothingQuality = "high";
      for (const { r, i, at, turn, size, left, top } of seen.sort((a, b) => Number(a.r.kind === "zeppelin") - Number(b.r.kind === "zeppelin"))) {
        const flies = r.kind === "zeppelin", foam = flies || stirred ? null : sheet("wake");
        if (foam) {
          // (it comes as the boat gets under way, and dies down at the pier)
          pen.globalAlpha = shown * 0.8 * (at.at === null ? 1 - Math.exp(-0.7 * at.since) : Math.exp(-0.7 * at.since));
          cell(pen, foam, FOAM, Math.round(turn) % TURNS, left, top, size * WAKE[r.kind]);
        }
        // (the small one until the large one has come, so none is ever missing)
        const large = size > SMALL * 1.1, small = sheet(r.kind), is = showing(r, at.far, (n) => (large ? sheet(`${r.kind}_${n}`) : small) !== null);
        // A zeppelin hangs in the wind; a boat rides the swell, a little up and down and from side to side.
        const up = still.matches ? 0 : flies ? 0.02 * Math.sin(time * 1.1 + i) : 0.004 * Math.sin(time * 0.9 + i * 2), lean = still.matches || flies ? 0 : 0.014 * Math.sin(time * 0.7 + i) + 0.006 * Math.sin(time * 1.7 + i * 3);
        const lay = (n: number, x: number, y: number, wide: number, strong: number, shade: boolean) => {
          const near = large ? sheet(`${r.kind}_${n}`) : null, from = near ?? small;
          if (!from || strong <= 0) return;
          const picture = shade ? black(from) : from;
          pen.save();
          pen.globalAlpha = strong;
          pen.translate(x, y);
          pen.rotate(shade ? 0 : lean);
          turned(pen, apart(turn, n));
          if (near) pen.drawImage(picture, -wide / 2, -wide / 2, wide, wide);
          else cell(pen, picture, SMALL, n, 0, 0, wide);
          pen.restore();
        };
        if (flies) lay(is.turn, left + size * 0.22, top + size * 0.42, size * 0.8, shown * 0.25, true);
        if (is.was !== null) lay(is.was, left, top + size * up, size, shown * Math.min(1, 3 - 3 * is.come), false);
        lay(is.turn, left, top + size * up, size, shown * is.come, false);
      }
      pen.globalAlpha = 1;
      return true;
    },
    // The boats whose waves can be seen from there, for the sea.
    stirs(w: number, h: number, x0: number, y0: number, k: number, dpr: number): Stirs[] {
      const per = dpr / k, shown = strength(per);
      if (shown === 0 || !ready()) return [];
      const size = Math.max(1, LEAST * per * YARD), room = (420 * size) / YARD, time = now();
      return routes.filter((r) => r.kind !== "zeppelin").map((r) => stirs(r, time, size))
        .filter((b) => b.x > x0 - room && b.y > y0 - room && b.x < x0 + w / k + room && b.y < y0 + h / k + room)
        .map((b) => ({ ...b, going: b.going * shown }));
    },
    // The signs where they stop, over the page's roads.
    signs(ctx: CanvasRenderingContext2D, at: Sight) {
      sight = at;
      const shown = strength(at.per);
      if (shown === 0 || !ready()) return;
      const to = (x: number, y: number): [number, number] => [(x - at.x) / at.per + at.width / 2, (y - at.y) / at.per + at.height / 2];
      ctx.globalAlpha = shown;
      for (const p of places) {
        const [x, y] = to(p.x, p.y), sign = x > -SIGN && y > -SIGN && x < at.width + SIGN && y < at.height + SIGN && sheet(p.side);
        if (sign) ctx.drawImage(sign, x - SIGN / 2, y - SIGN / 2, SIGN, SIGN);
      }
      ctx.globalAlpha = 1;
    },
    // Where those will be, for the names to keep clear of.
    spots(at: Sight): { x: number; y: number; r: number }[] {
      if (strength(at.per) === 0) return [];
      return places.map((p) => ({ x: (p.x - at.x) / at.per + at.width / 2, y: (p.y - at.y) / at.per + at.height / 2, r: SIGN / 2 }));
    },
    // What is at a place of the page: a stop's sign, or else a boat if boats() lets it be.
    at(px: number, py: number, boats = () => true): Found | null {
      let found: Found | null = null;
      if (sight && strength(sight.per) > 0.3) {
        const { x, y, per, width, height } = sight, to = (a: number, b: number): [number, number] => [(a - x) / per + width / 2, (b - y) / per + height / 2];
        const place = places.find((p) => Math.hypot(to(p.x, p.y)[0] - px, to(p.x, p.y)[1] - py) < SIGN / 2 + 2);
        if (place) {
          const [a, b] = to(place.x, place.y);
          found = { x: a, y: b, r: SIGN / 2, title: place.name, lines: [...waysFrom(place), "Click to go to the other end"], sign: true, go: () => {
            // (from a place with several, to each in turn)
            const n = went.get(place) ?? 0, { route, stop } = place.stops[n % place.stops.length]!;
            went.set(place, n + 1);
            const other = route.stops.map((_, i) => (stop + 1 + i) % route.stops.length).find((i) => route.names[i] !== place.name)!;
            const [gx, gy] = route.points[route.stops[other]!]!;
            return { x: gx / unit, y: gy / unit };
          } };
        } else if (boats()) for (const r of routes) {
          const is = whereabouts(r, now()), here = along(r, is.far), [left, top] = to(here.x, here.y), size = sizeOf(r, per), [right, down] = middle(r.kind, here.turn, size), a = left + right, b = top + down;
          if (Math.abs(a - px) > size * 0.3 || Math.abs(b - py) > size * 0.2) continue;
          found = { x: a, y: b, r: size * 0.25, title: goes(r), lines: [is.at === null ? `On its way to ${r.names[is.to]}` : `At ${r.names[is.at]}, next to ${r.names[is.to]}`, "Its real course, but not its real place just now"], sign: false };
          break;
        }
      }
      return found;
    },
  };
}
export type Fleet = ReturnType<typeof createFleet>;
