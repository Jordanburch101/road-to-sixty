// The gryphons, wyverns, hippogryphs and bats that fly the game's own flight
// paths, each from its flight master to the next: out over Stormwind's walls,
// in at Ironforge's gate, where the mountain hides them. They are the game's
// creatures themselves, drawn by the graphics card as they flap and glide
// (scripts/relief/flyers.py makes the files), so they turn, bank and climb
// without a step. Onyxia is one of them, round and round over her lair, and
// Nefarian about Blackrock Mountain, which hides him on its far side;
// and Un'Goro's devilsaws, on foot. Without WebGL 2 there are none. When each flies nobody can
// know: they keep a timetable of ours by the clock, as the boats do.
import { hush } from "./fog";
const YARD = 1600 / 3 / 512;            // yards a unit of the picture
const COS = Math.cos((35 * Math.PI) / 180), SIN = Math.sin((35 * Math.PI) / 180);
const SPEED = 32;                       // yards a second
const ALOFT = 10;                       // how many are on the flight paths of each continent
const RESTS = 8;                        // seconds one is out of sight at a flight master, between two flights
const BETWEEN = 55;                     // tiles east on the grid: Kalimdor lies before it, the Eastern Kingdoms after
const MOUTH = 200, FITS = 2.1;          // yards from a gate or an arch it goes through, over which it comes down to so many times its true size: what an arch has room for
const SHOWS = [4.5, 7];                 // units a pixel covers: all there from the first, none from the second
const HASTE = 3;                        // seconds one takes to get up to speed, and to slow down
const COMES = 0.7;                      // and to come and go at either end
const HIDES = 14;                       // yards in which one goes behind a roof or into a hill
const SUN = [-0.375, 0.375, 0.848];     // where the light on them is from: east, north, up (the relief's own)
const PITS = ["ironhill", "underpit"];  // the cities whose mountain is taken off as they open: one flying in them shows then

export type Kind = "gryphon" | "wyvern" | "hippogryph" | "bat" | "onyxia" | "nefarian" | "devilsaw";
// at: x and y (half yards on the grid), its height and the ground's (half yards), and whether it can be seen, a row of whole numbers for each point, each less the row before.
// round: it ends where it began, and one is always on it, going round. walks: on foot, over the ground. coat: a skin other
// than its kind's. large: how many times its kind's size. veil: what stands before it where it is further north than at (yards on
// the grid): its picture, clear where that is, lies on a box of the map (left, top, wide, high, in units).
export type Veil = { name: string; box: [number, number, number, number]; at: number };
export type PathFile = { id: number; kind: Kind; seconds: number; round?: boolean; walks?: boolean; coat?: string; large?: number; veil?: Veil; at: number[] }[];
export type Path = { id: number; kind: Kind; seconds: number; long: number; n: number; at: Float32Array; round: boolean; walks: boolean; coat: string; large: number; veil: Veil | null; box: [number, number, number, number]; mouths: number[] };
type Shape = { points: number; flap: number; glide: number; seconds: [number, number]; size: number; wide: number; triangles: number; stride?: number };      // stride: yards one on foot goes in a round of its steps

export function readPaths(file: PathFile): Path[] {
  return file.map(({ id, kind, seconds, round = false, walks = false, coat = kind, large = 1, veil = null, at: steps }) => {
    const n = steps.length / 5, at = new Float32Array(steps.length), row = [0, 0, 0, 0, 0], box: Path["box"] = [Infinity, Infinity, -Infinity, -Infinity];
    for (let i = 0; i < n; i++) {
      for (let k = 0; k < 5; k++) at[i * 5 + k] = (row[k]! += steps[i * 5 + k]!) / (k < 4 ? 2 : 1);
      const x = at[i * 5]! / YARD, y = place(at[i * 5 + 1]!, at[i * 5 + 2]!);
      box[0] = Math.min(box[0], x);
      box[1] = Math.min(box[1], y);
      box[2] = Math.max(box[2], x);
      box[3] = Math.max(box[3], y);
    }
    let long = seconds * SPEED;
    if (round) for (let i = 1, far = 0; i < n; i++) long = far += Math.hypot(...[0, 1, 2].map((k) => at[i * 5 + k]! - at[i * 5 - 5 + k]!));
    // where it comes out into the open, and goes in at its end: Stormwind's arches, Ironforge's gate
    const mouths: number[] = [];
    if (!round) for (const [from, step] of [[0, 1], [n - 1, -1]] as const) {
      let i = from;
      while (i >= 0 && i < n && at[i * 5 + 4] === 0) i += step;
      if (i !== from && i >= 0 && i < n) mouths.push(((i - step / 2) / (n - 1)) * long);
    }
    return { id, kind, seconds, round, walks, coat, large, veil, long, n, at, box, mouths };
  });
}
// How far down the picture a place on the ground plan and at a height lies, in units.
const place = (south: number, up: number) => (south * COS - up * SIN) / YARD;

