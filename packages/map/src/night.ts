// The light over the relief (living.ts): the sky's colour through the day,
// the moon on the slopes, mist and thin clouds, and by night every lamp,
// torch and campfire the game places, with what they light round them. Two
// canvases, both the graphics card's: shade, which the map is multiplied by,
// and glow, light added over it (flames, sparks, chimney smoke).
// scripts/relief/lights.py makes the files: where the lights are, how the
// ground slopes, and water.py the light lava and fel throw.
import { moonAt } from "./sky";
import { mists } from "./mists";
import { fog, hush, MASK_F, REVEAL } from "./fog";

// What each kind of light gives: its colour, how much it flickers, the size of
// its flame in yards, and how it moves: 0 stands, 1 drifts, 2 flashes, 3 stands and
// only glows, with no flame to be seen.
const KINDS: Record<string, { colour: [number, number, number]; flicker: number; flame: number; moves: number }> = {
  fire: { colour: [1, 0.56, 0.22], flicker: 0.3, flame: 4.5, moves: 0 },
  torch: { colour: [1, 0.6, 0.27], flicker: 0.24, flame: 2.6, moves: 0 },
  lamp: { colour: [1, 0.74, 0.42], flicker: 0.05, flame: 2.4, moves: 0 },
  moon: { colour: [0.66, 0.8, 1], flicker: 0.05, flame: 2.6, moves: 0 },
  blue: { colour: [0.36, 0.62, 1], flicker: 0.16, flame: 2.8, moves: 0 },
  green: { colour: [0.5, 1, 0.32], flicker: 0.2, flame: 2.8, moves: 0 },
  purple: { colour: [0.72, 0.4, 1], flicker: 0.12, flame: 3.2, moves: 0 },
  wisp: { colour: [0.66, 0.92, 1], flicker: 0.2, flame: 1.6, moves: 1 },
  storm: { colour: [0.8, 0.74, 1], flicker: 0, flame: 14, moves: 2 },
  ring: { colour: [0.42, 0.2, 1], flicker: 0.12, flame: 6, moves: 3 },      // the magic in the ground round Dalaran
  glow: { colour: [1, 0.74, 0.42], flicker: 0.08, flame: 2.4, moves: 0 },      // one the game sets down by a thing whose name says nothing
};
const YARDS = 1600 / 3, STRIDE = 10;

// The sky by the hour: the colour flat ground is multiplied by, the share of
// night, and how much of the light comes from one side (the low sun, the moon).
// By day it is the render's own light, untouched.
const HOURS = [
  [0, 0.34, 0.43, 0.68, 1, 0.55], [4.5, 0.34, 0.43, 0.68, 1, 0.55], [6, 0.6, 0.5, 0.58, 0.6, 0.5], [7.25, 1, 0.83, 0.7, 0.12, 0.4], [9.25, 1, 1, 1, 0, 0],
  [16.25, 1, 1, 1, 0, 0], [18.25, 1, 0.82, 0.64, 0.12, 0.4], [19.5, 0.8, 0.55, 0.54, 0.5, 0.5], [20.75, 0.48, 0.47, 0.68, 0.88, 0.5], [22.25, 0.34, 0.43, 0.68, 1, 0.55], [24, 0.34, 0.43, 0.68, 1, 0.55],
];
export type Sky = number[];     // red, green, blue, night, side
export const NOON: Sky = [1, 1, 1, 0, 0];
// A curve through all of them, not lines: the light would change its pace at each with a jerk. It never goes beyond them.
const BENDS = HOURS.map((at, i) => at.map((v, n) => {
  if (n === 0 || i === 0 || i === HOURS.length - 1) return 0;
  const [a, b] = [HOURS[i - 1], HOURS[i + 1]], was = (v - a[n]) / (at[0] - a[0]), next = (b[n] - v) / (b[0] - at[0]);
  return was * next <= 0 ? 0 : (2 * was * next) / (was + next);
}));
export function skyOver(hour: number): Sky {
  const h = ((hour % 24) + 24) % 24, i = HOURS.findIndex((s) => h < s[0]), [a, b] = [HOURS[i - 1], HOURS[i]], long = b[0] - a[0], p = (h - a[0]) / long;
  const [u, v] = [p * p * (3 - 2 * p), p * (1 - p)];
  return [1, 2, 3, 4, 5].map((n) => Math.max(0, a[n] + (b[n] - a[n]) * u + long * v * (BENDS[i - 1][n] * (1 - p) - BENDS[i][n] * p)));
}
// Where that side light comes from (east, north, up): the sun low in the east
// or the west, or the moon on its way across the south. The one takes over
// from the other little by little, by way of the sky overhead.
const HANDS = 2.5;              // hours that takes
export function lightFrom(hour: number): [number, number, number] {
  const h = ((hour % 24) + 24) % 24, ease = (p: number) => ((p = Math.min(1, Math.max(0, p))), p * p * (3 - 2 * p));
  const night = h < 12 ? 1 - ease((h - 6) / HANDS + 0.5) : ease((h - 19.5) / HANDS + 0.5);
  // (from the east to the west at noon, when there is no light from a side)
  const sun = [Math.cos((Math.PI * Math.min(1, Math.max(0, (h - 9) / 6)))) * 0.85, -0.1, 0.42], moon = [Math.cos(Math.PI * moonAt(h)) * 0.75, -0.4, 0.62];
  const [x, y, z] = sun.map((v, n) => v + (moon[n] - v) * night), long = Math.hypot(x, y, z);
  return [x / long, y / long, z / long];
}
// How much of the morning's mist there is.
export const dawnAt = (hour: number) => Math.max(0, 1 - Math.abs(hour - 6.5) / 2.5);

