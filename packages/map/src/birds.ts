// The birds: the game's own gulls and crows where the game has them, each on the round its own model flies; gulls of ours over Stormwind's
// harbour, and a loose flock of them that goes round the city. A life that is there but no crowd: only some of the game's are kept, and
// they are larger than life, or nobody would see them. The graphics card
// draws them, all of a kind at once: on a plain canvas a view full of them held up every frame. Without WebGL 2 there are none.
// The file (relief-live/birds/birds.json) is scripts/relief/birds.py's.
const YARD = 512 / (1600 / 3);          // units of the picture a yard
const COS = Math.cos((35 * Math.PI) / 180), SIN = Math.sin((35 * Math.PI) / 180);
const COMES = 0.22, FULL = 0.42;        // pixels of the page a unit, from which on they show, and are all there
const MOST = 140;                       // drawn at once
const RISES = 1.8;                      // how many times as far up and down its round takes one
const ROUND = 60;                       // yards one gets from where it is placed, at the most
const SUN = [-0.375, 0.375, 0.848] as const;        // where the light on them is from: east, north, up (the relief's own)
const PALE = [1.32, 0.8];               // how light the gull's and the crow's colours are drawn
const FLOCK = { birds: 13, x: 38650, y: 16690, wide: 330, high: 190, seconds: 95, up: 34 };          // its round over Stormwind, and yards over the ground
const BEATS = [0.06, 1.2] as const;     // the stretch of the gull's round in which it beats its wings: from where, and how many seconds

type KindFile = { seconds: number; frames: number; points: number; tri: number[]; col: [number, number, number][]; mid: number[]; at: string; wide: number };
export type BirdKind = Omit<KindFile, "at"> & { at: Int16Array };
// wide: how many times its model's round, up: yards over it, pace: how fast it flies (all three only of ours).
export type Bird = [kind: number, x: number, y: number, turn: number, wide?: number, up?: number, pace?: number];
export type BirdFile = { kinds: KindFile[]; birds: Bird[] };

const hash = (i: number) => {
  const v = Math.sin(i * 127.1 + 11.7) * 43758.5453;
  return v - Math.floor(v);
};

export function readKind(file: KindFile): BirdKind {
  const bytes = Uint8Array.from(atob(file.at), (c) => c.charCodeAt(0));
  return { ...file, at: new Int16Array(bytes.buffer) };
}
// The two frames a moment of a kind's round lies between, and how far it is from the first to the second. at: rounds.
function between({ frames }: BirdKind, at: number): [number, number, number] {
  const f = (at - Math.floor(at)) * frames, a = Math.floor(f) % frames;
  return [a, (a + 1) % frames, f - Math.floor(f)];
}
// Where on its round it is then: yards off its place, the model's own way.
export function middle(kind: BirdKind, at: number): [number, number, number] {
  const [a, b, t] = between(kind, at), v = (j: number) => (kind.mid[a * 3 + j]! * (1 - t) + kind.mid[b * 3 + j]! * t) / 50;
  return [v(0), v(1), v(2)];
}
// Where one of the birds is on the picture so many seconds on, and how high over that, in yards.
export function flying([, x, y, turn, wide = 1, up = 0]: Bird, kind: BirdKind, at: number): { x: number; y: number; up: number } {
  const [a, b, c] = middle(kind, at), cos = Math.cos(turn), sin = Math.sin(turn);
  return { x: x - (a * cos - b * sin) * wide * YARD, y: y + (a * sin + b * cos) * wide * COS * YARD, up: c * RISES + up };
}
// And one of the flock: each a little behind the one before, to its left or right.
export function flocking(second: number, i: number): { x: number; y: number; to: number } {
  const row = Math.ceil(i / 2), side = i % 2 ? 1 : -1, t = second - row * 0.55 - hash(i + 3) * 0.5;
  const at = (t: number) => {
    const w = (t / FLOCK.seconds) * 2 * Math.PI;
    return [FLOCK.x + Math.cos(w) * FLOCK.wide + Math.sin(w * 3) * 40, FLOCK.y + Math.sin(w) * FLOCK.high + Math.cos(w * 2) * 30] as const;
  };
  const [x, y] = at(t), [x2, y2] = at(t + 0.4), dx = x2 - x, dy = (y2 - y) / COS, long = Math.hypot(dx, dy);
  const off = side * (row * 9 + hash(i) * 7) + Math.sin(second * 0.7 + i * 2) * 3;
  return { x: x - (dy / long) * off, y: y + (dx / long) * off * COS, to: Math.atan2(dy, dx) };
}
// The pixels of the page one's wings are wide, at so many a unit.
export const wingspan = (k: number) => 5 + 6 * Math.min(k, 2.6);