// How far along a flight one is, in yards, and how much of it is there (it comes and goes at the ends), so many seconds after it left.
export function flown(p: Path, seconds: number): { far: number; there: number } {
  if (p.round) return { far: ((seconds % p.seconds) / p.seconds) * p.long, there: 1 };
  const left = p.seconds + HASTE - seconds, up = (s: number) => (s * s) / (2 * HASTE);       // (what one loses in getting up to speed)
  return { far: seconds < HASTE ? up(seconds) * SPEED : left < HASTE ? p.long - up(left) * SPEED : (seconds - HASTE / 2) * SPEED, there: Math.max(0, Math.min(1, seconds / COMES, left / COMES)) };
}

// All the flights of a continent one after another, each from where the last came down if any goes on from there. Its flyers
// are spread evenly over that and go through it at one pace, so there are always as many, and one that lands flies on.
export type Rota = { flights: Path[]; starts: number[]; whole: number };
export function rotas(paths: Path[]): Rota[] {
  const sides: Path[][] = [[], []];
  for (const p of paths) if (!p.round) sides[p.at[0]! < BETWEEN * 512 * YARD ? 0 : 1]!.push(p);
  return sides.filter((side) => side.length > 0).map((side) => {
    const left = new Set(side), flights: Path[] = [], starts: number[] = [];
    let whole = 0, last: Path | null = null;
    while (left.size > 0) {
      const end = last && [last.at[last.n * 5 - 5]!, last.at[last.n * 5 - 4]!], home = last && [last.at[0]!, last.at[1]!];
      const close = (p: Path, i: number, to: number[]) => Math.hypot(p.at[i * 5]! - to[0]!, p.at[i * 5 + 1]! - to[1]!) < 80;
      // (not straight back, if there is anywhere else to go)
      const on = end ? [...left].filter((p) => p.kind === last!.kind && close(p, 0, end)) : [], away = on.filter((p) => !close(p, p.n - 1, home!));
      const from = away.length > 0 ? away : on.length > 0 ? on : [...left], next: Path = from[(flights.length * 7) % from.length]!;
      left.delete(next);
      flights.push(next);
      starts.push(whole);
      whole += next.seconds + HASTE + RESTS;
      last = next;
    }
    return { flights, starts, whole };
  });
}
// Who is in the air just now: on which path, how far along, and which of them all it is.
export function aloft({ flights, starts, whole }: Rota, seconds: number): { p: Path; far: number; there: number; nth: number }[] {
  return Array.from({ length: ALOFT }, (_, nth) => {
    const at = (seconds + (nth * whole) / ALOFT) % whole;
    let low = 0, high = flights.length - 1;
    while (low < high) {
      const middle = Math.ceil((low + high) / 2);
      if (starts[middle]! <= at) low = middle;
      else high = middle - 1;
    }
    return { p: flights[low]!, ...flown(flights[low]!, at - starts[low]!), nth };
  }).filter((one) => one.there > 0);
}
// How much of one can be seen there: it goes behind a roof or into a hill little by little, but in at a mouth at once, or it
// would be seen on the wall over it.
export function clear(p: Path, far: number): number {
  const mouth = p.mouths.find((m) => Math.abs(far - m) < HIDES * 2);
  if (mouth !== undefined) return smooth(-3, 5, mouth < p.long / 2 ? far - mouth : mouth - far);
  return (spot(p, far - HIDES)[4] + spot(p, far)[4] + spot(p, far + HIDES)[4]) / 3;
}
// How near one is to the size it goes through a mouth at: 1 in the mouth it goes through, 0 well off it.
export const trueness = (p: Path, far: number) => 1 - smooth(0, 1, Math.min(MOUTH, ...p.mouths.map((m) => Math.abs(far - m))) / MOUTH);