// Its colour is a number into the file's own colours, the game's for that very light; -1, or none, and its kind's will do.
// Last is its flame: 0, it is out of sight (what comes out by a door, from under a roof); or one more than the number of the
// colour it burns in, where that is not what it lights the ground in: Duskwood's lamps are a sick yellow green.
type Light = [x: number, y: number, reach: number, strength: number, colour?: number, flame?: number];
type Colours = [number, number, number][];
export type Lit = [kind: string, ...Light];
export type Lights = Record<string, Light[]> & { inside?: Record<string, [string, ...Light][]>; gone?: Record<string, [string, ...Light][]>; colours?: Colours };
export type NightView = { left: number; top: number; tile: number; w: number; h: number; seconds: number; from: number[]; dawn: number; sky: Sky; clouds: boolean; mists: boolean; dpr: number; fine: number; still: boolean; open: { name: string; share: number }[]; moving: Lit[] };

const HEAD = "#version 300 es\nprecision highp float;\n";
const LIGHT_IN = `layout(location=0) in vec2 at; layout(location=1) in vec2 size; layout(location=2) in vec4 tint; layout(location=3) in vec2 ways;
  uniform vec4 view; uniform vec2 res; uniform float t, share;     // view: the corner on the grid, and pixels a grid tile
  vec2 corner(int i){ return vec2(i == 1 || i == 2 || i == 4 ? 1. : -1., i == 2 || i == 4 || i == 5 ? 1. : -1.); }
  float rnd(float n){ return fract(sin(n * 91.345) * 47453.5453); }
  // how bright it is just now: a flame's own unrest, or a storm's rare flash
  float lit(float seed, float flicker, float moves){
    if (moves > 1.5 && moves < 2.5) { float s = floor(t * 1.4 + seed), f = fract(t * 1.4 + seed); return rnd(s + seed * 17.) > .995 ? exp(-f * 7.) * (.6 + .4 * sin(f * 60.)) : 0.; }
    float q = t * 7. + seed * 60.; return 1. - flicker * (.5 + .22 * sin(q) + .17 * sin(q * 2.31 + 1.) + .11 * sin(q * 4.7));
  }
  vec2 stands(vec2 p, float seed, float moves){ return moves > .5 && moves < 1.5 ? p + vec2(sin(t * .23 + seed * 50.), sin(t * .31 + seed * 80.) * .7) * .022 : p; }
  vec4 place(vec2 px){ return vec4(px.x / res.x * 2. - 1., 1. - px.y / res.y * 2., 0., 1.); }`;

// The light on the ground: a round pool of it, flat as the ground is. From far off it is never less than a speck.
const POOL_V = `${HEAD}${LIGHT_IN}
  out vec2 q; out vec3 c;
  void main(){
    q = corner(gl_VertexID); float r = size.x * 1.4 / ${YARDS.toFixed(3)} * view.z, grown = max(1., 1.6 / r);
    c = tint.rgb * size.y * lit(tint.a, ways.x, ways.y) * share / pow(grown, 2.1);
    gl_Position = place((stands(at, tint.a, ways.y) - view.xy) * view.z + q * r * grown * vec2(1., .84));
  }`;
const POOL_F = `${HEAD}in vec2 q; in vec3 c; out vec4 o; void main(){ float d = 1. - dot(q, q); if (d <= 0.) discard; o = vec4(c * d * d * .5, 1.); }`;

const SHADE_V = `${HEAD}layout(location=0) in vec2 p; out vec2 uv; void main(){ uv = p; gl_Position = vec4(p.x * 2. - 1., 1. - p.y * 2., 0., 1.); }`;
const SHADE_F = `${HEAD}in vec2 uv; out vec4 o;
  uniform sampler2D pools, slopes, shine; uniform vec4 view; uniform vec2 whole, lava; uniform vec3 sky, from; uniform float dark, side; uniform sampler2D lies; uniform vec2 world;
  float hash(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
  void main(){
    vec2 g = view.xy + uv * view.zw; vec2 s = (texture(slopes, g / whole).rg * 255. - 128.) / 96.;
    vec3 n = normalize(vec3(-s, 1.));
    vec3 c = sky * mix(1., min(1.75, max(0., dot(n, from)) / from.z), side);
    vec3 l = texture(pools, vec2(uv.x, 1. - uv.y)).rgb * 2.; vec3 m = texture(shine, g / lava).rgb; m *= m;
    l += (m.r * vec3(2.6, 1., .34) + m.g * vec3(.5, 1.7, .3) + m.b * vec3(.4, 1.5, .4)) * dark;
    // what a slope turned away from the sky gets of it is less; a lamp's light falls on all sides
    // (and on snow, which gives back most of it, a lamp's pool would be plain white)
    c += l * (.8 + .2 * n.z) * texture(lies, g / world).a;
    o = vec4(min(c, 1.) + (hash(gl_FragCoord.xy) - .5) / 255., 1.);
  }`;

