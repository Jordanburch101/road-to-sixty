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
const LEAST = { ship: 54, elf: 54, zeppelin: 46 };        // pixels of the page a picture is wide at least
const WIDE = { ship: 206, elf: 206, zeppelin: 150 };      // and units close by: over its true size, or none would be found
const WAKE = { ship: 2, elf: 2.2, zeppelin: 0 };          // how many times as wide the wake's picture is
const SHOWS = [17, 22];                 // units a pixel covers: all there from the first, none from the second
const SAME = 260;                       // units within which stops are one place
const SIGN = 28;                        // pixels
const DOT = 11;                         // pixels between the dots of a course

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
// far: yards from the first point to each; round: seconds it takes in all; first: how far into it one is at 0.
export type Route = { kind: Kind; side: Side; names: string[]; stops: number[]; points: [number, number][]; far: number[]; round: number; first: number };
export type Place = { name: string; side: Side; x: number; y: number; stops: { route: Route; stop: number }[] };

export function readCourses(courses: Courses): Route[] {
  return Object.entries(courses).filter(([path]) => path in ROUTES).map(([path, { stops, points }]) => {
    const [kind, side, ...names] = ROUTES[Number(path)]!, ring = [...points, points[0]!], far = [0];
    for (let i = 1; i < ring.length; i++) far.push(far[i - 1]! + Math.hypot(ring[i]![0] - ring[i - 1]![0], (ring[i]![1] - ring[i - 1]![1]) / LEAN) * YARD);
    const round = far.at(-1)! / SPEED + STOP * stops.length;
    return { kind, side, names, stops, points: ring, far, round, first: (Number(path) * 37) % round };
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

// The place that far along, and which of the headings it has there: 0 is east, and they go round to the north.
export function along(r: Route, far: number): { x: number; y: number; turn: number } {
  let low = 0, high = r.far.length - 2;
  while (low < high) {
    const middle = Math.ceil((low + high) / 2);
    if (r.far[middle]! <= far) low = middle;
    else high = middle - 1;
  }
  const [x0, y0] = r.points[low]!, [x1, y1] = r.points[low + 1]!, part = (far - r.far[low]!) / Math.max(r.far[low + 1]! - r.far[low]!, 0.001);
  const turn = Math.round((Math.atan2(-(y1 - y0) / LEAN, x1 - x0) / (2 * Math.PI)) * TURNS);
  return { x: x0 + (x1 - x0) * part, y: y0 + (y1 - y0) * part, turn: (turn + TURNS) % TURNS };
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

// again: something has come, or what is pointed at has changed, and all is to be drawn anew.
export function createFleet(folder: string, unit: number, again: () => void) {
  const pictures = createPictures(48, again), still = matchMedia("(prefers-reduced-motion: reduce)");
  let routes: Route[] = [], places: Place[] = [], asked = false, sight: Sight | null = null;
  let lit: Route[] = [];                // whose courses show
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
  const sizeOf = (r: Route, per: number) => Math.max(LEAST[r.kind], WIDE[r.kind] / per);      // pixels of the page
  function cell(pen: CanvasRenderingContext2D, from: HTMLCanvasElement, side: number, turn: number, x: number, y: number, size: number) {
    pen.drawImage(from, (turn % ACROSS) * side, Math.floor(turn / ACROSS) * side, side, side, x - size / 2, y - size / 2, size, size);
  }

  // The course of what is pointed at, as dots, on the boats' canvas and under them.
  function course(pen: CanvasRenderingContext2D, r: Route, x0: number, y0: number, k: number, dpr: number, w: number, h: number) {
    const step = DOT * dpr, wide = 2 * dpr;
    pen.fillStyle = r.kind === "zeppelin" ? "#ff9e5c" : "#ffeda8";
    pen.strokeStyle = "rgb(10 20 30 / 0.55)";
    pen.lineWidth = dpr;
    pen.beginPath();
    let left = 0;
    for (let i = 1; i < r.points.length; i++) {
      const [xa, ya] = r.points[i - 1]!, [xb, yb] = r.points[i]!, long = Math.hypot(xb - xa, yb - ya) * k;
      for (; left <= long && long > 0; left += step) {
        const x = (xa + ((xb - xa) * left) / long - x0) * k, y = (ya + ((yb - ya) * left) / long - y0) * k;
        if (x < -wide || y < -wide || x > w + wide || y > h + wide) continue;
        pen.moveTo(x + wide, y);
        pen.arc(x, y, wide, 0, Math.PI * 2);
      }
      left -= long;
    }
    pen.stroke();
    pen.fill();
  }

  return {
    // The boats and zeppelins, on a canvas whose left top corner is at x0, y0, with k of its pixels a unit and dpr one of the page's.
    // False when there are none in it, and nothing was drawn.
    draw(canvas: HTMLCanvasElement, w: number, h: number, x0: number, y0: number, k: number, dpr: number): boolean {
      const per = dpr / k, shown = strength(per);
      if (shown === 0 || !ready()) return false;
      const time = now(), seen = routes.flatMap((r, i) => {
        const at = whereabouts(r, time), { x, y, turn } = along(r, at.far), size = sizeOf(r, per) * dpr, left = (x - x0) * k, top = (y - y0) * k;
        return left > -size * 2 && top > -size * 2 && left < w + size * 2 && top < h + size * 2 ? [{ r, i, at, turn, size, left, top }] : [];
      });
      if (seen.length === 0 && lit.length === 0) return false;
      const pen = canvas.getContext("2d")!;
      if (canvas.width !== w || canvas.height !== h) Object.assign(canvas, { width: w, height: h });
      else pen.clearRect(0, 0, w, h);
      pen.imageSmoothingQuality = "high";
      pen.globalAlpha = shown * 0.9;
      for (const r of lit) course(pen, r, x0, y0, k, dpr, w, h);
      for (const { r, i, at, turn, size, left, top } of seen.sort((a, b) => Number(a.r.kind === "zeppelin") - Number(b.r.kind === "zeppelin"))) {
        const flies = r.kind === "zeppelin", foam = flies ? null : sheet("wake");
        if (foam) {
          // (it comes as the boat gets under way, and dies down at the pier)
          pen.globalAlpha = shown * 0.8 * (at.at === null ? 1 - Math.exp(-0.7 * at.since) : Math.exp(-0.7 * at.since));
          cell(pen, foam, FOAM, turn, left, top, size * WAKE[r.kind]);
        }
        // (the small one until the large one has come, so none is ever missing)
        const near = size > SMALL * 1.1 ? sheet(`${r.kind}_${turn}`) : null, small = near ? null : sheet(r.kind);
        const picture = near ?? small;
        if (!picture) continue;
        const lay = (from: HTMLCanvasElement, x: number, y: number, wide: number) => (near ? pen.drawImage(from, x - wide / 2, y - wide / 2, wide, wide) : cell(pen, from, SMALL, turn, x, y, wide));
        if (flies) {
          pen.globalAlpha = shown * 0.25;
          lay(black(picture), left + size * 0.22, top + size * 0.42, size * 0.8);
        }
        pen.globalAlpha = shown;
        lay(picture, left, top + (flies && !still.matches ? size * 0.02 * Math.sin(time * 1.1 + i) : 0), size);
      }
      pen.globalAlpha = 1;
      return true;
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
    // What is at a place of the page: a stop's sign, or else a boat if boats() lets it be. Its course shows until this is
    // asked of another place, or of none.
    at(px = -1e4, py = -1e4, boats = () => true): Found | null {
      let found: Found | null = null, of: Route[] = [];
      if (sight && strength(sight.per) > 0.3) {
        const { x, y, per, width, height } = sight, to = (a: number, b: number): [number, number] => [(a - x) / per + width / 2, (b - y) / per + height / 2];
        const place = places.find((p) => Math.hypot(to(p.x, p.y)[0] - px, to(p.x, p.y)[1] - py) < SIGN / 2 + 2);
        if (place) {
          const [a, b] = to(place.x, place.y);
          of = place.stops.map((s) => s.route);
          found = { x: a, y: b, r: SIGN / 2, title: place.name, lines: [...waysFrom(place), "Click to go to the other end"], sign: true, go: () => {
            // (from a place with several, to each in turn)
            const n = went.get(place) ?? 0, { route, stop } = place.stops[n % place.stops.length]!;
            went.set(place, n + 1);
            const other = route.stops.map((_, i) => (stop + 1 + i) % route.stops.length).find((i) => route.names[i] !== place.name)!;
            const [gx, gy] = route.points[route.stops[other]!]!;
            return { x: gx / unit, y: gy / unit };
          } };
        } else if (boats()) for (const r of routes) {
          const is = whereabouts(r, now()), here = along(r, is.far), [a, b] = to(here.x, here.y), size = sizeOf(r, per);
          if (Math.abs(a - px) > size * 0.3 || Math.abs(b - py) > size * 0.2) continue;
          of = [r];
          found = { x: a, y: b, r: size * 0.25, title: goes(r), lines: [is.at === null ? `On its way to ${r.names[is.to]}` : `At ${r.names[is.at]}, next to ${r.names[is.to]}`, "Its real course, but not its real place just now"], sign: false };
          break;
        }
      }
      if (of.length !== lit.length || of.some((r, i) => r !== lit[i])) {
        lit = of;
        again();
      }
      return found;
    },
  };
}
export type Fleet = ReturnType<typeof createFleet>;