const HEAD = "#version 300 es\nprecision highp float;\nprecision highp isampler2D;\n";
const PAGE = "gl_Position = vec4(q.x / page.x * 2. - 1., 1. - q.y / page.y * 2.";
// place: where its middle is on the canvas, how it is turned, and the pixels a yard of its model's; when: the frames it is between, how far, and which of them all it is
const VERTEX = `${HEAD}uniform isampler2D places; uniform vec2 page; uniform float pale;
  layout(location=0) in uvec4 corner; layout(location=1) in vec3 col; layout(location=2) in vec4 place; layout(location=3) in vec4 when; flat out vec3 colour;
  vec3 point(uint i){ vec3 p = mix(vec3(texelFetch(places, ivec2(i, int(when.x)), 0).xyz), vec3(texelFetch(places, ivec2(i, int(when.y)), 0).xyz), when.z) / 4000.;
    float c = cos(place.z), s = sin(place.z); return vec3(-(p.x * c - p.y * s), -(p.x * s + p.y * c), p.z); }       // east, north, up
  vec2 seen(vec3 p){ return vec2(p.x, -(p.y * ${COS.toFixed(6)} + p.z * ${SIN.toFixed(6)})) * place.w; }
  void main(){
    vec3 a = point(corner.x), b = point(corner.y), c = point(corner.z), own = corner.w == 0u ? a : corner.w == 1u ? b : c, face = cross(b - a, c - a);
    if (face.z < 0.) face = -face;             // (a wing has two sides, and it is the upper one that is seen)
    colour = min(col * pale * (.62 + .5 * max(0., dot(face / max(length(face), 1e-6), vec3(${SUN.join(", ")})))), 1.);
    vec2 q = seen(own), out_ = q - seen((a + b + c) / 3.); q += place.xy + out_ / max(length(out_), .01) * .55;          // (a little over its edges, or the ground shows between them)
    ${PAGE}, .9 - when.w * .01 - (own.z * ${COS.toFixed(6)} - own.y * ${SIN.toFixed(6)}) * .002, 1.);
  }`;
const FRAGMENT = `${HEAD}uniform float there; flat in vec3 colour; out vec4 o; void main(){ o = vec4(colour * there, there); }`;
// Their shadows: a soft spot on the ground. place: its middle, half its width, and how dark it is
const SPOT = `${HEAD}uniform vec2 page; layout(location=2) in vec4 place; out vec2 at; out float dark;
  void main(){ at = vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2. - 1.; dark = place.w; vec2 q = place.xy + at * place.z * vec2(1., .5); ${PAGE}, .95, 1.); }`;
const SHADE = `${HEAD}uniform float there; in vec2 at; in float dark; out vec4 o;
  void main(){ float a = dark * there * (1. - smoothstep(.7, 1., length(at))); o = vec4(vec3(.04, .055, .08) * a, a); }`;
const NUMBERS = 8;                      // an instance's

type Drawn = { places: WebGLTexture; vertices: WebGLVertexArrayObject; corners: number };