// The flame itself with its halo, then the sparks going up from a fire. Round a flame the air glows too, faintly, in its own
// colour: what it does to the ground is mostly the ground's colour, and Duskwood's sick lamps looked like any other.
const SPARKS = 7, AIR = 4.5;
// The fog of war (fog.ts) hides the lamps and smoke of the land not yet seen, or they would show through it.
// (highp: a sampler is lowp unless told, and on a phone the reveals' seconds were rounded to coarse steps)
const FOG_AT = `uniform highp sampler2D fogs, reveals; uniform vec2 fogWorld; uniform float fogOn, now;
  float fogFound(int id){ return clamp((now - texelFetch(reveals, ivec2(id, 0), 0).r) / ${REVEAL.toFixed(2)}, 0., 1.); }
  float fogHid(vec2 p){
    if (fogOn < .5) return 0.;
    ivec2 n = textureSize(fogs, 0), s = clamp(ivec2(p / fogWorld * vec2(n)), ivec2(0), n - 1); vec4 f = floor(texelFetch(fogs, s, 0) * 255. + .5);
    int g = int(f.g), zid = int(f.b);
    float found = fogFound(int(f.r) + (g - (g / 4) * 4) * 256), entered = zid >= 255 ? 0. : fogFound(1024 + zid);
    return max(float(g / 4) / 63. * (1. - found), step(128., f.a) * (1. - entered));
  }`;
const FLAME_V = `${HEAD}${LIGHT_IN}${FOG_AT}
  layout(location=4) in float flame; out vec2 q; out vec3 c; flat out float wide, bare;
  void main(){
    int k = gl_VertexID / 6; q = corner(gl_VertexID % 6); wide = k == 0 ? ${AIR.toFixed(1)} : 1.; bare = step(2.5, ways.y); float seed = tint.a, on = lit(seed, ways.x, ways.y) * size.y * share * (1. - fogHid(at)); vec2 p = (stands(at, seed, ways.y) - view.xy) * view.z;
    float yard = view.z / ${YARDS.toFixed(3)}, r;
    if (k == 0) { r = flame * yard; float grown = max(1., 1.5 / r); c = tint.rgb * on * .85 / pow(grown, .62); r *= grown; }
    else {
      float life = fract(t * (.22 + .2 * rnd(seed + float(k))) + rnd(seed * 3. + float(k) * 7.));
      p += vec2(sin(life * 5. + seed * 40. + float(k)) * 1.3 * life + life * 1.4, -life * (7. + 5. * rnd(float(k) + seed))) * yard;
      r = .2 * yard; c = flame > 4. && bare < .5 && yard > .7 ? vec3(1., .55, .18) * on * (1. - life) * 1.3 : vec3(0.);
      if (c.r <= 0.) r = 0.;
    }
    gl_Position = place(p + q * r * wide);
  }`;
const FLAME_F = `${HEAD}in vec2 q; in vec3 c; flat in float wide, bare; out vec4 o; void main(){ float f = length(q), d = max(0., 1. - f * wide), a = wide > 1. ? max(0., 1. - f) : 0.; o = vec4(c * ((d * d * .55 + pow(d, 6.) * .9) * (1. - bare) + a * a * .2), 0.); }`;

const PUFFS = 14;
const SMOKE_V = `${HEAD}${LIGHT_IN}${FOG_AT}
  out vec2 q; out float a; flat out float turn;
  void main(){
    int k = gl_VertexID / 6; q = corner(gl_VertexID % 6); float seed = tint.a, life = fract(t * .055 + float(k) / ${PUFFS}. + seed), yard = view.z / ${YARDS.toFixed(3)};
    vec2 p = (at - view.xy) * view.z + vec2(life * life * 15. + sin(life * 6. + seed * 30.) * 1.1 * life, -life * 17.) * yard;
    a = smoothstep(0., .1, life) * (1. - life) * (1. - life) * smoothstep(.12, .35, yard) * .5 * (1. - fogHid(at)); turn = seed * 9. + float(k);
    gl_Position = place(p + q * (1.1 + life * 5.) * yard * (a > 0. ? 1. : 0.));
  }`;
const SMOKE_F = `${HEAD}in vec2 q; in float a; flat in float turn; uniform vec3 sky; out vec4 o;
  void main(){ float d = 1. - length(q); if (d <= 0.) discard; float w = .75 + .25 * sin(q.x * 5. + turn) * sin(q.y * 4. + turn * 2.); float k = a * smoothstep(0., .7, d) * w; o = vec4(sky * vec3(.8, .79, .78) * k, k); }`;

type Program = { p: WebGLProgram; u: (name: string) => WebGLUniformLocation | null };
type Batch = { vao: WebGLVertexArrayObject; count: number; fill: (data: Float32Array) => void };

