// Fog of war over the parts of each zone's map a journey hasn't uncovered (#373; Jordan's pick is look 12, the sepia
// print, the others are the prototypes it was picked from). Its pictures are made by apps/web/scripts/relief/fog.py:
// fog.webp, each spot's discovery (the overlay or the road walked that uncovers it) and its zone's, how much an
// overlay covers it and the zone's shape; events.json, when each discovery was made; and land.webp, the land's
// slopes, how far a spot stands over the land about it, its height and where water is. night.ts notes the moment the
// journey's time passes each discovery (the reveals texture) and the fog lifts there, in billows, over REVEAL seconds.
// Drawn in the mists' own pass (mists.ts), over them.

// What the page sets: the look (0 none, 1 to 12: FOG_LOOKS), before the map is made if it is to have any,
// and the moment of the journey shown (Unix seconds; Infinity: its end).
export const fog = { mode: 0, time: Infinity, changed: () => {} };
export const REVEAL = 4.6;

// What the fog hides, for the layers drawn apart from it (the sea's waves, the creatures on the flight paths, the gulls,
// the boats and their lamps, the lifts, the moonwells' glow): land not yet found is still, with nothing moving or lit on
// it, by Jordan's word (2026-12-31). Read on the page's own processor from fog.webp's samples, which night.ts hands over
// once they are loaded: the same rule as the shader's, but a spot is hidden or not, with no reveal in between.
export const hush = {
  samples: null as Uint8Array | null, w: 0, h: 0, found: [] as number[], zones: [] as number[],
  picture: null as HTMLCanvasElement | null, version: 0, made: "",
  // whether a place on the page (in grid tiles) is hidden just now
  hidden(gx: number, gy: number): boolean {
    const s = this.samples;
    if (!s || fog.mode === 0) return false;
    const x = Math.floor(gx * 32), y = Math.floor(gy * 32);
    if (x < 0 || y < 0 || x >= this.w || y >= this.h) return false;
    const i = (y * this.w + x) * 4, g = s[i + 1]!, zid = s[i + 2]!;
    const on = (t: number | undefined) => t !== undefined && t >= 0 && t <= fog.time;
    return ((g >> 2) > 0 && !on(this.found[s[i]! + (g & 3) * 256])) || (s[i + 3]! >= 128 && (zid >= 255 || !on(this.zones[zid])));
  },
  // the hidden places as a picture for the sea, four samples a tile and softened, so its waves die away towards them
  // over a few hundred yards; made again only when what has been found changes
  still(): { image: HTMLCanvasElement; version: number; world: [number, number] } | null {
    if (!this.samples || fog.mode === 0) return null;
    const count = (list: number[]) => list.reduce((n, t) => n + (t >= 0 && t <= fog.time ? 1 : 0), 0);
    const made = `${count(this.found)},${count(this.zones)}`;
    if (made !== this.made || !this.picture) {
      this.made = made;
      const W = Math.ceil(this.w / 8), H = Math.ceil(this.h / 8), raw = document.createElement("canvas");
      Object.assign(raw, { width: W, height: H });
      const pen = raw.getContext("2d")!, data = pen.createImageData(W, H);
      for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
        const at = (y * W + x) * 4, v = this.hidden((x + 0.5) / 4, (y + 0.5) / 4) ? 255 : 0;
        data.data[at] = data.data[at + 1] = data.data[at + 2] = v; data.data[at + 3] = 255;
      }
      pen.putImageData(data, 0, 0);
      const soft = this.picture ?? document.createElement("canvas");
      Object.assign(soft, { width: W, height: H });
      const ink = soft.getContext("2d")!;
      ink.filter = "blur(1.2px)";
      ink.drawImage(raw, 0, 0);
      this.picture = soft;
      this.version++;
    }
    return { image: this.picture, version: this.version, world: [this.w / 32, this.h / 32] };
  },
};
export const FOG_LOOKS = ["Off", "Unpainted", "Fog bank", "Haze", "Dusk", "Cloud deck", "After Civ V", "After Civ VI", "After Heroes III", "After Heroes V", "Parchment", "Inked map", "Sepia print"];

// The mask at its own size, worked out again when the journey's moment moves on and at every frame of a reveal: for
// each sample, how hidden it is, how much is being revealed there, and whether its zone is still unentered. (Worked out
// in the fog's own shader, at every one of its samples, it made a program the browser took for ever to build.)
export const MASK_F = `#version 300 es
  precision highp float; out vec4 o;
  uniform highp sampler2D fogs, reveals; uniform sampler2D drift; uniform float now;      // (highp: lowp unless told, which on a phone rounds the reveals' seconds)
  // how far a discovery's reveal has gone: 0 hidden, 1 long since found
  float revealed(int id){ return clamp((now - texelFetch(reveals, ivec2(id, 0), 0).r) / ${REVEAL.toFixed(2)}, 0., 1.); }
  // The fog burns off a spot found along a front that runs through it in billows: each sample has its own moment, by a
  // broad noise of its place. Before the front comes the sample's fog is lit, as cloud is at its sunny edge (front);
  // once it has passed, the land there is warm with the light that broke through, cooling as the reveal ends (after)
  vec3 burn(float r, vec2 p, float seed){
    if (r <= 0.) return vec3(0.);
    if (r >= 1.) return vec3(1., 0., 0.);
    float n = texture(drift, p / 57. + seed).r * .75 + texture(drift, p / 15. + seed).r * .25, at = r * 1.45 - .3;
    float gone = smoothstep(n - .05, n + .05, at);
    float front = smoothstep(n - .22, n - .02, at) * (1. - gone);
    float after = gone * (1. - smoothstep(.0, .55, at - n)) * (1. - smoothstep(.7, 1., r));
    return vec3(gone, front, after);
  }
  void main(){
    ivec2 p = ivec2(gl_FragCoord.xy);
    vec4 f = floor(texelFetch(fogs, p, 0) * 255. + .5);
    int g = int(f.g), zid = int(f.b);
    float cover = float(g / 4) / 63., zone = step(128., f.a);
    float found = revealed(int(f.r) + (g - (g / 4) * 4) * 256), entered = zid >= 255 ? 0. : revealed(1024 + zid);
    vec2 q = gl_FragCoord.xy;
    vec3 a = burn(found, q, 0.), b = burn(entered, q, .5);
    float hid = max(cover * (1. - a.x), zone * (1. - b.x));
    o = vec4(hid, max(cover * a.y, zone * b.y), zone * (1. - entered), max(cover * a.z, zone * b.z));
  }`;