export function createBirds(folder: string, again: () => void) {
  const canvas = document.createElement("canvas"), still = matchMedia("(prefers-reduced-motion: reduce)");
  let kinds: BirdKind[] = [], drawn: Drawn[] = [], birds: Bird[] = [], asked = false;
  let gl: WebGL2RenderingContext | null = null, bird: Program | null = null, spot: Program | null = null, spots: WebGLVertexArrayObject | null = null, each: WebGLBuffer | null = null;
  const opened = performance.now() / 1000, numbers = new Float32Array((MOST + FLOCK.birds) * NUMBERS);

  type Program = { program: WebGLProgram; u: (name: string) => WebGLUniformLocation | null };
  function built(g: WebGL2RenderingContext, vertex: string, fragment: string): Program | null {
    const program = g.createProgram();
    for (const [type, text] of [[g.VERTEX_SHADER, vertex], [g.FRAGMENT_SHADER, fragment]] as const) {
      const shader = g.createShader(type)!;
      g.shaderSource(shader, text);
      g.compileShader(shader);
      g.attachShader(program, shader);
    }
    g.linkProgram(program);
    if (!g.getProgramParameter(program, g.LINK_STATUS)) {
      console.warn("The birds could not be built:", g.getProgramInfoLog(program), ...(g.getAttachedShaders(program) ?? []).map((s) => g.getShaderInfoLog(s)));
      return null;
    }
    const names = new Map<string, WebGLUniformLocation | null>();
    return { program, u: (name) => names.get(name) ?? (names.set(name, g.getUniformLocation(program, name)), names.get(name)!) };
  }
  // What is one's own, eight numbers of the buffer they share: where it is, and when.
  function instances(g: WebGL2RenderingContext) {
    g.bindBuffer(g.ARRAY_BUFFER, each);
    for (const i of [2, 3]) {
      g.enableVertexAttribArray(i);
      g.vertexAttribPointer(i, 4, g.FLOAT, false, NUMBERS * 4, (i - 2) * 16);
      g.vertexAttribDivisor(i, 1);
    }
  }
  function begin(): boolean {
    const g = (gl = canvas.getContext("webgl2", { alpha: true, premultipliedAlpha: true, antialias: true, depth: true }));
    if (!g) return false;
    bird = built(g, VERTEX, FRAGMENT);
    spot = built(g, SPOT, SHADE);
    each = g.createBuffer();
    g.bindBuffer(g.ARRAY_BUFFER, each);
    g.bufferData(g.ARRAY_BUFFER, numbers.byteLength, g.DYNAMIC_DRAW);
    spots = g.createVertexArray();
    g.bindVertexArray(spots);
    instances(g);
    g.bindVertexArray(null);
    return Boolean(bird && spot);
  }
  function made(g: WebGL2RenderingContext, { points, frames, at, tri, col }: BirdKind): Drawn {
    const places = g.createTexture();
    g.bindTexture(g.TEXTURE_2D, places);
    for (const [k, v] of [[g.TEXTURE_MIN_FILTER, g.NEAREST], [g.TEXTURE_MAG_FILTER, g.NEAREST], [g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE], [g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE]] as const) g.texParameteri(g.TEXTURE_2D, k, v);
    g.pixelStorei(g.UNPACK_ALIGNMENT, 1);
    g.texImage2D(g.TEXTURE_2D, 0, g.RGB16I, points, frames, 0, g.RGB_INTEGER, g.SHORT, at);
    g.pixelStorei(g.UNPACK_ALIGNMENT, 4);
    const vertices = g.createVertexArray(), three = [0, 1, 2];
    g.bindVertexArray(vertices);
    const buffer = (i: number, values: Uint8Array) => {
      g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer());
      g.bufferData(g.ARRAY_BUFFER, values, g.STATIC_DRAW);
      g.enableVertexAttribArray(i);
    };
    // (each corner knows its whole triangle, for the way that faces)
    buffer(0, new Uint8Array(col.flatMap((_, i) => three.flatMap((n) => [...tri.slice(i * 3, i * 3 + 3), n]))));
    g.vertexAttribIPointer(0, 4, g.UNSIGNED_BYTE, 0, 0);
    buffer(1, new Uint8Array(col.flatMap((c) => three.flatMap(() => c))));
    g.vertexAttribPointer(1, 3, g.UNSIGNED_BYTE, true, 0, 0);
    instances(g);
    g.bindVertexArray(null);
    return { places, vertices, corners: tri.length };
  }

  // Asked for once the map is close enough for them.
  function ready(): boolean {
    if (!asked) {
      asked = true;
      if (begin()) void fetch(`${folder}/birds/birds.json`).then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status))))).then((all: BirdFile) => {
        kinds = all.kinds.map(readKind);
        drawn = kinds.map((kind) => made(gl!, kind));
        birds = all.birds;
        again();
      }).catch((e) => console.warn("The birds did not load:", e));
    }
    return birds.length > 0;
  }

  return {
    canvas,
    // As the lifts are drawn (lifts.ts). False when there are none in it, and nothing was drawn.
    draw(w: number, h: number, x0: number, y0: number, k: number, dpr: number): boolean {
      const there = Math.min(1, (k / dpr - COMES) / (FULL - COMES));
      if (there <= 0 || !ready()) return false;
      const now = still.matches ? opened : performance.now() / 1000, span = wingspan(k / dpr) * dpr, yard = YARD * k, seen: { kind: number; at: number; u: number; v: number; up: number; turn: number; shade: number; size: number }[] = [];
      for (const one of birds) {
        if (seen.length === MOST) break;
        const [n, x, y, turn, wide = 1, , pace = 1] = one, room = ROUND * YARD * wide + span / k;
        if (x < x0 - room || y < y0 - room || x > x0 + w / k + room || y > y0 + h / k + room) continue;
        const kind = kinds[n]!, at = ((now * pace) / wide + hash(x + y) * 13) / kind.seconds, is = flying(one, kind, at);
        seen.push({ kind: n, at, u: (is.x - x0) * k, v: (is.y - y0) * k, up: is.up, turn, shade: 0.16, size: span / kind.wide });
      }
      for (let i = 0; i < FLOCK.birds; i++) {
        const is = flocking(now, i), u = (is.x - x0) * k, v = (is.y - y0) * k, room = FLOCK.up * yard + span;
        if (u < -room || v < -room || u > w + room || v > h + room) continue;
        // (turned from the way its model flies just then to the way the flock does)
        const kind = kinds[0]!, at = BEATS[0] + ((now * 0.9 + hash(i + 40) * 3) % BEATS[1]) / kind.seconds, [ax, ay] = middle(kind, at), [bx, by] = middle(kind, at + 0.02);
        seen.push({ kind: 0, at, u, v, up: FLOCK.up, turn: Math.PI - Math.atan2(by - ay, bx - ax) - is.to, shade: 0.13, size: (span / kind.wide) * 0.95 });
      }
      if (seen.length === 0) return false;
      const g = gl!;
      if (canvas.width !== w || canvas.height !== h) Object.assign(canvas, { width: w, height: h });
      g.viewport(0, 0, w, h);
      g.clearColor(0, 0, 0, 0);
      g.clear(g.COLOR_BUFFER_BIT | g.DEPTH_BUFFER_BIT);
      g.enable(g.BLEND);
      g.blendFunc(g.ONE, g.ONE_MINUS_SRC_ALPHA);
      const lay = ({ program, u }: Program, vertices: WebGLVertexArrayObject, rows: number[][], draw: (many: number) => void) => {
        if (rows.length === 0) return;
        g.useProgram(program);
        g.uniform2f(u("page"), w, h);
        g.uniform1f(u("there"), there);
        rows.forEach((row, i) => numbers.set(row, i * NUMBERS));
        g.bindBuffer(g.ARRAY_BUFFER, each);
        g.bufferSubData(g.ARRAY_BUFFER, 0, numbers, 0, rows.length * NUMBERS);
        g.bindVertexArray(vertices);
        draw(rows.length);
      };
      g.disable(g.DEPTH_TEST);
      // (where the light throws it, and no further off than it can still be told whose it is)
      const off = (up: number) => Math.min(Math.max(up, 0), 40) * 0.16 * yard;
      lay(spot!, spots!, seen.map(({ u, v, up, shade }) => [u + off(up), v + off(up) / 3, span * 0.32, shade]), (many) => g.drawArraysInstanced(g.TRIANGLE_STRIP, 0, 4, many));
      g.enable(g.DEPTH_TEST);
      kinds.forEach((kind, n) => {
        const { places, vertices, corners } = drawn[n]!;
        lay(bird!, vertices, seen.flatMap((one, i) => (one.kind === n ? [[one.u, one.v - one.up * SIN * yard, one.turn, one.size, ...between(kind, one.at), i]] : [])), (many) => {
          g.uniform1f(bird!.u("pale"), PALE[n]!);
          g.bindTexture(g.TEXTURE_2D, places);
          g.drawArraysInstanced(g.TRIANGLES, 0, corners, many);
        });
      });
      g.bindVertexArray(null);
      return true;
    },
  };
}