// (its size is given first: set once shaders are being built, it waits for them)
function context(alpha: boolean, [width, height]: number[]) {
  const canvas = Object.assign(document.createElement("canvas"), { width, height }), gl = canvas.getContext("webgl2", { alpha, premultipliedAlpha: true, antialias: false, powerPreference: "low-power" });
  if (!gl) return null;
  // Built in the background where the browser can: asked how it went at once, it would hold the page up for seconds.
  const aside = gl.getExtension("KHR_parallel_shader_compile"), building: WebGLProgram[] = [];
  const built = () => {
    if (aside && !building.every((p) => gl.getProgramParameter(p, aside.COMPLETION_STATUS_KHR))) return false;
    for (const p of building.splice(0)) {
      if (gl.getProgramParameter(p, gl.LINK_STATUS)) continue;
      throw new Error([gl.getProgramInfoLog(p), ...gl.getAttachedShaders(p)!.map((s) => gl.getShaderInfoLog(s))].filter(Boolean).join("; "));
    }
    return true;
  };
  const program = (vs: string, fs: string): Program => {
    const p = gl.createProgram();
    for (const [kind, text] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]] as const) {
      const s = gl.createShader(kind)!;
      gl.shaderSource(s, text);
      gl.compileShader(s);
      gl.attachShader(p, s);
    }
    gl.linkProgram(p);
    building.push(p);
    const known = new Map<string, WebGLUniformLocation | null>();
    return { p, u: (name) => (known.has(name) ? known.get(name)! : (known.set(name, gl.getUniformLocation(p, name)), known.get(name)!)) };
  };
  // Lights as the shaders read them, one instance each.
  const batch = (data: Float32Array): Batch => {
    const vao = gl.createVertexArray();
    gl.bindVertexArray(vao);
    const buffer = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW);
    let from = 0;
    [2, 2, 4, 2, 1].forEach((n, i) => {
      gl.enableVertexAttribArray(i);
      gl.vertexAttribPointer(i, n, gl.FLOAT, false, (STRIDE + 1) * 4, from * 4);
      gl.vertexAttribDivisor(i, 1);
      from += n;
    });
    gl.bindVertexArray(null);
    const one: Batch = {
      vao, count: data.length / (STRIDE + 1),
      // others in their place
      fill(data) {
        gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
        gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_DRAW);
        one.count = data.length / (STRIDE + 1);
      },
    };
    return one;
  };
  canvas.style.display = "none";       // until it is first drawn: one that multiplies is black till then
  return { canvas, gl, program, batch, built };
}

// The game's colour as it falls on our land: a little of its white kept, as a light of one pure colour leaves the ground flat.
export const lampColour = (rgb: [number, number, number]) => rgb.map((v) => 0.06 + (v / 255) * 0.94) as [number, number, number];

function packed(rows: [string, ...Light][], colours: Colours = []): Float32Array {
  const out = new Float32Array(rows.length * (STRIDE + 1));
  rows.forEach(([kind, x, y, reach, strength, own = -1], i) => {
    const k = KINDS[kind] ?? KINDS.lamp, colour = colours[own] ? lampColour(colours[own]) : k.colour;
    out.set([x, y, reach, strength, ...colour, (Math.abs(Math.sin(x * 127.1 + y * 311.7)) * 43758.5) % 1, k.flicker, k.moves, k.flame], i * (STRIDE + 1));
  });
  return out;
}

// The night's canvases, made before any shader on the page is being built, which a new one would wait for.
export async function nightCanvases(breath: () => Promise<void>, size: [number, number]) {
  const half = size.map((v) => Math.max(1, Math.round(v / 2))), under = context(false, half);
  await breath();
  const over = context(true, size);
  await breath();
  const air = context(true, half);
  await breath();
  return under && over ? { under, over, air, half } : null;        // no WebGL 2: it is always day
}