// A path's place that far along, on a curve through its points.
export function spot(p: Path, far: number): [number, number, number, number, number] {
  if (p.round) far = ((far % p.long) + p.long) % p.long;
  const at = Math.min(Math.max(far / p.long, 0), 1) * (p.n - 1), i = Math.min(Math.floor(at), p.n - 2), t = at - i, out = [0, 0, 0, 0, 0] as [number, number, number, number, number];
  for (let k = 0; k < 5; k++) {
    const v = (j: number) => p.at[(p.round ? (i + j + p.n - 1) % (p.n - 1) : Math.min(Math.max(i + j, 0), p.n - 1)) * 5 + k]!, a = v(-1), b = v(0), c = v(1), d = v(2);
    out[k] = k > 2 ? b + (c - b) * t : 0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t);
  }
  return out;
}
const round = (a: number) => a - 2 * Math.PI * Math.round(a / (2 * Math.PI));

// How one lies in the air there: which way it faces (from east round to the north), how far its nose is up, and how it leans into a turn.
export function poise(p: Path, far: number): { yaw: number; pitch: number; roll: number; climb: number } {
  const on = (a: number, b: number) => {
    const from = spot(p, a), to = spot(p, b);
    return [to[0] - from[0], from[1] - to[1], to[2] - from[2]] as const;
  };
  const near = p.round ? far : Math.min(Math.max(far, 22), p.long - 22), [e, n, u] = on(near - 22, near + 22), was = on(near - 60, near - 8), next = on(near + 8, near + 60);
  const turn = p.round || (near > 60 && near < p.long - 60) ? round(Math.atan2(next[1], next[0]) - Math.atan2(was[1], was[0])) : 0, climb = u / Math.max(Math.hypot(e, n), 1);
  // (on foot it neither leans nor noses up, but for the slope)
  if (p.walks) return { yaw: Math.atan2(n, e), pitch: Math.max(-0.3, Math.min(0.3, Math.atan(climb) * 0.6)), roll: 0, climb: 0 };
  // (it leans the way it turns: to the left its left wing goes down)
  return { yaw: Math.atan2(n, e), pitch: Math.max(-0.7, Math.min(0.6, Math.atan(climb) * 0.8)), roll: Math.max(-0.75, Math.min(0.75, turn * 0.9)), climb };
}

// The pixels of the page its wings are wide: more than their true size, which close by would be a few dozen and from any further off a speck.
// Through a gate or an arch it goes near that, though, or it would cover the wall round it.
// What walks is part of the land: one size on it however close the map is (Jordan's wish), so many times its own.
const ROAMS = 3.2;
export function widthAt(per: number, wide: number, trueness = 0, walks = false) {
  if (walks) return (wide * ROAMS) / YARD / per;
  const own = wide / YARD / per, large = Math.max(own, (wide > 20 ? 105 : 58) * per ** -0.4);         // (a dragon is still one next to a gryphon)
  return large * Math.min(1, (own * FITS) / large) ** trueness;
}