export const FOG_DECL = `
  uniform sampler2D veil, land, parch, ink, drawn, drawnEast, printWest, printEast; uniform vec2 fogWorld; uniform float fogMode;
  // the inked map in two pieces, each over its own grid tiles (x0, y0, x1, y1): Kalimdor's side and the Eastern Kingdoms'
  uniform vec4 drawnAt, drawnEastAt;
  // how hidden a spot is (veil.r), the lit front of a reveal running through it (g), whether its zone is still unentered
  // (b), and the warm light on land just revealed (a): worked out at the mask's own size by MASK_F (night.ts), filtered
  // as a picture between its samples
  // a picture read between its samples on a smooth curve, not straight lines: straight, its edges showed as steps and
  // diamonds close by
  vec4 smoothly(sampler2D s, vec2 uv){
    vec2 n = vec2(textureSize(s, 0)), x = uv * n - .5, i = floor(x), f = x - i;
    return textureLod(s, (i + f * f * (3. - 2. * f) + .5) / n, 0.);
  }
  // smooth noise of the shader's own (a picture's noise tiles, and showed as a pattern), and heaps of cloud made of it
  float fhash(vec2 p){ p = fract(p * vec2(127.1, 311.7)); p += dot(p, p + 19.19); return fract(p.x * p.y); }
  float vnoise(vec2 p){
    vec2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6. - 15.) + 10.);
    return mix(mix(fhash(i), fhash(i + vec2(1., 0.)), f.x), mix(fhash(i + vec2(0., 1.)), fhash(i + vec2(1., 1.)), f.x), f.y);
  }
  float puffs(vec2 p, int octaves){
    float s = 0., a = .5, w = 0.;
    for (int i = 0; i < 6; i++) { if (i >= octaves) break; s += a * vnoise(p); w += a; p = mat2(.8, .6, -.6, .8) * p * 2.03 + 13.7; a *= .5; }
    return s / w;
  }
  // cloud tops as domes heaped on domes: each cell of a jittered grid a rounded dome (a cap of a ball), the tallest of
  // those around a spot its height, at three sizes, the larger carrying the smaller: cauliflower, as cumulus is from above
  float domes(vec2 p){
    vec2 i = floor(p), f = fract(p); float h = 0.;      // (the domes melt into each other: a hard max left a line between them)
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      vec2 o = vec2(float(x), float(y)), c = i + o, r = o + vec2(fhash(c), fhash(c + 17.3)) * .9 + .05 - f;
      float rad = .45 + .65 * fhash(c + 41.9), d2 = dot(r, r) / (rad * rad);
      h += exp(9. * sqrt(max(0., 1. - d2)) * (.45 + .55 * fhash(c + 7.7)) * rad);
    }
    return log(h) / 9. - .1;
  }
  // (each size drifts at its own speed before the wind, so the heaps slide over each other as cloud does)
  float heaps(vec2 p, int sizes, vec2 wind){
    // (the grid bent, or its rows showed; and the big domes gathered into masses, with lower cloud between them)
    vec2 q = p - wind;
    q += (vec2(vnoise(q * .31), vnoise(q * .31 + 7.3)) - .5) * 1.6;
    float mass = smoothstep(.25, .8, puffs(q * .17 + 3.1, 2));
    float h = domes(q) * .58 * (.45 + .75 * mass);
    if (sizes > 1) h += domes(mat2(.8, .6, -.6, .8) * (p - wind * 1.35) * 2.3 + 5.1) * .28;
    if (sizes > 2) h += domes(mat2(.6, -.8, .8, .6) * (p - wind * 1.7) * 5.3 + 9.7) * .14;
    return h;
  }
  // heaps carried along a flow, in two layers that take turns, each layer's spread kept so the blend never pulses
  float carriedPuffs(vec2 q, vec2 flow, int octaves){
    float a = fract(t * .035), b = fract(t * .035 + .5), w = 1. - abs(2. * a - 1.);
    float m = mix(puffs(q - flow * (b - .5) * 1.2 + 31.7, octaves), puffs(q - flow * (a - .5) * 1.2, octaves), w);
    return (m - .5) * inversesqrt(w * w + (1. - w) * (1. - w)) + .5;
  }
  // billows carried along a flow, in two layers that take turns (as islefog.js's): so they run on for ever without
  // stretching, and without the blend between the two showing as a pulse (each layer's spread is kept)
  float carried(vec2 q, vec2 flow, float fine){
    float a = fract(t * .04), b = fract(t * .04 + .5), w = 1. - abs(2. * a - 1.);
    float m = mix(billow((q - flow * (b - .5) * 1.1) * 1.25 + 23.7, fine), billow((q - flow * (a - .5) * 1.1) * 1.25, fine), w);
    return (m - .5) * inversesqrt(w * w + (1. - w) * (1. - w)) + .5;
  }
  // streaks of mist along a flow: the noise gathered up the line it runs (so the streaks lie along it however it bends),
  // carried out along it in two layers that take turns
  float streaks(vec2 q, vec2 d){
    float a = fract(t * .06), b = fract(t * .06 + .5), w = 1. - abs(2. * a - 1.), sa = 0., sb = 0.;
    for (int k = 0; k < 6; k++) {
      float s = float(k) * .055;
      sa += texture(drift, (q - d * (s + a * .9)) * 1.7).r; sb += texture(drift, (q - d * (s + b * .9)) * 1.7 + .37).r;
    }
    return mix(sb, sa, w) / 6.;
  }
  float hidden(vec2 g){ return smoothly(veil, g / fogWorld).r; }
  float freshAt(vec2 g){ return smoothly(veil, g / fogWorld).b; }
  float frontAt(vec2 g){ return smoothly(veil, g / fogWorld).g; }
  float afterAt(vec2 g){ return smoothly(veil, g / fogWorld).a; }
  // softened over r tiles: thirteen samples in two rings
  float softly(vec2 g, float r){
    // its edge wanders a little, a hundred yards at most, so an overlay's square corners read as fog's
    vec2 wv = fogMode > 9.5 ? vec2(0.) : vec2(t * .0035, t * .0015);      // (and slowly wanders on, so the edge breathes; but a sheet's burnt edge is still)
    g += (vec2(texture(drift, g * .33 + wv).r, texture(drift, g * .33 + .5 - wv).r) - .5) * .55;
    float a = hidden(g) * 2.;
    for (int k = 0; k < 6; k++) { float an = float(k) * 1.0472; vec2 d = vec2(cos(an), sin(an)); a += hidden(g + d * r) + hidden(g + d.yx * vec2(-1., 1.) * r * .5); }
    return a / 14.;
  }
  vec3 landAt(vec2 g){ return smoothly(land, g / fogWorld).rgb; }
  // the centre of the hex a spot is in: pointy-topped, s tiles across its flats... near enough, on the page
  vec2 hexOf(vec2 p, float s){
    vec2 q = vec2((.57735 * p.x - p.y / 3.) / s, (.66667 * p.y) / s);
    vec3 cu = vec3(q.x, q.y, -q.x - q.y), r = floor(cu + .5), d = abs(r - cu);
    if (d.x > d.y && d.x > d.z) r.x = -r.y - r.z; else if (d.y > d.z) r.y = -r.x - r.z;
    return s * vec2(1.73205 * r.x + .86603 * r.y, 1.5 * r.y);
  }
  float hexHid(vec2 p, float s){ return step(.5, hidden(hexOf(p, s))); }
  // the land's height in yards from ink.webp, its two bytes put together at each sample before they are mixed
  float inkHeight(vec2 g){
    vec2 n = vec2(textureSize(ink, 0)), x = g / fogWorld * n - .5, i = floor(x), f = x - i;      // (straight between samples: on a smooth curve its slope was nil at each, and the lines broke into dots there)
    vec4 a = texelFetch(ink, ivec2(i), 0), b = texelFetch(ink, ivec2(i) + ivec2(1, 0), 0), c = texelFetch(ink, ivec2(i) + ivec2(0, 1), 0), d = texelFetch(ink, ivec2(i) + ivec2(1, 1), 0);
    vec4 hh = vec4(a.r * 256. + a.g, b.r * 256. + b.g, c.r * 256. + c.g, d.r * 256. + d.g) * 255. / 65535.;
    return mix(mix(hh.x, hh.y, f.x), mix(hh.z, hh.w, f.x), f.y) * 2000. - 500.;
  }
  float inkCoast(vec2 g){
    vec2 n = vec2(textureSize(ink, 0)), x = g / fogWorld * n - .5, i = floor(x), f = x - i;
    float a = texelFetch(ink, ivec2(i), 0).b, b = texelFetch(ink, ivec2(i) + ivec2(1, 0), 0).b, c = texelFetch(ink, ivec2(i) + ivec2(0, 1), 0).b, d = texelFetch(ink, ivec2(i) + ivec2(1, 1), 0).b;
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y) * 255.;
  }
  // close by, the print read on a smooth curve (straight between its pixels, they showed as diamonds) and sharpened
  // against its own next size down, for the detail it holds at 128 pixels a tile to carry farther in
  // (the B-spline's weights)
  vec4 cubicW(float v){ vec4 n = vec4(1., 2., 3., 4.) - v, s = n * n * n; float x = s.x, y = s.y - 4. * s.x, z = s.z - 4. * s.y + 6. * s.x; return vec4(x, y, z, 6. - x - y - z) / 6.; }
  // a picture read on a cubic B-spline, in four of its own linear reads: smooth with no flat patch at each pixel, as
  // smoothly() leaves (close by, those showed as squares)
  vec4 bicubic(sampler2D s, vec2 uv){
    vec2 n = vec2(textureSize(s, 0)), x = uv * n - .5, f = fract(x); x -= f;
    vec4 xc = cubicW(f.x), yc = cubicW(f.y), c = x.xxyy + vec2(-.5, 1.5).xyxy, sm = vec4(xc.xz + xc.yw, yc.xz + yc.yw);
    vec4 o = (c + vec4(xc.yw, yc.yw) / sm) / n.xxyy;
    vec4 a = textureLod(s, o.xz, 0.), b = textureLod(s, o.yz, 0.), d = textureLod(s, o.xw, 0.), e = textureLod(s, o.yw, 0.);
    float sx = sm.x / (sm.x + sm.y), sy = sm.z / (sm.z + sm.w);
    return mix(mix(e, d, sx), mix(b, a, sx), sy);
  }
  vec4 printOf(sampler2D s, vec2 uv){
    if (tile <= 160.) return texture(s, uv);
    vec4 c = bicubic(s, uv), soft = textureLod(s, uv, 1.3);
    // (the sharpening only part way in: closer, the print's own pixels are all it would bring out)
    c.rgb = clamp(c.rgb + (c.rgb - soft.rgb) * .5 * smoothstep(160., 300., tile) * (1. - smoothstep(380., 700., tile)), 0., 1.);
    return c;
  }
  // 12, the sepia print (parchfx.py), in its two pieces: its alpha is the paper, clear over the open sea
  vec4 printAt(vec2 g){
    vec2 a = (g - drawnAt.xy) / (drawnAt.zw - drawnAt.xy), b = (g - drawnEastAt.xy) / (drawnEastAt.zw - drawnEastAt.xy);
    if (all(greaterThanEqual(a, vec2(0.))) && all(lessThanEqual(a, vec2(1.)))) return printOf(printWest, a);
    if (all(greaterThanEqual(b, vec2(0.))) && all(lessThanEqual(b, vec2(1.)))) return printOf(printEast, b);
    return vec4(0.);
  }
  // an ink line where v crosses a whole number, w pixels wide, kept sharp at every zoom
  float inkLine(float v, float w){ float d = abs(fract(v + .5) - .5) / max(fwidth(v), 1e-5); return 1. - smoothstep(w * .5, w * .5 + 1., d); }
  // 10 Parchment: an old map of the land under it, on aged paper (parchment.py), burned away where the journey has
  // been: its edge ragged and charred, and while a reveal runs an ember line eats along it, throwing sparks
  void parchment(inout vec4 c, vec2 g, vec3 day){
    float hid = softly(g, .10);
    float front = frontAt(g);
    if (hid < .002 && front < .002) return;
    // the burnt edge: where the hidden mask, roughened at two sizes fixed to the land (so it never swims), crosses a half
    // (the finer sizes only once they are bigger than a pixel, or from far off they flickered)
    float fineN = smoothstep(30., 120., tile), finest = smoothstep(120., 400., tile);
    float n = puffs(g * 2.2 + 3.1, 3) * .5 + mix(.5, puffs(g * 9. + 7.7, 3), fineN) * .32 + mix(.5, puffs(g * 40. + 1.9, 2), finest) * .18;
    float e = hid + (n - .5) * 1.25, aa = max(fwidth(e), 1e-4), px = (e - .5) / aa;      // px: pixels into the paper
    float paperA = smoothstep(-1., 1., px);
    bool printed = fogMode > 11.5;
    vec4 pr = printed ? printAt(g) : vec4(0.);
    if (printed) paperA *= pr.a;
    // the paper's lifted edge throws a soft shadow on the land just past it, south-east (and the print's on the sea
    // off its coast: the sheet lies over the map's own sea)
    vec2 sg = g + vec2(-.025, -.018);
    float es = softly(sg, .10) + (puffs(sg * 2.2 + 3.1, 3) * .5 + mix(.5, puffs(sg * 9. + 7.7, 3), fineN) * .32 + mix(.5, puffs(sg * 40. + 1.9, 2), finest) * .18 - .5) * 1.25;
    float shadow = smoothstep(.40, .55, es) * (printed ? printAt(g + vec2(-.05, -.036)).a : 1.) * (1. - paperA);
    over(c, vec3(.06, .04, .02) * day, shadow * .38);
    if (paperA > .001) {
      vec2 uv = g / fogWorld;
      // 11, the inked map: the land drawn as a hand-inked fantasy map (inkmap.py), its ink its own; 10 the plain
      // parchment with the ink drawn here
      bool inked = fogMode > 10.5;
      vec3 col;
      if (inked) {
        vec2 a = (g - drawnAt.xy) / (drawnAt.zw - drawnAt.xy), b = (g - drawnEastAt.xy) / (drawnEastAt.zw - drawnEastAt.xy);
        bool inA = all(greaterThanEqual(a, vec2(0.))) && all(lessThanEqual(a, vec2(1.)));
        // (12, the sepia print: the real map's picture toned as an old print by filters, parchfx.py; same two pieces)
        if (printed) col = pr.rgb;
        else col = inA ? texture(drawn, a).rgb : texture(drawnEast, clamp(b, 0., 1.)).rgb;
      } else col = smoothly(parch, uv).rgb;
      // fine paper grain close by: fibres, fixed to the land
      float grain = puffs(g * 90. + 1.3, 2) - .5, fib = puffs(vec2(g.x * 160., g.y * 40.) + 5.1, 2) - .5;
      col *= 1. + (grain * .06 + fib * .04) * smoothstep(120., 500., tile);
      if (!inked) {
      // the ink: the coast, engraved ripple lines off it, contours on the land (every 50 yards, every fifth heavier),
      // fading where they would crowd, and hatching on the shadowed slopes
      float coastD = (inkCoast(g) - 128.) / 4.;      // samples from the coast, out to sea positive
      float H = inkHeight(g), sea = step(0., coastD);
      vec3 inkC = vec3(.28, .18, .10);
      float ink_ = inkLine(coastD * .5, 1.6) * (1. - smoothstep(1.5, 2.5, abs(coastD)));
      float rip = sea * inkLine(coastD / 2.6, .9) * smoothstep(1., 2.5, coastD) * (1. - smoothstep(4., 14., coastD)) * .55;
      float k = H / 50., crowd = 1. - smoothstep(.12, .35, fwidth(k));
      float cont = (1. - sea) * inkLine(k, .8) * crowd * .40 * smoothstep(5., 30., H);
      float k5 = H / 250., cont5 = (1. - sea) * inkLine(k5, 1.3) * (1. - smoothstep(.12, .35, fwidth(k5))) * .55 * smoothstep(5., 30., H);
      float lum = dot(col, vec3(.3, .5, .2)), shadowy = smoothstep(.62, .48, lum) * (1. - sea);
      vec2 hd = mat2(.8, -.6, .6, .8) * gl_FragCoord.xy;
      float hatch = (1. - smoothstep(.14, .26, abs(fract(hd.x / 4.6) - .5))) * smoothstep(.56, .44, lum) * (1. - sea) * .22 * smoothstep(80., 220., tile);
      col = mix(col, inkC, clamp(ink_ + rip + cont + cont5 + hatch, 0., .9));
      }
      // charred towards the burnt edge: brown, then nearly black right at it
      // the scorch, measured in the paper (how far in from the burnt line, by the mask, so wide where it burned slowly):
      // toasted yellow-brown far in, brown, then nearly black right at the edge
      float into = (e - .5), charW = 4. + 8. * smoothstep(100., 600., tile);
      float toast = 1. - smoothstep(.0, .22, into), sc = 1. - smoothstep(0., charW * 2.2, px), sc2 = 1. - smoothstep(0., charW * .6, px);
      col = mix(col, col * vec3(.86, .72, .52), toast * .55);
      col = mix(col, vec3(.40, .24, .11), sc * .60);
      col = mix(col, vec3(.09, .05, .02), sc2 * .90);
      // (by night the sheet keeps some of its own tone, as a map read by a candle: as dark as the land, the found and
      // the unfound could not be told apart)
      over(c, max(day, vec3(.46, .40, .33)) * col, paperA);
    }
    // while a reveal burns here: an ember line along the edge, flickering, its glow on the land beside it, and sparks
    // (the print's only where it has paper: the sea off a hidden coast is hidden too, and burned with nothing on it)
    if (printed) front *= pr.a;
    if (front > .002) {
      float flick = .7 + .3 * vnoise(g * 40. + vec2(t * 4., -t * 3.));
      float ember = exp(-px * px / 6.) * front * flick, glow = exp(-px * px / 400.) * front;
      c.rgb += vec3(1., .55, .15) * ember * 1.2 + vec3(1., .45, .12) * glow * .18 * (1. - paperA);
      c.a = max(c.a, max(ember, glow * .2));
      vec2 sp = g * 60. + vec2(0., t * 2.5); vec2 si = floor(sp), sf = fract(sp) - .5;
      float spark = step(.985, fhash(si + floor(t * 3.))) * (1. - smoothstep(.05, .15, length(sf))) * exp(-px * px / 900.) * front;
      c.rgb += vec3(1., .7, .3) * spark; c.a = max(c.a, spark);
    }
  }
  void fogOver(inout vec4 c, vec2 g, vec3 day, float fine){
    if (fogMode < .5) return;
    if (fogMode > 9.5) { parchment(c, g, day); return; }
    float m = fogMode;
    vec3 L = landAt(g); float shade = L.r, stand = (L.g - .5) * 2., high = L.b;
    if (m < 1.5) {
      // 1 Unpainted: the land as the bare zone map shows it, a model in parchment, its slopes gently lit, inked at its edge
      float h = softly(g, .05), e = softly(g, .16);
      if (h < .003 && e < .003) return;
      float grain = texture(drift, g * 2.3).r - .5, sh = ((shade - .5) * .5 + clamp(stand, -.3, .3) * .35) * (1. - .7 * smoothstep(140., 420., tile));      // (close by, the slopes' samples showed as steps)
      vec3 paper = vec3(.80, .71, .55) * (.88 + sh) + grain * .05;
      over(c, day * paper, h * .95);
      float ink = smoothstep(.12, .5, e) * (1. - smoothstep(.5, .88, e));
      over(c, day * vec3(.33, .24, .15), ink * .55);
      return;
    }
    if (m < 2.5) {
      // 2 Fog bank: a sea of cloud lying on the land not seen, as from high above. Its top is heaps of cloud (puffs, smooth
      // noise of the shader's own: a picture's noise tiled and streaked), lit by a sun in the north-west, warm white where
      // it falls and cool blue in shade; its edge follows the heaps, so it is a cloud's edge, never a see-through fade;
      // peaks stand out of it, clean, and throw their shadows on it; it drifts, its heaps carried out of the hidden land
      // towards its edges and down the slopes, and past its edge loose puffs drift off it and melt away
      vec2 p = g + vec2(0., .06);
      // a reveal under way here: the fog burns off along a front, lit at its edge and rising off the land as it goes
      float front = frontAt(p), after = afterAt(g);
      front = max(front, (frontAt(p + vec2(.07, .04)) + frontAt(p - vec2(.07, .04))) * .5);
      p.y += front * .06;
      vec2 uvp = p / fogWorld;
      float hs = softly(p, .12), hw = softly(p, .5), nearby = textureLod(veil, uvp, 5.).r;
      if (hs < .003 && nearby < .02 && after < .003) return;
      float far = 1. - smoothstep(22., 70., tile), close = smoothstep(150., 600., tile);
      // a zone never entered lies deeper under it: taken broadly, as the zones' shapes are coarse
      float deep = 0.;
      for (int k = 0; k < 6; k++) { float an = float(k) * 1.0472; deep += freshAt(p + vec2(cos(an), sin(an)) * .5); }
      deep = deep / 6.;
      // where the land stands out of it: how far it rises over the land round it, taken over two small rings (so a lone
      // bump never comes out alone), and whole ranges over a wide ring of the land (not the sea) round them
      vec3 Lp = landAt(p); float n0 = texture(drift, p * 2.2 + 4.).r, lift = .07 * (1. - smoothstep(110., 320., tile));
      float stand = Lp.g * 2.;
      for (int k = 0; k < 6; k++) {
        float an = float(k) * 1.0472 + .5; vec2 d = vec2(cos(an), sin(an));
        stand += smoothly(land, (p + d * .07) / fogWorld).g + smoothly(land, (p + d.yx * vec2(-1., 1.) * .14) / fogWorld).g * .75;
      }
      stand = stand / 12.5 - .5;
      float ridge = smoothstep(.08 + lift, .22 + lift, stand + (n0 - .5) * .10);
      float ring = 0., ringW = .001;
      for (int k = 0; k < 6; k++) { float an = float(k) * 1.0472 + .3; vec4 r = smoothly(land, (p + vec2(cos(an), sin(an)) * 1.3) / fogWorld); ring += r.b * r.a; ringW += r.a; }
      ridge = max(ridge, smoothstep(120., 190., (Lp.b - ring / ringW) * 1020. + (n0 - .5) * 30.) * smoothstep(.05, .15, stand)) * (1. - .2 * deep);
      // (solid till a peak does break out: thinned by every hill under it, a ring of them showed through as a grey ring)
      float out_ = smoothstep(.36, .86, ridge + (texture(drift, p * .9 + 7.).r - .5) * .22);
      // the way it runs: out of the hidden land towards its edges (the mask's slope, taken broadly from its mipmaps), down
      // the land's slopes, and a little before the wind
      vec2 tx = 12. / vec2(textureSize(veil, 0));
      vec2 gH = vec2(textureLod(veil, uvp + vec2(tx.x, 0.), 4.).r - textureLod(veil, uvp - vec2(tx.x, 0.), 4.).r,
                     textureLod(veil, uvp + vec2(0., tx.y), 4.).r - textureLod(veil, uvp - vec2(0., tx.y), 4.).r);
      vec2 gL = vec2(smoothly(land, (p + vec2(.25, 0.)) / fogWorld).b - smoothly(land, (p - vec2(.25, 0.)) / fogWorld).b,
                     smoothly(land, (p + vec2(0., .25)) / fogWorld).b - smoothly(land, (p - vec2(0., .25)) / fogWorld).b);
      vec2 flow = -gH / (length(gH) + .08) * .6 - gL / (length(gL) + .02) * .25 + vec2(.30, .11);
      // its top: big heaps carried along the flow, smaller ones on them going before the wind, the finest only close by
      int sizes = 1 + int(2.5 * smoothstep(50., 450., tile)), oct = 2 + int(3.5 * smoothstep(40., 700., tile));
      vec2 wind = vec2(t * .03, t * .011);
      float e = mix(.05, .015, close);
      vec3 H = vec3(0.);      // its height here, a little east, a little south
      for (int k = 0; k < 3; k++) {
        vec2 q = p + (k == 1 ? vec2(e, 0.) : k == 2 ? vec2(0., e) : vec2(0.));
        H[k] = heaps(q * 2.2, sizes, wind * 2.2) * .85 + puffs((q - wind) * 3. + 9.1, 2) * .15;
      }
      vec3 nrm = normalize(vec3(-(H.y - H.x) / e * .13, -(H.z - H.x) / e * .13, 1.)), sun = normalize(vec3(-.5, -.62, .62));
      float sunny = smoothstep(.0, 1., dot(nrm, sun) * .9 + .2), crease = smoothstep(.08, .5, H.x);
      // (from far off the domes are only a speckle: there the top is smooth, lit by its broad swell alone)
      float calm = smoothstep(.0, 1., far + (1. - smoothstep(40., 110., tile)) * .6);
      if (calm > .01) {
        // broad soft swells instead, lit the same way: so from far off it is still a sea of cloud, not a flat white
        vec2 bq = (p - wind * .5) * .55; float bE = .25;
        float b0 = puffs(bq, 3), bx = puffs(bq + vec2(bE * .55, 0.), 3), by = puffs(bq + vec2(0., bE * .55), 3);
        vec3 bn = normalize(vec3(-(bx - b0) / bE * 1.6, -(by - b0) / bE * 1.6, 1.));
        sunny = mix(sunny, smoothstep(.0, 1., dot(bn, sun) * .9 + .22), calm * .9);
        crease = mix(crease, mix(.82, 1., smoothstep(.3, .7, b0)), calm * .9);
      }
      // how thick it lies: thicker the further in, swelling and drawing back slowly; and its edge where the heaps fall
      // below that, so it is scalloped as a cloud's is
      float swell = puffs(p * .35 - vec2(t * .006, t * .003), 2);
      float D = hs * (.55 + .45 * hw) * (1. + .3 * deep) * (.78 + .44 * swell) * (1. - out_);
      // (and close by, the finest puffs fray it into wisps)
      float fray = close > 0. ? (puffs((p - wind * 1.6) * 11. + 3.3, 3) - .5) * .30 * close : 0.;
      float edgeAt = D + (H.x - .45) * mix(.7, .25, far) + fray;
      float a = smoothstep(.20, .54, edgeAt) * .98;
      // and just past its scalloped edge it thins out over a little way, a bright haze, never a grey veil
      float halo = smoothstep(.04, .30, edgeAt) * (1. - smoothstep(.20, .54, edgeAt)) * .32;
      // its colour: the heaps in sun and shade, darker in the creases; thin at its edge it lets the light through, whiter;
      // and the shadows of the peaks standing out of it fall on it, south-east of them
      vec3 col = mix(vec3(.71, .76, .86), vec3(1., .985, .96), sunny) * mix(.80, 1., crease);
      col += (1. - smoothstep(.22, .55, edgeAt)) * .06;
      // (only from peaks that do stand out of it: a ring of hills under it showed as a grey ring)
      float peakShade = smoothstep(.25, .85, smoothstep(.08 + lift, .22 + lift, smoothly(land, (p + vec2(-.11, -.09)) / fogWorld).g - .5)) * (1. - out_);
      col *= 1. - .09 * peakShade;
      // the reveal: the fog's edge lit like the sunny side of a cloud as the front reaches it, thicker for a moment as it
      // banks up; and behind the front the land warm with the light that broke through, cooling as the reveal ends
      col = mix(col, vec3(1., .96, .86), smoothstep(.0, .7, front) * .75);
      a = min(.98, a + front * .25 * (1. - a));
      // past its edge, loose puffs drifting off it along the flow, melting away as they go
      float loose = smoothstep(.05, .5, nearby) * (1. - smoothstep(.15, .5, hs)) * (1. - .7 * far);
      if (loose > .01) {
        float lp = carriedPuffs(p * 3.2 + 4.4, flow * 3.2, 3);
        float dryHere = smoothly(land, p / fogWorld).a;      // (over the dark sea they only showed as grey smudges)
        over(c, day * mix(vec3(.86, .89, .94), vec3(.98, .98, .985), lp), smoothstep(.56, .80, lp) * loose * .5 * dryHere);
      }
      over(c, day * vec3(.95, .96, .975), halo * (1. - a));
      over(c, day * col, a);
      float warm = after * (1. - a);
      c.rgb += vec3(1., .86, .62) * warm * .24;
      c.a = max(c.a, warm * .09);
      return;
    }
    if (m < 3.5) {
      // 3 Haze: the land still shows, faded and blue as if far off; the hollows fill, the ridges stay clearer
      float h = softly(g, .14);
      if (h < .003) return;
      float valley = clamp(-stand * 2.5 + .45, 0., 1.), n = billow(g * 2.2, fine);
      float a = h * (.42 + .38 * valley + (n - .5) * .25);
      over(c, day * (vec3(.70, .76, .83) + (shade - .5) * .08), clamp(a, 0., .9));
      return;
    }
    if (m < 4.5) {
      // 4 Dusk: what isn't known lies in shadow, its shapes only just showing, with a warm light at the edge of the known
      float h = softly(g, .12), wide = softly(g, .45);
      if (h < .003 && wide < .003) return;
      float n = billow(g * 1.2, fine);
      vec3 dark = vec3(.10, .12, .17) * (.55 + 1.1 * shade) + (n - .5) * .04;
      over(c, dark, h * .82);
      float rim = smoothstep(.0, .35, wide) * (1. - smoothstep(.35, .9, h));
      c.rgb += vec3(1., .74, .40) * rim * .16 * (1. - c.a * .6);
      c.a = max(c.a, rim * .10);
      return;
    }
    // 5 Cloud deck: a slab of cloud floating over the land not seen, its shadow cast on the land beside it, its south
    // face seen in shade under its lit top
    if (m < 5.5) {
    float lo = .22, hi = .46, top = softly(g + vec2(0., hi), .18), body = top;
    for (int k = 0; k < 3; k++) body = max(body, softly(g + vec2(0., lo + (hi - lo) * float(k) / 3.), .18));
    float shadow = softly(g - vec2(.34, .06), .3);
    if (shadow < .003 && body < .003) return;
    vec2 p = g + vec2(0., hi);
    float n = billow(p * 1.4, fine), lit = clamp((n - billow(p * 1.4 - vec2(.05, .05), fine)) * 2.6, -1., 1.);
    float ta = smoothstep(.28, .6, top * (.7 + .5 * n)), ba = smoothstep(.28, .6, body * (.7 + .5 * n));
    over(c, vec3(.03, .05, .09) * day, shadow * (1. - ba) * .62);
    over(c, day * (vec3(.62, .66, .74) + (n - .5) * .1), ba * .95);
    float n2 = billow(p * 3.4 + 7., fine);
    over(c, day * (vec3(.84, .87, .91) + (n - .5) * .30 + (n2 - .5) * .12 + lit * .20), ta * .97);
    return;
    }
    if (m < 6.5) {
      // 6 After Civilization V: soft painted clouds over the unknown, its edge stepping along a grid of hexes
      float s = .22, e = s * .28, H = hexHid(g, s) * 2.;
      for (int k = 0; k < 6; k++) { float an = float(k) * 1.0472 + .5236; H += hexHid(g + vec2(cos(an), sin(an)) * e, s); }
      H /= 8.;
      if (H < .003) return;
      vec2 q = g + vec2(t * .002, 0.), q2 = q - vec2(.04, .04);
      float n = billow(g * 1.1, fine), puff = texture(drift, q * .8).r, lump = texture(drift, q * 1.9 + 2.).r, body = n * .45 + puff * .35 + lump * .2;
      float lit = clamp((body - (billow((g - vec2(.05, .05)) * 1.1, fine) * .45 + texture(drift, q2 * .8).r * .35 + texture(drift, q2 * 1.9 + 2.).r * .2)) * 4.5, -1., 1.);
      float a = smoothstep(.30, .62, H + (body - .5) * .55);
      float tone = clamp(.42 + lit * .75 + (body - .5) * 1.1, 0., 1.);
      vec3 col = mix(vec3(.44, .52, .66), vec3(.97, .97, .98), tone * tone * (3. - 2. * tone));
      over(c, day * col, a * .96);
      return;
    }
    if (m < 7.5) {
      // 7 After Civilization VI: the unknown as an old map drawn in sepia on stained parchment, its heights in contour lines,
      // its shaded slopes hatched, the sea in a blue-grey wash with ripples, its edge melting into burnt paper
      float h = softly(g, .10);
      if (h < .003) return;
      float n = billow(g * 2., fine), a = smoothstep(.35, .62, h + (n - .5) * .45);
      float burn = smoothstep(.0, .25, a) * (1. - smoothstep(.25, .75, a));
      float z = L.b * 1020.; bool sea = false;
      float stain = smoothstep(.45, .75, texture(drift, g * .42 + 9.).r);
      vec3 paper = vec3(.87, .79, .62) + (texture(drift, g * .55).r - .5) * vec3(.22, .18, .10) + (texture(drift, g * 2.1 + 3.).r - .5) * .05 - stain * vec3(.10, .13, .16);
      vec3 col = sea ? mix(paper, vec3(.60, .68, .67), .55) : paper, ink = vec3(.30, .20, .12);
      float zs = texture(land, g / fogWorld + vec2(.0004, 0.)).b * 1020. * .5 + z * .5;      // (a little smoothed: the heights come in steps of 4 yards)
      float k = zs / 100., f = abs(fract(k + .5) - .5) / (fwidth(k) + 1e-4), line = (1. - smoothstep(.6, 1.6, f)) * smoothstep(20., 60., zs);
      float k5 = zs / 500., f5 = abs(fract(k5 + .5) - .5) / (fwidth(k5) + 1e-4), line5 = 1. - smoothstep(.9, 2.2, f5);
      float stroke = abs(fract((gl_FragCoord.x * .7 + gl_FragCoord.y) / 4.5) - .5);
      float hatch = (1. - smoothstep(.12, .24, stroke)) * smoothstep(.40, .22, shade) * (.6 + .4 * texture(drift, g * 3.).r);
      float ck = L.b * 255., coast = 1. - smoothstep(.5, 1.8, abs(ck - .5) / (fwidth(ck) + 1e-4));
      float ripple = sea ? step(.88, fract(g.y * 22. + (texture(drift, g * .8).r - .5) * 3.)) * .35 : 0.;
      col = mix(col, ink, clamp(line * .26 + line5 * .38 + hatch * .34, 0., .85));
      col = mix(col, vec3(.36, .22, .12), burn * .55);
      over(c, col * mix(vec3(1.), day, .6), a * .97);
      return;
    }
    if (m < 8.5) {
      // 8 After Heroes of Might and Magic III: a black shroud on a grid of squares, its edge ragged, with a dithered fringe
      float s = .16; vec2 cg = g / s - .5, i = floor(cg), f = fract(cg);
      float h00 = step(.5, hidden((i + .5) * s)), h10 = step(.5, hidden((i + vec2(1.5, .5)) * s)), h01 = step(.5, hidden((i + vec2(.5, 1.5)) * s)), h11 = step(.5, hidden((i + 1.5) * s));
      float F = mix(mix(h00, h10, f.x), mix(h01, h11, f.x), f.y);
      if (F < .003) return;
      float jag = hash(floor(g / s * 7.)) - .5, a = step(.5 + jag * .55, F);
      float fringe = step(.22 + jag * .3, F) * (1. - a) * step(.5, fract(dot(floor(gl_FragCoord.xy), vec2(.5))));
      over(c, vec3(0.), max(a, fringe * .85));
      return;
    }
    // 9 After Heroes of Might and Magic V: a dark smoke over the unknown, slowly rolling, lit faintly at its edge
    float h = softly(g, .2);
    if (h < .003) return;
    vec2 p = g + vec2(t * .004, t * .0015);
    float n = billow(p * 1.8, fine), w = texture(drift, p * 4.5 - vec2(t * .006, 0.)).r;
    float a = smoothstep(.22, .58, h + (n - .5) * .5 + (w - .5) * .15);
    vec3 col = vec3(.035, .04, .06) + vec3(.10, .11, .15) * smoothstep(.45, .8, n) + vec3(.05, .05, .07) * (w - .5);
    float edge = smoothstep(.0, .4, a) * (1. - smoothstep(.4, .9, a));
    over(c, col + vec3(.18, .20, .27) * edge * n, a * .97);
  }
`;