export function createNight(folder: string, changed: () => void, { under, over, air, half }: NonNullable<Awaited<ReturnType<typeof nightCanvases>>>) {
  under.canvas.style.mixBlendMode = "multiply";
  const pool = under.program(POOL_V, POOL_F), shade = under.program(SHADE_V, SHADE_F), flame = over.program(FLAME_V, FLAME_F), smoke = over.program(SMOKE_V, SMOKE_F);
  type Set = { pools: Batch; flames: Batch };
  const moving = under.batch(new Float32Array(0));            // the lamps of what moves: boats and zeppelins
  let all: Set | null = null, smokes: Batch | null = null, ready = 0;
  // Those that show as a place opens, and those on the ground that opens with it, which go out.
  const inside = new Map<string, Set>(), gone = new Map<string, Set>();
  const set = (rows: [string, ...Light][], colours: Colours): Set => ({ pools: under.batch(packed(rows, colours)), flames: over.batch(packed(rows.filter((r) => r[6] !== 0).map((r): Lit => (r[6] ? [r[0], r[1], r[2], r[3], r[4], r[6] - 1] : r)), colours)) });

  // The mists' own canvas, over the shade and under the lamps.
  // (the fog of war's programs only for a page that has asked for it by now, as its pictures: loadMists)
  const fogs = fog.mode > 0, clouded = air?.program(SHADE_V, mists(fogs)), corner = air?.gl.createVertexArray();
  const veiler = fogs && air?.program(`${HEAD}layout(location=0) in vec2 p; void main(){ gl_Position = vec4(p * 2. - 1., 0., 1.); }`, MASK_F);
  if (air) {
    air.gl.bindVertexArray(corner!);
    air.gl.bindBuffer(air.gl.ARRAY_BUFFER, air.gl.createBuffer());
    air.gl.bufferData(air.gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), air.gl.STATIC_DRAW);
    air.gl.enableVertexAttribArray(0);
    air.gl.vertexAttribPointer(0, 2, air.gl.FLOAT, false, 0, 0);
  }
  // Where mist lies, and what it is made of: on units 4 and 5 of the two cards that ask, where they stay.
  let world: [number, number] = [1, 1], misty = false;
  async function loadMists() {
    const images = await Promise.all(["mists.webp?marsh", "drift.webp"].map(async (n) => {
      const answer = await fetch(`${folder}/${n}`);
      if (!answer.ok) throw new Error(`${n}: ${answer.status}`);
      return createImageBitmap(await answer.blob(), { colorSpaceConversion: "none", premultiplyAlpha: "none" });
    }));
    world = [images[0].width / 16, images[0].height / 16];
    for (const card of [under, air]) images.forEach((image, i) => {
      if (!card) return;
      const { gl } = card, wrap = i === 1 ? gl.REPEAT : gl.CLAMP_TO_EDGE;
      gl.activeTexture(gl.TEXTURE4 + i);
      gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, wrap], [gl.TEXTURE_WRAP_T, wrap]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image);
      gl.generateMipmap(gl.TEXTURE_2D);
      gl.activeTexture(gl.TEXTURE0);
    });
    misty = true;
    changed();
    if (fogs) loadFog().catch((e) => console.warn("fog:", e));      // only a page that asks for the fog: it needs that journey's pictures
  }
  // The fog of war's two pictures (fog.ts), on units 6 and 7 of the mists' card: the discoveries exact, never filtered.
  // And on unit 8 of both cards, the moment (in seconds of the page) each discovery was passed: 1e9 while it is not.
  let fogWorld: [number, number] = [1, 1], foggy = false, found: { found: number[]; zones: number[] } | null = null, fogTime = NaN;
  const revealAt = new Float32Array(1280).fill(1e9), revealCards: WebGL2RenderingContext[] = [];
  const nowSeconds = () => performance.now() / 1000;
  let veilSize = [1, 1], veilBuffer: WebGLFramebuffer | null = null, veilDirty = true;
  function drawVeil() {
    if (!air || !veiler || !veilBuffer) return;
    const { gl } = air, { p, u } = veiler;
    gl.bindFramebuffer(gl.FRAMEBUFFER, veilBuffer);
    gl.viewport(0, 0, veilSize[0], veilSize[1]);
    gl.useProgram(p);
    gl.uniform1i(u("fogs"), 6);
    gl.uniform1i(u("reveals"), 8);
    gl.uniform1i(u("drift"), 5);
    gl.uniform1f(u("now"), nowSeconds());
    gl.bindVertexArray(corner!);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.activeTexture(gl.TEXTURE9);
    gl.generateMipmap(gl.TEXTURE_2D);
    gl.activeTexture(gl.TEXTURE0);
    veilDirty = revealing();      // (drawn once more after the last reveal: a page hidden or a fog switched off halfway through one kept it half burned)
  }
  // which discoveries the journey's moment has passed: those passed since the last look reveal now, those not yet are hidden
  function reveal() {
    if (!found || fog.time === fogTime) return;
    const first = Number.isNaN(fogTime), at = nowSeconds();
    fogTime = fog.time;
    const set = (i: number, t: number) => {
      const on = t >= 0 && t <= fog.time;
      if (on && revealAt[i] >= 1e8) revealAt[i] = first ? at - 1e4 : at;
      else if (!on) revealAt[i] = 1e9;
    };
    veilDirty = true;
    found.found.forEach((t, i) => set(i, t));
    found.zones.forEach((t, i) => set(1024 + i, t));
    for (const gl of revealCards) {
      gl.activeTexture(gl.TEXTURE8);
      gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, revealAt.length, 1, gl.RED, gl.FLOAT, revealAt);
      gl.activeTexture(gl.TEXTURE0);
    }
  }
  // whether a reveal is under way, so the fog is drawn at every frame till it is done
  const revealing = () => { const at = nowSeconds() - REVEAL; return revealAt.some((t) => t > at && t < 1e8); };
  async function loadFog() {
    if (!air) return;
    const [images, events] = await Promise.all([Promise.all(["explore/fog.webp", "explore/land.webp", "explore/parchment.webp", "explore/ink.webp", "explore/inkmap-west.webp", "explore/inkmap-east.webp", "explore/print-west.webp", "explore/print-east.webp"].map(async (n) => {
      const answer = await fetch(`${folder}/${n}`);
      if (!answer.ok) throw new Error(`${n}: ${answer.status}`);
      return createImageBitmap(await answer.blob(), { colorSpaceConversion: "none", premultiplyAlpha: "none" });
    })), fetch(`${folder}/explore/events.json`).then((r) => r.json() as Promise<{ found: number[]; zones: number[] }>)]);
    found = events;
    fogWorld = [images[0].width / 32, images[0].height / 32];
    const { gl } = air;
    // the mask as MASK_F works it out, on unit 9, drawn into through its own framebuffer
    veilSize = [images[0].width, images[0].height];
    gl.activeTexture(gl.TEXTURE9);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, veilSize[0], veilSize[1], 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
    gl.generateMipmap(gl.TEXTURE_2D);      // (made again after each pass: the fog reads the hidden land broadly from them, for its flow)
    for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
    veilBuffer = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, veilBuffer);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, gl.getParameter(gl.TEXTURE_BINDING_2D), 0);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.activeTexture(gl.TEXTURE0);
    for (const card of [air.gl, over?.gl]) {
      if (!card) continue;
      card.activeTexture(card.TEXTURE8);
      card.bindTexture(card.TEXTURE_2D, card.createTexture());
      for (const [k, v] of [[card.TEXTURE_MIN_FILTER, card.NEAREST], [card.TEXTURE_MAG_FILTER, card.NEAREST], [card.TEXTURE_WRAP_S, card.CLAMP_TO_EDGE], [card.TEXTURE_WRAP_T, card.CLAMP_TO_EDGE]]) card.texParameteri(card.TEXTURE_2D, k, v);
      card.texImage2D(card.TEXTURE_2D, 0, card.R32F, revealAt.length, 1, 0, card.RED, card.FLOAT, revealAt);
      { const err = card.getError(); if (err) console.warn("fog reveals texture:", err); }
      card.activeTexture(card.TEXTURE0);
      revealCards.push(card);
    }
    if (over) {
      const o = over.gl;
      o.activeTexture(o.TEXTURE6);
      o.bindTexture(o.TEXTURE_2D, o.createTexture());
      for (const [k, v] of [[o.TEXTURE_MIN_FILTER, o.NEAREST], [o.TEXTURE_MAG_FILTER, o.NEAREST], [o.TEXTURE_WRAP_S, o.CLAMP_TO_EDGE], [o.TEXTURE_WRAP_T, o.CLAMP_TO_EDGE]]) o.texParameteri(o.TEXTURE_2D, k, v);
      o.texImage2D(o.TEXTURE_2D, 0, o.RGBA, o.RGBA, o.UNSIGNED_BYTE, images[0]);
      o.activeTexture(o.TEXTURE0);
    }
    images.forEach((image, i) => {
      gl.activeTexture(i < 2 ? gl.TEXTURE6 + i : gl.TEXTURE10 + i - 2);      // (the parchment and its ink on 10 and 11, the inked map's two pieces on 12 and 13)
      gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
      const f = i === 0 || i === 3 ? gl.NEAREST : i >= 4 ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR;
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, f], [gl.TEXTURE_MAG_FILTER, f === gl.NEAREST ? gl.NEAREST : gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image);
      if (i >= 4) { gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR); gl.generateMipmap(gl.TEXTURE_2D); }      // (its fine ink, from far off, by its mipmaps: or it shimmered)
      if (i === 0) {
        // the mask's samples for what is drawn apart from the fog (hush): read back from the card, exact, as a 2D canvas
        // would not keep them where the zone's shape (alpha) is nil
        const there = gl.createFramebuffer(), samples = new Uint8Array(image.width * image.height * 4);
        gl.bindFramebuffer(gl.FRAMEBUFFER, there);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, gl.getParameter(gl.TEXTURE_BINDING_2D), 0);
        gl.readPixels(0, 0, image.width, image.height, gl.RGBA, gl.UNSIGNED_BYTE, samples);
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        gl.deleteFramebuffer(there);
        Object.assign(hush, { samples, w: image.width, h: image.height, found: events.found, zones: events.zones, made: "" });
      }
      gl.activeTexture(gl.TEXTURE0);
    });
    foggy = true;
    fog.changed = () => { reveal(); airOf = ""; changed(); };
    reveal();
    changed();
  }
  // Mist goes a pixel or two a second: while nothing else changes, ten pictures of it a second look as smooth as thirty.
  const SLOW = 95, FOGGY = 33;      // (the fog drifts faster: at ten pictures a second it went in jerks)
  let airOf = "", airAt = 0;
  function drawAir(v: NightView) {
    if (!air) return;
    const moving = foggy && fog.mode > 0 && revealing();
    if (moving) requestAnimationFrame(() => changed());      // (a reveal is drawn at every frame till it is done)
    const of = [v.left, v.top, v.tile, v.w, v.h, v.fine, v.dawn, ...v.sky, v.clouds, v.mists, misty, fog.mode, fog.time, moving ? performance.now() : 0].join(), now = performance.now();
    if (of === airOf && now - airAt < (foggy && fog.mode > 0 ? FOGGY : SLOW)) return;
    airOf = of;
    airAt = now;
    const { gl, canvas } = air, on = misty && (v.mists || (v.clouds && v.tile / v.dpr < 300) || (foggy && fog.mode > 0));
    canvas.style.display = on ? "block" : "none";
    if (!on) return;
    // (the mists are soft enough for half the screen's pixels; the fog's edges round the peaks are not)
    const sharp = foggy && fog.mode > 0 ? 1 : 0.5;
    sized(canvas, Math.max(1, Math.round(v.w * sharp * v.fine)), Math.max(1, Math.round(v.h * sharp * v.fine)));
    if (foggy && fog.mode > 0 && (veilDirty || moving)) drawVeil();
    const { p, u } = clouded!;
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.useProgram(p);
    gl.uniform1i(u("lies"), 4);
    gl.uniform1i(u("drift"), 5);
    gl.uniform2f(u("world"), ...world);
    gl.uniform1i(u("fogs"), 6);
    gl.uniform1i(u("land"), 7);
    gl.uniform2f(u("fogWorld"), ...fogWorld);
    gl.uniform1f(u("fogMode"), foggy ? fog.mode : 0);
    gl.uniform1i(u("veil"), 9);
    gl.uniform1i(u("parch"), 10);
    gl.uniform1i(u("ink"), 11);
    gl.uniform1i(u("drawn"), 12);
    gl.uniform1i(u("drawnEast"), 13);
    gl.uniform1i(u("printWest"), 14);
    gl.uniform1i(u("printEast"), 15);
    gl.uniform4f(u("drawnAt"), 24, 8, 60, 46);      // (as inkmap.py drew them: grid tiles x0, y0, x1, y1)
    gl.uniform4f(u("drawnEastAt"), 70, 12, 90, 44);
    gl.uniform4f(u("view"), v.left, v.top, v.w / v.tile, v.h / v.tile);
    gl.uniform3f(u("sky"), v.sky[0], v.sky[1], v.sky[2]);
    for (const [name, n] of [["t", v.seconds], ["tile", v.tile / v.dpr], ["dawn", v.dawn + 0.5 * v.sky[3]], ["clouds", v.clouds ? 1 : 0], ["mists", v.mists ? 1 : 0]] as const) gl.uniform1f(u(name), n);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
  }

  const g = under.gl, quad = g.createVertexArray(), buffer = g.createFramebuffer(), pools = g.createTexture();
  g.bindVertexArray(quad);
  g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer());
  g.bufferData(g.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), g.STATIC_DRAW);
  g.enableVertexAttribArray(0);
  g.vertexAttribPointer(0, 2, g.FLOAT, false, 0, 0);
  g.bindVertexArray(null);
  const soft = (texture: WebGLTexture) => {
    g.bindTexture(g.TEXTURE_2D, texture);
    for (const [k, v] of [[g.TEXTURE_MIN_FILTER, g.LINEAR], [g.TEXTURE_MAG_FILTER, g.LINEAR], [g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE], [g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE]]) g.texParameteri(g.TEXTURE_2D, k, v);
  };
  soft(pools);
  g.texImage2D(g.TEXTURE_2D, 0, g.RGBA8, half[0], half[1], 0, g.RGBA, g.UNSIGNED_BYTE, null);
  g.bindFramebuffer(g.FRAMEBUFFER, buffer);
  g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, pools, 0);
  g.bindFramebuffer(g.FRAMEBUFFER, null);
  const pictures: Record<string, { texture: WebGLTexture; size: [number, number] }> = {};
  async function picture(name: string, file: string) {
    const answer = await fetch(`${folder}/${file}`);
    if (!answer.ok) throw new Error(`${file}: ${answer.status}`);
    const image = await createImageBitmap(await answer.blob(), { colorSpaceConversion: "none", premultiplyAlpha: "none" }), texture = g.createTexture();
    soft(texture);
    g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, g.RGBA, g.UNSIGNED_BYTE, image);
    pictures[name] = { texture, size: [image.width, image.height] };
  }
  async function load() {
    const [lights] = await Promise.all([fetch(`${folder}/lamps-3.json`).then((r) => r.json() as Promise<Lights>), picture("slopes", "slopes.webp"), picture("shine", "water/glow.webp")]);
    const { inside: rooms = {}, gone: above = {}, smoke: chimneys = [], colours = [], ...kinds } = lights;
    all = set(Object.entries(kinds).flatMap(([kind, list]) => (list as Light[]).map((l): [string, ...Light] => [kind, ...l])), colours);
    for (const [name, rows] of Object.entries(rooms)) inside.set(name, set(rows, colours));
    for (const [name, rows] of Object.entries(above)) gone.set(name, set(rows, colours));
    smokes = over!.batch(packed(chimneys.map((l): [string, ...Light] => ["lamp", ...l])));
    ready = 1;
    changed();
  }
  const cards = [under, over, air].filter((c) => c !== null);
  // Whether the programs are there; false for good if one could not be built, and it is always day.
  let whole = false, broken = false;
  function built() {
    if (whole || broken) return whole;
    try {
      whole = cards.every((c) => c.built());
    } catch (e) {
      broken = true;
      console.warn("The relief's light could not be built:", e);
    }
    return whole;
  }
  const loading = load();
  loadMists().catch((e) => console.warn("The relief's mist did not load:", e));
  loading.catch((e) => console.warn("The relief's night did not load:", e));

  // Lights of a batch, with the view told to the program that draws them.
  function lights(gl: WebGL2RenderingContext, { p, u }: Program, b: Batch, v: NightView, w: number, h: number, share: number, corners: number) {
    gl.useProgram(p);
    gl.uniform4f(u("view"), v.left, v.top, (v.tile * w) / v.w, 0);
    gl.uniform2f(u("res"), w, h);
    gl.uniform1f(u("t"), v.seconds % 3600);
    gl.uniform1f(u("share"), share);
    gl.bindVertexArray(b.vao);
    gl.drawArraysInstanced(gl.TRIANGLES, 0, corners, b.count);
  }
  const sized = (canvas: HTMLCanvasElement, w: number, h: number) => {
    if (canvas.width === w && canvas.height === h) return false;
    canvas.width = w;
    canvas.height = h;
    return true;
  };

  // How much is still there of what goes with the ground when a place opens.
  const left = (v: NightView, name: string) => 1 - (v.open.find((o) => o.name === name)?.share ?? 0);

  function drawShade(v: NightView) {
    const [r, gr, b, dark, side] = v.sky, on = dark > 0 || side > 0;
    under!.canvas.style.display = on ? "block" : "none";
    if (!on) return;
    // All of it is soft, so half the screen's pixels each way are enough, and fewer on a slow computer.
    const w = Math.max(1, Math.round((v.w / 2) * v.fine)), h = Math.max(1, Math.round((v.h / 2) * v.fine));
    if (sized(under!.canvas, w, h)) {
      g.bindTexture(g.TEXTURE_2D, pools);
      g.texImage2D(g.TEXTURE_2D, 0, g.RGBA8, w, h, 0, g.RGBA, g.UNSIGNED_BYTE, null);
      g.bindFramebuffer(g.FRAMEBUFFER, buffer);
      g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, pools, 0);
    }
    g.viewport(0, 0, w, h);
    g.bindFramebuffer(g.FRAMEBUFFER, buffer);
    g.clearColor(0, 0, 0, 1);
    g.clear(g.COLOR_BUFFER_BIT);
    if (dark > 0) {
      g.enable(g.BLEND);
      g.blendFunc(g.ONE, g.ONE_MINUS_SRC_COLOR);       // two lamps together are brighter than one, never white
      lights(g, pool, all!.pools, v, w, h, dark, 6);
      for (const o of v.open) if (inside.has(o.name)) lights(g, pool, inside.get(o.name)!.pools, v, w, h, dark * o.share, 6);
      if (v.moving.length > 0) {
        moving.fill(packed(v.moving));
        lights(g, pool, moving, v, w, h, dark, 6);
      }
      for (const [name, one] of gone) if (left(v, name) > 0) lights(g, pool, one.pools, v, w, h, dark * left(v, name), 6);
      g.disable(g.BLEND);
    }
    g.bindFramebuffer(g.FRAMEBUFFER, null);
    g.useProgram(shade.p);
    [pools, pictures.slopes.texture, pictures.shine.texture].forEach((t, i) => {
      g.activeTexture(g.TEXTURE0 + i);
      g.bindTexture(g.TEXTURE_2D, t);
      g.uniform1i(shade.u(["pools", "slopes", "shine"][i]), i);
    });
    g.activeTexture(g.TEXTURE0);
    g.uniform4f(shade.u("view"), v.left, v.top, v.w / v.tile, v.h / v.tile);
    g.uniform2f(shade.u("whole"), pictures.slopes.size[0] / 32, pictures.slopes.size[1] / 32);
    g.uniform2f(shade.u("lava"), pictures.shine.size[0] / 32, pictures.shine.size[1] / 32);
    g.uniform3f(shade.u("sky"), r, gr, b);
    g.uniform3f(shade.u("from"), v.from[0], v.from[1], v.from[2]);
    g.uniform1f(shade.u("dark"), dark);
    g.uniform1f(shade.u("side"), side);
    g.uniform1i(shade.u("lies"), 4);
    g.uniform2f(shade.u("world"), ...world);
    g.bindVertexArray(quad);
    g.drawArrays(g.TRIANGLE_STRIP, 0, 4);
  }

  function drawGlow(full: NightView) {
    const f = Math.max(0.5, full.fine), v = f === 1 ? full : { ...full, w: Math.round(full.w * f), h: Math.round(full.h * f), tile: full.tile * f, dpr: full.dpr * f };
    const { gl, canvas } = over!, dark = v.sky[3], smoky = full.tile > 60;
    canvas.style.display = dark > 0 || smoky ? "block" : "none";
    if (dark === 0 && !smoky) return;
    sized(canvas, v.w, v.h);
    gl.viewport(0, 0, v.w, v.h);
    // a thin blue veil over the night: by the moon there is little colour to see, and multiplying alone kept it all
    gl.clearColor(0.028 * dark, 0.045 * dark, 0.085 * dark, 0.2 * dark);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    const fogged = (p: typeof flame) => {
      gl.useProgram(p.p);
      gl.uniform1i(p.u("fogs"), 6);
      gl.uniform2f(p.u("fogWorld"), ...fogWorld);
      gl.uniform1i(p.u("reveals"), 8);
      gl.uniform1f(p.u("now"), nowSeconds());
      gl.uniform1f(p.u("fogOn"), foggy && fog.mode > 0 ? 1 : 0);
    };
    if (smoky && smokes) {
      fogged(smoke);
      gl.uniform3f(smoke.u("sky"), v.sky[0], v.sky[1], v.sky[2]);
      lights(gl, smoke, smokes, v, v.w, v.h, 1, 6 * PUFFS);
    }
    if (dark === 0) return;
    const corners = full.tile > 300 ? 6 * (1 + SPARKS) : 6;
    fogged(flame);
    lights(gl, flame, all!.flames, v, v.w, v.h, dark, corners);
    for (const o of v.open) if (inside.has(o.name)) lights(gl, flame, inside.get(o.name)!.flames, v, v.w, v.h, dark * o.share, corners);
    for (const [name, one] of gone) if (left(v, name) > 0) lights(gl, flame, one.flames, v, v.w, v.h, dark * left(v, name), corners);
  }

  return {
    shade: under.canvas,
    glow: over.canvas,
    air: air?.canvas ?? null,
    loading,
    draw(v: NightView) {
      if (!ready || !built()) return;
      drawShade(v);
      drawAir(v);
      drawGlow(v);
    },
  };
}