const HEAD = "#version 300 es\nprecision highp float;\nprecision highp isampler2D;\n";
const VERTEX = `${HEAD}uniform isampler2D places, faces; layout(location=0) in vec2 skin;
  uniform vec4 frames;      // the two pictures of its flapping it is between, and the two of its gliding
  uniform vec3 parts;       // how far it is from the first to the second of each, and how much it glides
  uniform mat3 way; uniform float size, scale; uniform vec4 at; uniform vec2 page; uniform vec4 shade; uniform float depth;
  out vec2 uv; out vec3 face;
  vec3 of(isampler2D s, float whole){ int i = gl_VertexID; vec3 a = vec3(texelFetch(s, ivec2(i, int(frames.x)), 0).xyz), b = vec3(texelFetch(s, ivec2(i, int(frames.y)), 0).xyz),
    c = vec3(texelFetch(s, ivec2(i, int(frames.z)), 0).xyz), d = vec3(texelFetch(s, ivec2(i, int(frames.w)), 0).xyz); return mix(mix(a, b, parts.x), mix(c, d, parts.y), parts.z) / whole; }
  void main(){
    vec3 p = way * of(places, 32767.) * size; face = way * of(faces, 127.); uv = skin;
    vec2 q; float z;
    if (shade.w > 0.) {                        // its shadow: laid flat on the ground, along the light
      vec2 g = p.xy + shade.xy * p.z; q = vec2(g.x, -g.y * ${COS.toFixed(6)}); z = 0.;
    } else { q = vec2(p.x, -(p.y * ${COS.toFixed(6)} + p.z * ${SIN.toFixed(6)})); z = (p.z * ${COS.toFixed(6)} - p.y * ${SIN.toFixed(6)}) / 40.; }
    q = at.xy + q * scale; gl_Position = vec4(q.x / page.x * 2. - 1., 1. - q.y / page.y * 2., depth - z * .02, 1.);
  }`;
const FRAGMENT = `${HEAD}uniform sampler2D coat, veil; uniform vec4 shade, before; uniform vec2 page; uniform float there, veils; in vec2 uv; in vec3 face; out vec4 colour;
  void main(){
    float seen = there;
    if (veils > 0.) {                          // behind something: not where that is
      vec2 v = (vec2(gl_FragCoord.x, page.y - gl_FragCoord.y) - before.xy) / before.zw;
      if (v == clamp(v, 0., 1.)) seen *= mix(1., texture(veil, v).a, veils);
      if (seen < .01) discard;
    }
    if (shade.w > 0.) { colour = vec4(0., 0., 0., shade.w * seen); return; }
    float lit = max(0., dot(normalize(face), vec3(${SUN.map((v) => v.toFixed(3)).join(",")})));
    vec4 t = texture(coat, uv); if (t.a < .4) discard; vec3 c = t.rgb * (vec3(.66, .69, .76) + vec3(.8, .73, .6) * lit); colour = vec4(min(c, 1.) * seen, seen);
  }`;

type Creature = { shape: Shape; vertices: WebGLVertexArrayObject; places: WebGLTexture; faces: WebGLTexture; coat: WebGLTexture };

export function createFlyers(folder: string, again: () => void) {
  const canvas = document.createElement("canvas"), still = matchMedia("(prefers-reduced-motion: reduce)");
  let gl: WebGL2RenderingContext | null = null, program: WebGLProgram | null = null, rounds: Path[] = [], fly: Rota[] = [], asked = false;
  const creatures = new Map<string, Creature | null>(), names = new Map<string, WebGLUniformLocation | null>();
  // How far through its steps each on foot is. They go by the ground it covers, however large it is drawn, or its feet would slide.
  const steps = new Map<number, { at: number; when: number }>();
  function stepping(p: Path, time: number, stride: number): number {
    const was = steps.get(p.id), at = ((was?.at ?? 0) + (was ? Math.min(Math.max(time - was.when, 0), 1) * (p.long / p.seconds / stride) : 0)) % 1;
    steps.set(p.id, { at, when: time });
    return at;
  }
  const opened = Date.now() / 1000, now = () => (still.matches ? opened : Date.now() / 1000) % 1000000;
  const strength = (per: number) => Math.min(1, Math.max(0, (SHOWS[1]! - per) / (SHOWS[1]! - SHOWS[0]!)));

  function begin(): boolean {
    gl = canvas.getContext("webgl2", { alpha: true, premultipliedAlpha: true, antialias: true, depth: true });
    if (!gl) return false;
    const made = gl.createProgram();
    for (const [type, text] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]] as const) {
      const shader = gl.createShader(type)!;
      gl.shaderSource(shader, text);
      gl.compileShader(shader);
      gl.attachShader(made, shader);
    }
    gl.linkProgram(made);
    if (!gl.getProgramParameter(made, gl.LINK_STATUS)) {
      console.warn("The flyers could not be built:", gl.getProgramInfoLog(made), ...(gl.getAttachedShaders(made) ?? []).map((s) => gl!.getShaderInfoLog(s)));
      return false;
    }
    program = made;
    return true;
  }
  const u = (name: string) => {
    if (!names.has(name)) names.set(name, gl!.getUniformLocation(program!, name));
    return names.get(name)!;
  };
  // Asked for once the map is close enough for them.
  function ready(): boolean {
    if (!asked) {
      asked = true;
      if (begin()) for (const name of ["paths.json", "rounds.json?nefarian"]) void fetch(`${folder}/flyers/${name}`).then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status))))).then((file: PathFile) => {
        const paths = readPaths(file);
        rounds = [...rounds, ...paths.filter((p) => p.round)];
        fly = [...fly, ...rotas(paths)];
        again();
      }).catch((e) => console.warn("The flight paths did not load:", e));
    }
    return rounds.length + fly.length > 0;
  }
  // A creature, once one of its kind is in view; null until it is here.
  function creature(kind: Kind, coat: string): Creature | null {
    if (!creatures.has(coat)) {
      creatures.set(coat, null);
      load(kind, coat).then((c) => {
        creatures.set(coat, c);
        again();
      }).catch((e) => console.warn(`The ${coat} did not load:`, e));
    }
    return creatures.get(coat) ?? null;
  }
  // A veil's picture, once one is behind it; null until it is here.
  const veils = new Map<string, WebGLTexture | null>();
  function veil(name: string): WebGLTexture | null {
    if (!veils.has(name)) {
      veils.set(name, null);
      void fetch(`${folder}/flyers/veil_${name}.webp`).then((r) => (r.ok ? r.blob() : Promise.reject(new Error(String(r.status))))).then((b) => createImageBitmap(b, { premultiplyAlpha: "none" })).then((image) => {
        const g = gl!, texture = g.createTexture();
        g.bindTexture(g.TEXTURE_2D, texture);
        for (const [k, v] of [[g.TEXTURE_MIN_FILTER, g.LINEAR], [g.TEXTURE_MAG_FILTER, g.LINEAR], [g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE], [g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE]] as const) g.texParameteri(g.TEXTURE_2D, k, v);
        g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, g.RGBA, g.UNSIGNED_BYTE, image);
        veils.set(name, texture);
        again();
      }).catch((e) => console.warn(`What hides one behind the ${name} did not load:`, e));
    }
    return veils.get(name) ?? null;
  }
  async function load(kind: Kind, skinned: string): Promise<Creature> {
    const get = async (file: string) => {
      const r = await fetch(`${folder}/flyers/${file}`);
      if (!r.ok) throw new Error(String(r.status));
      return r;
    };
    const [data, image] = await Promise.all([get(`${kind}.bin`).then((r) => new Response(r.body!.pipeThrough(new DecompressionStream("gzip"))).arrayBuffer()), get(`${skinned}.webp`).then((r) => r.blob()).then((b) => createImageBitmap(b, { colorSpaceConversion: "none", premultiplyAlpha: "none" }))]);
    const g = gl!, long = new DataView(data).getUint32(0, true), shape = JSON.parse(new TextDecoder().decode(new Uint8Array(data, 4, long))) as Shape;
    const all = shape.points * (shape.flap + shape.glide) * 3;
    let from = 4 + long;
    const part = (bytes: number) => data.slice(from, (from += bytes));
    const places = new Int16Array(part(all * 2)), faces = new Int8Array(part(all)), skin = new Uint16Array(part(shape.points * 4)), corners = new Uint16Array(part(shape.triangles * 6));
    const plain = (texture: WebGLTexture, filter: number) => {
      g.bindTexture(g.TEXTURE_2D, texture);
      for (const [k, v] of [[g.TEXTURE_MIN_FILTER, filter], [g.TEXTURE_MAG_FILTER, filter === g.NEAREST ? filter : g.LINEAR], [g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE], [g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE]] as const) g.texParameteri(g.TEXTURE_2D, k, v);
    };
    const numbers = (values: Int16Array | Int8Array, inner: number, type: number) => {
      const texture = g.createTexture();
      plain(texture, g.NEAREST);
      g.pixelStorei(g.UNPACK_ALIGNMENT, 1);
      g.texImage2D(g.TEXTURE_2D, 0, inner, shape.points, shape.flap + shape.glide, 0, g.RGB_INTEGER, type, values);
      g.pixelStorei(g.UNPACK_ALIGNMENT, 4);
      return texture;
    };
    const coat = g.createTexture();
    plain(coat, g.LINEAR_MIPMAP_LINEAR);
    g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, g.RGBA, g.UNSIGNED_BYTE, image);
    g.generateMipmap(g.TEXTURE_2D);
    const vertices = g.createVertexArray();
    g.bindVertexArray(vertices);
    g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer());
    g.bufferData(g.ARRAY_BUFFER, skin, g.STATIC_DRAW);
    g.enableVertexAttribArray(0);
    g.vertexAttribPointer(0, 2, g.UNSIGNED_SHORT, true, 0, 0);
    g.bindBuffer(g.ELEMENT_ARRAY_BUFFER, g.createBuffer());
    g.bufferData(g.ELEMENT_ARRAY_BUFFER, corners, g.STATIC_DRAW);
    g.bindVertexArray(null);
    return { shape, vertices, places: numbers(places, g.RGB16I, g.SHORT), faces: numbers(faces, g.RGB8I, g.BYTE), coat };
  }

  return {
    canvas,
    // Those in the view whose left top corner is at x0, y0, with k of the canvas's pixels a unit and dpr one of the page's.
    // open: what is open just now, and how far. False when there are none, and nothing was drawn.
    draw(w: number, h: number, x0: number, y0: number, k: number, dpr: number, open: { name: string; x: number; y: number; w: number; h: number; open: number }[]): boolean {
      const per = dpr / k, shown = strength(per);
      if (shown === 0 || !ready()) return false;
      const time = now(), room = 200 / k, x1 = x0 + w / k, y1 = y0 + h / k, seen = [];
      for (const is of [...rounds.map((p) => ({ p, ...flown(p, time), nth: 0 })), ...fly.flatMap((one) => aloft(one, time))]) {
        const { p } = is;
        if (p.box[0] > x1 + room || p.box[2] < x0 - room || p.box[1] > y1 + room || p.box[3] < y0 - room) continue;
        const [east, south, up, ground] = spot(p, is.far), x = east / YARD, y = place(south, up);
        if (x < x0 - room || x > x1 + room || y < y0 - room || y > y1 + room) continue;
        if (hush.hidden(x / 512, place(south, ground) / 512)) continue;      // (none over land not yet found: it is still)
        const pit = open.find((c) => PITS.includes(c.name) && x > c.x && x < c.x + c.w && y > c.y && y < c.y + c.h)?.open ?? 0;
        const free = clear(p, is.far), there = shown * is.there * Math.max(free, pit);
        if (there < 0.01) continue;
        // (nothing hides it once what stands there is open)
        const behind = p.veil && south < p.veil.at ? 1 - (open.find((c) => c.name === p.veil!.name)?.open ?? 0) : 0;
        if (behind > 0 && !veil(p.veil!.name)) continue;
        const one = creature(p.kind, p.coat);
        if (one) seen.push({ p, one, far: is.far, own: p.id + is.nth * 7.3, x: (x - x0) * k, y: (y - y0) * k, high: Math.max(0, up - ground), there, behind });
      }
      if (seen.length === 0) return false;
      const g = gl!;
      if (canvas.width !== w || canvas.height !== h) Object.assign(canvas, { width: w, height: h });
      g.viewport(0, 0, w, h);
      g.clearColor(0, 0, 0, 0);
      g.clear(g.COLOR_BUFFER_BIT | g.DEPTH_BUFFER_BIT);
      g.useProgram(program);
      g.enable(g.DEPTH_TEST);
      g.depthFunc(g.LESS);
      g.enable(g.BLEND);
      g.blendFunc(g.ONE, g.ONE_MINUS_SRC_ALPHA);
      g.uniform2f(u("page"), w, h);
      ["places", "faces", "coat", "veil"].forEach((name, i) => g.uniform1i(u(name), i));
      const cast = [-SUN[0]! / SUN[2]!, -SUN[1]! / SUN[2]!] as const, yard = k / YARD;           // (pixels a yard on the map)
      seen.sort((a, b) => a.y - b.y);
      const paces = seen.map(({ p, one: { shape } }) => (shape.stride ? stepping(p, time, (shape.stride * widthAt(per, shape.wide, 0, p.walks) * p.large * per * YARD) / shape.wide) : 0));
      for (const shadow of [true, false]) seen.forEach(({ p, one, far, own, x, y, high, there, behind }, i) => {
        const { shape } = one, is = poise(p, far), wide = widthAt(per, shape.wide, trueness(p, far), p.walks) * p.large * dpr, beat = time + own * 0.37;
        // It beats its wings to climb, and by turns on the level; going down it glides.
        const calm = Math.sin(time * 0.45 + own * 1.7) * 0.5 + 0.5, glides = p.walks ? 0 : smooth(0.35, 0.65, calm * 0.75 - is.climb * 2.2) * (p.round ? 1 : Math.min(1, far / 120));
        const flap = shape.stride ? paces[i]! : (beat / shape.seconds[0]) % 1, glide = (beat / shape.seconds[1]) % 1, a = flap * shape.flap, b = glide * shape.glide;
        g.uniform4f(u("frames"), Math.floor(a) % shape.flap, (Math.floor(a) + 1) % shape.flap, shape.flap + (Math.floor(b) % shape.glide), shape.flap + ((Math.floor(b) + 1) % shape.glide));
        g.uniform3f(u("parts"), a % 1, b % 1, glides);
        g.uniformMatrix3fv(u("way"), false, turned(is.yaw, is.pitch, is.roll));
        g.uniform1f(u("size"), shape.size);
        g.uniform1f(u("scale"), wide / shape.wide);
        g.uniform1f(u("there"), there);
        g.uniform1f(u("veils"), behind);
        if (behind > 0) {
          const [left, top, across, down] = p.veil!.box;
          g.uniform4f(u("before"), (left - x0) * k, (top - y0) * k, across * k, down * k);
          g.activeTexture(g.TEXTURE3);
          g.bindTexture(g.TEXTURE_2D, veil(p.veil!.name));
        }
        g.uniform1f(u("depth"), shadow ? 0.9 : 0.5 - i * 0.002);
        // (its shadow lies where it falls on the map, however large it is drawn; the higher, the fainter)
        if (shadow) {
          g.uniform4f(u("at"), x + cast[0] * high * yard, y + (high * SIN - cast[1] * high * COS) * yard, 0, 0);
          g.uniform4f(u("shade"), cast[0], cast[1], 0, 0.34 * Math.exp(-high / (150 + shape.wide * 2.5)));
        } else {
          g.uniform4f(u("at"), x, y, 0, 0);
          g.uniform4f(u("shade"), 0, 0, 0, 0);
        }
        [one.places, one.faces, one.coat].forEach((texture, n) => {
          g.activeTexture(g.TEXTURE0 + n);
          g.bindTexture(g.TEXTURE_2D, texture);
        });
        g.bindVertexArray(one.vertices);
        g.drawElements(g.TRIANGLES, shape.triangles * 3, g.UNSIGNED_SHORT, 0);
      });
      g.bindVertexArray(null);
      return true;
    },
  };
}
export type Flyers = ReturnType<typeof createFlyers>;

const smooth = (a: number, b: number, v: number) => {
  const t = Math.min(1, Math.max(0, (v - a) / (b - a)));
  return t * t * (3 - 2 * t);
};
// A creature of the game's looks along x, with y to its left and z up: leaned, its nose raised, and turned, a column at a time.
export function turned(yaw: number, pitch: number, roll: number): Float32Array {
  const [a, b, c, d, e, f] = [Math.cos(yaw), Math.sin(yaw), Math.cos(pitch), Math.sin(pitch), Math.cos(roll), Math.sin(roll)];
  // Rz(yaw) Ry(-pitch) Rx(-roll): its left wing down as it turns to the left
  return new Float32Array([a * c, b * c, d, a * d * f - b * e, b * d * f + a * e, -c * f, -a * d * e - b * f, a * f - b * d * e, c * e]);
}
