// The Maelstrom, in the open sea between the continents: a funnel in the moving water, drawn by seaflow.js in its own
// graphics context after the sea's tiles. It is the same water: seaflow.js turns its waves into the spin on the way in, and
// here its live square of waves is wound into a spiral and run down the throat, with the same light on it. Whole numbers of
// the square go round, each ring of them half the size of the one outside it, so it runs in for ever and never stretches or
// starts over. The map leans, so each pixel follows its line of sight down to the water and the near lip hides part of the
// hole. Over it go foam (the game's own, whirl.py), spray, banks of storm mist, and lightning.
"use strict";
const WHIRL = { x: 29300, y: 15700, r: 1950 };                         // the eye and the funnel's radius, in the viewer's picture pixels
const WHIRL_LOOK = { speed: 1, depth: 1, waves: 1, foam: 1.12, storm: 1, glow: .3 };

// How the Maelstrom comes to be, from calm sea (p = 0) to all of it (p = 1), over WHIRL_OPENS milliseconds. grown: its size; seen: how much of
// its water shows; from: only the water further out than this; hue: its own colour, over the sea's; depth: the hole's; mist: how
// thick the storm lies, which gathers where it is and is never wound in; turn: seconds its water is behind, so that it races
// round at first and settles; struck: when the first lightning falls. All of p = 1 is the Maelstrom as it always is
const WHIRL_OPENS = 7000;
const WHIRL_OPENINGS = {
  // a dimple in the calm sea that spins open, and the storm gathers over it
  opens: { struck: .90, at: (p, on, sink) => ({ grown: .14 + .86 * on(0, .74), seen: on(0, .12), from: -9, hue: on(.02, .5), depth: sink(.10, .66), mist: on(.42, .97), turn: 16 * (1 - p) ** 3 }) },
  // foam from far out runs in along the spiral until it meets, and the middle gives way
  drawn: { struck: .95, at: (p, on, sink) => ({ grown: 1, seen: on(0, .10), from: p < .56 ? 2.7 - 3.9 * on(0, .56) : -9, hue: on(.30, .72), depth: sink(.44, .86), mist: on(.55, 1), turn: 22 * (1 - p) ** 3 }) },
  // the storm gathers over a calm sea, lightning strikes, and the sea falls in under it
  struck: { struck: .46, at: (p, on, sink) => ({ grown: .22 + .78 * on(.46, .86), seen: on(.46, .54), from: -9, hue: on(.46, .72), depth: sink(.47, .84), mist: on(0, .42), turn: 15 * (1 - on(.40, 1)) ** 2 }) },
};
function whirlOpening(p) {
  const on = (a, b) => { const v = Math.max(0, Math.min(1, (p - a) / (b - a))); return v * v * (3 - 2 * v); };
  const sink = (a, b) => on(a, b) + .14 * Math.sin(Math.PI * on(a + (b - a) * .55, Math.min(1, b + .14)));        // (a little too deep, and back)
  return p >= 1 ? { grown: 1, seen: 1, from: -9, hue: 1, depth: 1, mist: 1, turn: 0 } : WHIRL_OPENINGS[WHIRL_LOOK.opening || "opens"].at(p, on, sink);
}

// seaflow.js's textures 1 (the waves; square is the layer kept for this) and 2 (lace and cloud) are used, and 8, 9 and
// 11 are this one's; the square's corner is attribute 0, as there
function seaWhirl(gl, base, square, changed) {
  // built in the background where the browser can: the largest takes seconds, and the map mustn't wait for it
  const aside = gl.getExtension("KHR_parallel_shader_compile"), builds = [];
  function program(vs, fs) {
    const b = { g: gl.createProgram(), u: {}, done: false, parts: [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]].map(([kind, text]) => { const s = gl.createShader(kind); gl.shaderSource(s, text); gl.compileShader(s); return s; }) };
    for (const s of b.parts) gl.attachShader(b.g, s);
    gl.bindAttribLocation(b.g, 0, "p"); gl.linkProgram(b.g); builds.push(b); return b;
  }
  let failed = false, waiting = true;
  function built() {
    if (failed || !waiting) return !failed;
    if (aside && !builds.every(b => gl.getProgramParameter(b.g, aside.COMPLETION_STATUS_KHR))) return false;
    for (const b of builds) {
      if (!gl.getProgramParameter(b.g, gl.LINK_STATUS)) { console.error("whirl", gl.getProgramInfoLog(b.g), ...b.parts.map(s => gl.getShaderInfoLog(s))); failed = true; return false; }
      for (let i = gl.getProgramParameter(b.g, gl.ACTIVE_UNIFORMS); i--;) { const n = gl.getActiveUniform(b.g, i).name; b.u[n.replace("[0]", "")] = gl.getUniformLocation(b.g, n); }
    }
    waiting = false; return true;
  }
  const FS = `#version 300 es
  precision highp float; precision highp sampler2DArray; out vec4 o;
  uniform sampler2DArray waves; uniform sampler2D foams, foam, churn, cloud; uniform vec4 sky; uniform float low;
  uniform vec2 eye; uniform float R, high, yards, t, strong, fine, depth, steep, froth, storm, glow, flash; uniform vec3 sea; uniform vec2 bolt[9], fork[5]; uniform float line, reach, glowing, seen, from, hue;   // eye and R: on the canvas, in its pixels; yards: the funnel's radius
  const float TAU = 6.2831853, P = .36, C = .8191520, TAN = .7002075;     // P: how fast the spirals run in
  // the water's height at r (the funnel's radius is 1): a wide bowl, then the throat
  float H(float r){ float b = max(0., 1. - r); return -depth * (.30 * b * b + .62 * exp(-r * r / .030) + .16 * exp(-r * r / .16)); }
  // a repeating picture wound into the spiral. n: how many go round, and its lean; go: how far the water has turned
  vec2 wind(vec2 q, vec2 n, float go){
    float th = atan(q.y, q.x), l = log(max(length(q), .004));
    return (vec2(n.x * th + n.y * l, n.y * th - n.x * l) - vec2(n.x - n.y * P, n.y + n.x * P) * go) / TAU;
  }
  vec4 wound(sampler2D s, vec2 q, vec2 n, float go, float px){ return textureLod(s, wind(q, n, go), max(0., log2(px * length(n) / (TAU * max(length(q), .004) * R)) + .2)); }
  float lum(vec3 c){ return dot(c, vec3(.3, .59, .11)); }
  // the water turns faster the nearer the eye: four speeds, one passing into the next, the furthest hardly moving
  const vec4 TURN = vec4(.012, .042, .12, .30);
  void bands(float r, out float a, out float b, out float k){
    float x = r > 1.2 ? smoothstep(2.9, 1.3, r) : r > .52 ? 1. + smoothstep(1.10, .62, r) : 2. + smoothstep(.46, .20, r); int i = min(int(x), 2); a = TURN[i]; b = TURN[i + 1]; k = x - float(i);
  }
  // The sea's own waves in the spiral: slopes across and down the map, height, and how pinched a crest is, as seaflow.js has
  // them. The squares are of the sizes that are good ones on the screen at this zoom and this far out, as the sea's are
  const vec2 LEAN = vec2(4., -2.);                                      // turns the square's wind in towards the eye, so crests lie along the spiral
  vec4 water(vec2 q){
    float r = max(length(q), .02), x = max(0., log2(TAU * r * R / (length(LEAN) * fine))), J = floor(x), f = x - J, a, b, k; bands(length(q), a, b, k); vec4 s = vec4(0.);
    float even = 1. / sqrt(k * k + (1. - k) * (1. - k)); vec2 turn = vec2(LEAN.x - LEAN.y * P, LEAN.y + LEAN.x * P) * t / TAU, still = wind(q, LEAN, 0.);
    for (int i = 0; i < 8; i++) {                                         // four sizes, each at the two speeds it lies between
      int n = i & 3; float oct = J + 1. - float(n), w = (n == 0 ? f * .75 : n == 3 ? (1. - f) * .75 : .75) * (i < 4 ? 1. - k : k) * even; if (oct < 0. || w < .01) continue;
      float times = exp2(oct); vec2 uv = (still - turn * (i < 4 ? a : b)) * times + oct * vec2(.37, .61);
      s += w * (textureLod(waves, vec3(uv, float(${square})), max(0., log2(256. * length(LEAN) * times / (TAU * r * R)))) - .5) * 6.;
    }
    vec2 e = q / r, l = normalize(LEAN); float round_ = l.x * s.x + l.y * s.y, out_ = l.y * s.x - l.x * s.y;
    return vec4(e * out_ + vec2(-e.y, e.x) * round_, s.zw);
  }
  float froths(vec2 q, float k, float go){ return smoothstep(.27, .72, lum(wound(foam, q, vec2(3., -3.) * k, go, 1024.).rgb)); }
  float foamy(vec2 q, float k){ float a, b, w; bands(length(q), a, b, w); return mix(froths(q, k * 2., t * a), froths(q, k, t * b), w); }
  float arms(vec2 q){                                                     // the broad arms, slowly turning
    float a = atan(q.y, q.x) + log(max(length(q), .01)) / P, v = .5 + .5 * cos(3. * a - t * .42), u = .5 + .5 * cos(5. * a - t * .6 + 1.); return v * sqrt(v) * .92 + u * u * .34;
  }
  float puffs(vec2 q, float go){ return wound(foams, q, vec2(3., -1.), go, 256.).g * .6 + wound(foams, q, vec2(8., -3.), go, 256.).g * .4; }
  // Great slow swells winding in from far out, which tie the funnel to the sea: their slope (across and down) and height
  vec3 swells(vec2 q, float rag){
    float r = max(length(q), .05), ph = 5. * (atan(q.y, q.x) + log(r) / .46) - t * .20 + (rag - .5) * 3.4, tall = smoothstep(3.7, 1.35, r) * smoothstep(.30, .85, r) * (.45 + 1.1 * rag);
    vec2 e = q / r; return vec3((vec2(-e.y, e.x) + e / .46) * 5. / r * -sin(ph) * exp(cos(ph) - 1.) * tall * .042, exp(cos(ph) * 1.4 - 1.4) * tall);
  }
  float segment(vec2 p, vec2 a, vec2 b){ vec2 d = b - a; return length(p - a - d * clamp(dot(p - a, d) / dot(d, d), 0., 1.)); }
  void main(){
    vec2 flat_ = (vec2(gl_FragCoord.x, high - gl_FragCoord.y) - eye) / R * vec2(1., 1. / C), q = flat_; float z = 0.;
    if (length(flat_ - vec2(0., .35)) > reach + .35) discard;
    if (length(flat_ - vec2(0., .35)) < 1.4) {                              // down the line of sight to the water
      vec2 lip = flat_; if (length(flat_) < .6) lip.y += (textureLod(waves, vec3(wind(flat_, LEAN * 4., t * TURN.w), float(${square})), 0.).z - .5) * .03 * steep;     // (waves run along the lip)
      float a = 0., b = 0.; bool hit = false;
      for (int i = 1; i <= 44; i++){ b = -float(i) / 44. * depth * 1.12; if (b <= H(length(lip + vec2(0., b * TAN)))) { hit = true; break; } a = b; }
      if (hit) for (int i = 0; i < 7; i++){ float m = (a + b) * .5; if (m <= H(length(lip + vec2(0., m * TAN)))) b = m; else a = m; }
      z = b; q = lip + vec2(0., z * TAN); if (length(q) > 1.) { z = 0.; q = flat_; }
    }
    float r = length(q), deep = clamp(-z / max(depth, .01), 0., 1.) * smoothstep(0., 1., depth), hole = smoothstep(0., .7, depth), in_ = smoothstep(2.7, .70, r); vec2 n = q / max(r, .001);
    vec4 all_ = vec4(0.); float sheet = 0.; vec3 lit_ = vec3(0.);           // what is laid on the map: its colour, and how much of the map it hides
    if (r < reach) {
      vec4 w = water(q); float rag = puffs(q, t * .03); vec3 big = swells(q, rag); float rough = steep * mix(1., 1.75, in_) * (1. - .55 * deep);
      float slope = dot(w.xy, vec2(.80, .60)) * rough, up = max(slope, 0.), down = max(-slope, 0.);            // the sun is in the north-west, as over the sea
      // colour: the map's own sea at the rim, teal down the bowl, near black in the throat
      vec3 body = mix(sea, vec3(.045, .265, .320), smoothstep(2.5, .50, r + (rag - .5) * .9 - big.z * .35) * .92 * hue); body = mix(body, vec3(.006, .030, .048), smoothstep(.22, .86, deep)); body *= 1. - .16 * storm * in_;
      float dH = (H(r + .01) - H(r - .01)) / .02; vec3 L = normalize(vec3(-.58, -.44, .68));
      float side = clamp(dot(normalize(vec3(-n * dH * .8, 1.)), L) / .68, .42, 1.75), sun = mix(1., side, smoothstep(1.05, .85, r)) * clamp(1. + dot(big.xy, vec2(.80, .60)) * 1.9, .45, 1.8);
      // the waves' light as seaflow.js has it, on the slope they are on
      vec3 add = vec3(.50, .68, .80) * up * up * .034 * strong + vec3(.10, .34, .32) * smoothstep(.4, 2.4, w.z * rough) * .12 * strong + vec3(.20, .42, .48) * up * .050 * in_;
      vec3 c = (body * (1. - clamp(down * mix(.085, .20, in_) * strong, 0., .75)) + add * (1. - .35 * storm * in_)) * sun;
      // foam: broad arms winding in, streaks on them that ride the waves, a churned ring about the throat, and crests that break
      vec2 at = q + w.xy * .0030 * r * smoothstep(.15, .7, r); float wave = arms(q), ring = exp(-pow((r - .25) / .085, 2.)) * hole, f = foamy(at, 1.), g = foamy(at * mat2(.8, .6, -.6, .8), 2.);
      float where = clamp((wave * 1.02 + .10) * smoothstep(2.9, .75, r) * mix(1., .55 + .7 * rag, smoothstep(.8, 1.6, r)) + big.z * .22 * smoothstep(3.4, 1.6, r) + ring * .70 + .10 * clamp(w.z * rough, -1., 1.5) * smoothstep(1.7, .9, r), 0., 1.) * froth;
      float white = smoothstep(1. - where * .90, 1.62 - where * .80, f * .95 + g * .34) + where * where * .15;
      white = max(white, ring * smoothstep(.30, .72, lum(wound(churn, at, vec2(5., 0.), t * .36, 512.).rgb)) * .55 * froth);
      white = max(white, smoothstep(1.35, 2.5, w.z * .74 + .25 * w.w + big.z * .5) * smoothstep(.30, .10, deep) * smoothstep(.25, .8, texture(foams, q * R / fine * 2.).r) * .75 * strong * froth);
      white = clamp(white, 0., 1.) * smoothstep(.95, .38, deep) * smoothstep(3.6, 1.6, r);
      vec3 foamLit = vec3(.74, .86, .88) * clamp(.42 + .52 * sun + .06 * slope, .30, 1.15) * (1. - .28 * storm);
      c = mix(c, foamLit, white * .88);
      // sparkles, where the sun gets past the storm
      c += vec3(1., .95, .84) * smoothstep(2.2, 3.4, slope + .4 * w.w) * .25 * strong * strong * sun * (1. - .6 * storm) * (1. - deep);
      // a glow from below, up the throat's walls and through the thin of the foam
      float beat = .88 + .12 * sin(t * .9), low = smoothstep(.30, 1., deep);
      c += vec3(.10, .85, .78) * glow * beat * (low * .62 * (1. + .25 * w.z) + exp(-r * r / .10) * .22 * hole + white * exp(-r * 2.6) * .55 + smoothstep(.45, 1., wave) * (.25 + .9 * f) * smoothstep(1.15, .30, r) * smoothstep(.35, 1., glow) * .50);
      // spray standing over the throat
      vec2 m = flat_ + vec2(0., .07 * TAN); float mist = exp(-dot(m, m) / .085) * smoothstep(.36, .80, wound(foams, m, vec2(3., -2.), t * .34, 256.).g);
      c = mix(c, mix(vec3(.68, .78, .81), vec3(.45, .95, .90), min(glow * .7, 1.)) * (1. - .25 * storm), mist * .32 * min(froth, 1.2) * hole);
      // lightning on the water: a wash of it, and hard on the sides of the waves that face the bolt
      sheet = smoothstep(3.5, 1.5, r + (rag - .5) * 1.1); float over_ = white * .88 * (1. - sheet); lit_ = c * sheet + foamLit * over_; sheet += over_; float there = seen * smoothstep(from - .7, from + .7, r + (rag - .5) * 1.4); lit_ *= there; sheet *= there;   // (past the rim only its foam lies on the sea)
      // Lightning on the water, far past the rim: all of it brightens, the sides of the waves that face the bolt most, the foam white.
      // It is light added, so it falls on the open sea and the map as well as on the funnel
      if (flash > .004) {
        vec2 to = bolt[4] - q; float d = 9.; for (int i = 0; i < 8; i++) d = min(d, segment(q, bolt[i], bolt[i + 1])); float all_ = length(to);
        float near = (1. / (1. + d * d * 9.) + .34 / (1. + all_ * all_ * .55)) * smoothstep(reach, reach * .45, r), face = dot(w.xy + big.xy * 2., -to / max(all_, .15)) * mix(.7, 1., in_), into_ = max(dot(n * dH, -to / max(all_, .15)), 0.) * smoothstep(1., .9, r);
        vec3 more = flash * near * (vec3(.10, .17, .27) + c * vec3(1.15, 1.2, 1.35) + vec3(.48, .60, .78) * smoothstep(.1, 2.6, face) * .80 + vec3(.80, .88, 1.) * white * .80 + vec3(.20, .29, .42) * min(into_, 1.4));
        lit_ += (1. - exp(-more * 1.7)) * (1. - lit_ * .6);                 // (it nears white and never burns out flat)
      }
    }
    if (storm > .01) {
      // the clouds' shadow on the sea: the clouds' own picture, moved to where the sun throws it, and softened
      vec2 at = (flat_ + vec2(-.035, -.05) - sky.xy) / sky.zw; float shade = storm * low * .26 * (textureLod(cloud, at, 2.5).a * .6 + textureLod(cloud, at, 4.).a * .4);
      shade = 1. - (1. - shade) * (1. - .08 * storm * smoothstep(3.6, 1.2, r)); lit_ *= 1. - shade; sheet = 1. - (1. - sheet) * (1. - shade);
      float struck = 0.;
      if (line > .01) {                                                     // the bolt and its fork, bent small and smaller, thinner towards its end; the clouds go over it
        vec2 up = flat_ + vec2(0., .10 * TAN); float k = 9.; vec2 e = up; for (int i = 0; i < 3; i++) { float g = 1.6 * exp2(float(i) * 1.3); e += (vec2(textureLod(foams, up * g + bolt[2], 0.).g, textureLod(foams, up.yx * g + bolt[5], 0.).g) - .5) * .10 / exp2(float(i) * 1.1); }
        for (int i = 0; i < 8; i++) k = min(k, segment(e, bolt[i], bolt[i + 1])); for (int i = 0; i < 4; i++) k = min(k, segment(e, fork[i], fork[i + 1]) * 1.8 + .001); float wide = max(.0042 * smoothstep(.1, 1.1, length(up)), .75 / R);
        float b = min(line * 1.3, 1.) * smoothstep(wide * 1.8, wide * .4, k) + line * (.50 * exp(-k / .020) + .16 * exp(-k / .09)); lit_ += vec3(.85, .92, 1.) * b; sheet = max(sheet, min(b, 1.)); struck = b;
      }
      lit_ = min(lit_, vec3(1.)); vec4 cl = texture(cloud, (flat_ - sky.xy) / sky.zw) * storm * low; lit_ = lit_ * (1. - cl.a) + cl.rgb; sheet = 1. - (1. - sheet) * (1. - cl.a); lit_ += vec3(.85, .92, 1.) * struck * cl.a * .75;     // (the bolt shows through the mist it runs in)
      if (glowing > .004) { vec2 at = (flat_ - sky.xy) / sky.zw; vec3 halo = max(textureLod(cloud, at, 3.).rgb * .5 + textureLod(cloud, at, 5.).rgb * .8 - .16, 0.); lit_ += halo * vec3(.75, .90, 1.1) * min(glowing, 1.) * .60 * storm * low * (1. - .6 * cl.a); }     // the lit cloud glows in the wet air round it
    }
    o = vec4(lit_, clamp(sheet, 0., 1.));
  }`;
  // --- the storm: banks of mist lying on the sea, made as Zephras Isle's is (islefog.js: its noise, its torn wisps, its colour), so
  // that the two are the same air. Drawn on a small picture of its own, which the sea's pass lays over the water
  const SKY = [-2.9, -3.1, 5.8, 5.9], FLAT = "#version 300 es\nin vec2 p; void main(){ gl_Position = vec4(p * 2. - 1., 0., 1.); }";       // the part of the sea it covers: corner and size, in the funnel's radii
  const CLOUD = `#version 300 es
  precision highp float; uniform vec4 sky; uniform vec2 size, spots[3]; uniform vec3 power; uniform float t, thick; out vec4 o;
  const float TILES = 3.81;                                             // game tiles in the funnel's radius: the noise is the isle's size
  float hash(vec2 p){ p = fract(p * vec2(123.34, 345.45)); p += dot(p, p + 34.345); return fract(p.x * p.y); }
  float vn(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*f*(f*(f*6.-15.)+10.); return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y); }
  const mat2 R = mat2(.8, .6, -.6, .8);
  // the same noise, slowly becoming something else as time (w) goes on. Slowly: quicker, or with eddies in it, mist turns to smoke
  float vn(vec2 p, float w){ float i = floor(w), f = w - i; return mix(vn(p + 37.17 * i), vn(p + 37.17 * (i + 1.)), f * f * (3. - 2. * f)); }
  float fbm(vec2 p, float w){ float s = 0., a = .5; for (int i = 0; i < 5; i++){ s += a * vn(p, w); p = R * p * 2.03 + 17.1; a *= .5; w = w * 1.18 + .31; } return s / .97; }
  float fbm3(vec2 p, float w){ float s = 0., a = .5; for (int i = 0; i < 3; i++){ s += a * vn(p, w); p = R * p * 2.03 + 9.7; a *= .5; w = w * 1.18 + .31; } return s / .875; }
  float billow(vec2 q){
    vec2 b = vec2(fbm3(q * .85 + vec2(40., 7.), t * .05), fbm3(q * .85 + vec2(9., 60.), t * .05 + .5)) - .5;
    return .72 * fbm(q * vec2(1.15, 1.6) + 1.5 * b + 3.1, t * .06) + .28 * fbm(q * vec2(3.6, 5.) + 3. * b + vec2(11., 2.), t * .09);
  }
  vec2 turned(vec2 p, float a){ float c = cos(a), s = sin(a); return vec2(c * p.x + s * p.y, c * p.y - s * p.x); }
  // the billows carried round, the inner fastest. Two layers take turns, each starting afresh while the other shows, and soon
  // enough that the turning leans them into the spiral and never smears them
  float carried(vec2 p){
    const float LONG = 9.; float r = max(length(p), .3), rate = .040 + .070 * smoothstep(2.2, .7, r), lean = .40 * log(r), a = t / LONG, n[2];
    for (int i = 0; i < 2; i++) { float f = fract(a + .5 * float(i)); vec2 q = turned(p, rate * LONG * (f - .5) + t * .045 - lean); n[i] = billow((q + q / r * .030 * LONG * (f - .5)) * TILES + 23.7 * float(i)); }      // (and drawn in a little towards the eye)
    float k = 1. - abs(2. * fract(a) - 1.); k = k * k * (3. - 2. * k); return .5 + (mix(n[1], n[0], k) - .5) / mix(1., sqrt(k * k + (1. - k) * (1. - k)), .5);     // (two laid together are flatter than one)
  }
  void main(){
    vec2 p = sky.xy + gl_FragCoord.xy / size * sky.zw + vec2(0., .035); float r = length(p); o = vec4(0.); if (r < .42 || r > 2.85) return;
    // how thick it lies: in two banks that follow the spiral, thinning away on every side
    vec2 q = turned(p, t * .050); float th = atan(q.y, q.x) + log(r) * 1.55, band = .5 + .5 * cos(2. * th + .7 * sin(th + 1.));
    // broad heaps of it roll through the banks quicker than the banks go round, so they swell, thin out and part
    float swell = fbm3(turned(p, t * .045) * TILES * .55 + vec2(5., 0.), t * .06), roll = fbm3(turned(p, t * .115) * 1.5 + vec2(21., 4.), t * .07);
    float D = 1.75 * smoothstep(.45, 1.15, r) * smoothstep(2.75, 1.15, r) * (.07 + .80 * band * band) * max(.35 + 1.10 * swell + 1.5 * (roll - .5), .08) * thick;
    if (D < .01) return;
    float n = carried(p), n_lit = carried(p - vec2(.05, .05) / TILES * 1.6);     // and a little to the north-west, for light
    float far = 1. - smoothstep(.05, .95, D), torn = clamp((n - .30 - .07 * far) / (.36 + .06 * far), 0., 1.); torn *= torn * (3. - 2. * torn) * .5 + .5;
    float full = clamp((D - .35) / 1., 0., 1.), a = pow(clamp(D / 1.15, 0., 1.), .70) * mix(torn, .55 + .45 * torn, full) * .84 * smoothstep(0., .22, D);
    // the isle's mist's colour; a storm's shade only where it lies thickest and in its hollows
    vec3 c = vec3(206., 217., 224.) / 255. * (.78 + .16 * a) + clamp((n - n_lit) * 2.6, -1., 1.) * vec3(.110, .098, .080); c *= 1. - vec3(.30, .25, .20) * full * smoothstep(.62, .36, n);
    // lightning in it: it glows from inside, thin parts through and through, and its billows stand out of its hollows
    if (power.x + power.y + power.z > .004) {
      float face = .30 + 1.15 * smoothstep(.30, .70, n); vec3 lit = vec3(0.);
      for (int k = 0; k < 3; k++) { vec2 to = spots[k] - p; float d = dot(to, to); lit += power[k] * (vec3(.72, .86, 1.) * 1.5 / (1. + d * 20.) * (.20 + .80 * face) + vec3(.60, .78, 1.) * .85 / (1. + d * 1.3) * face); }
      c = c * (1. - .45 * min(power.x + power.y, 1.)) + lit; c = min(c / (1. + max(0., max(c.r, max(c.g, c.b)) - .85) * .75), vec3(1.));          // (what is not lit falls darker beside it)
      a = min(1., a * (1. + .35 * min(dot(lit, vec3(.33)), 1.)));
    }
    o = vec4(c * a, a);
  }`;
  const bank = program(FLAT, CLOUD);
  const picture = gl.createTexture(), into = gl.createFramebuffer(); let wide = 0, tall = 0, drawn = -9, lit = false;
  // draws the storm's picture, for a funnel r canvas pixels in radius. Not twice for one moment
  function drawSky(r, t, power, spot, thick) {
    const flash = power[0] + power[1] + power[2];
    const w = Math.max(96, Math.min(1152, Math.round(r * SKY[2] / 1.7 / 32) * 32)), h = Math.round(w * SKY[3] / SKY[2]);
    if (w === wide && Math.abs(t - drawn) < .02 && thick === 1 && flash === 0 && !lit) return;
    gl.activeTexture(gl.TEXTURE11); gl.bindTexture(gl.TEXTURE_2D, picture); gl.bindFramebuffer(gl.FRAMEBUFFER, into);
    if (w !== wide || h !== tall) { gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null); for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v); wide = w; tall = h; }
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, picture, 0); gl.viewport(0, 0, w, h); gl.disable(gl.BLEND); gl.useProgram(bank.g); const u = bank.u;
    gl.uniform4f(u.sky, ...SKY); gl.uniform2f(u.size, w, h); gl.uniform2fv(u.spots, spot); gl.uniform1f(u.t, t); gl.uniform1f(u.thick, thick); gl.uniform3f(u.power, ...power); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.generateMipmap(gl.TEXTURE_2D); gl.activeTexture(gl.TEXTURE0); gl.enable(gl.BLEND); drawn = t; lit = flash > 0;
  }
  const g = program("#version 300 es\nin vec2 p; uniform vec4 box; void main(){ gl_Position = vec4(mix(box.xy, box.zw, p), 0., 1.); }", FS);
  const U = g.u, calm = matchMedia("(prefers-reduced-motion: reduce)"); let come = 0;
  ["foam", "churn"].forEach((name, i) => {
    const im = new Image(); im.crossOrigin = "anonymous";      // (the site keeps the pictures at another address)
    im.onload = () => {
      gl.activeTexture(gl.TEXTURE8 + i); gl.bindTexture(gl.TEXTURE_2D, gl.createTexture()); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, im); gl.generateMipmap(gl.TEXTURE_2D); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
      gl.activeTexture(gl.TEXTURE0); come++; changed();
    };
    im.src = `${base}${name}.jpg`;
  });
  // Lightning every few seconds. It starts in a bank of cloud (where CLOUD's band is fullest), which lights up from inside, and then
  // a bolt with a fork runs from there in towards the eye, strikes twice and dies away; one in three stays in the cloud. Never more
  // than two flashes in a second, and none for anyone who has asked for less movement. Gives the bolt's points, its fork's, how
  // much light falls on the water, how bright the bolt is, and the three lights in the cloud: where, and how strong
  // While it opens the first is a bolt at its own moment, and those after follow that one: ahead is how far on their clock then is
  const EVERY = 4.2, hash = (n, k) => { const v = Math.sin(n * 91.7 + k * 37.3) * 43758.5; return v - Math.floor(v); }; let ahead = 0;
  function lightning(t) {
    const every = EVERY, n = Math.floor((t + ahead) / every), h = k => hash(n, k);
    const start = (n + .14 + h(1) * .42) * every - ahead, d = t - start, inner = n % 3 === 1, pts = [], fork = [];
    const a = (h(2) < .5 ? -.24 : 3.48) - 1.55 * Math.log(1.45) + start * .050 + (h(7) - .5) * .5, b = a + .5 + h(3) * .5, at = (r, th) => [Math.cos(th) * r, Math.sin(th) * r];
    for (let i = 0; i < 9; i++) { const k = i / 8, [x, y] = at(1.45 - 1.0 * k, a + (b - a) * k); pts.push(x + (h(10 + i) - .5) * .17 * (i && 1), y + (h(30 + i) - .5) * .17 * (i && 1)); }
    const out = b + (h(5) < .5 ? -.55 : .5) + Math.PI; for (let i = 0; i < 5; i++) fork.push(pts[6] + Math.cos(out) * i * .11 + (h(50 + i) - .5) * .09 * (i && 1), pts[7] + Math.sin(out) * i * .11 + (h(60 + i) - .5) * .09 * (i && 1));
    const spots = [...at(1.45, a), ...at(1.72, a - .42), ...at(1.18, a + .40)];
    if (n < 0 || d < -.35 || calm.matches) return { pts, fork, flash: 0, line: 0, power: [0, 0, 0], spots };
    // the bank glows up in the third of a second before the strike, brightens with it, and the light runs along it as it fades
    const again = .32 + h(4) * .14, fall = (at, rate) => d < at ? 0 : Math.exp(-(d - at) * rate), full = .75 + .25 * h(6), cut = v => v < .006 ? 0 : v;
    const charge = d < 0 ? .38 * ((d + .35) / .35) ** 2 : 0, strike = Math.min(1, fall(0, 6) + .85 * fall(again, 3.6)) * full, flash = cut(strike * (inner ? .45 : 1));
    return { pts, fork, flash, line: inner ? 0 : Math.min(1, flash * flash * 1.5), spots, power: [charge + 1.0 * strike, charge * .4 + .9 * full * Math.max(fall(.05, 4.5), .9 * fall(again + .05, 3.)), charge * .25 + .8 * strike].map(cut) };
  }
  return {
    on: true, lightning, get ready() { return come === 2 && built(); },
    // drawn on the canvas, W by H; x, y the eye on it and r the radius, in its pixels; yards the radius on the ground; strong as seaflow.js's; p how far it has opened
    draw(W, H, x, y, r, yards, t, strong, sea, p = 1) {
      if (p <= 0) return;
      // (small: the shader counts in the funnel's radius, and the storm and its lightning are their full size from the start)
      const L = WHIRL_LOOK, T = t * L.speed, O = whirlOpening(p), small = O.grown, storm = L.storm * Math.min(1, O.mist * 3);
      if (p < 1) ahead = (.14 + hash(0, 1) * .42) * EVERY - T - (WHIRL_OPENINGS[L.opening || "opens"].struck - p) * WHIRL_OPENS / 1000 * L.speed;
      const { pts, fork, flash, line, power, spots } = lightning(T), reach = (flash + power[0]) * L.storm > 0 ? 6.5 : 3.7;
      const x0 = Math.max(0, x - reach * r), x1 = Math.min(W, x + reach * r), y0 = Math.max(0, y - reach * .87 * r), y1 = Math.min(H, y + reach * .87 * r);
      if (!this.on || !this.ready || x1 <= x0 || y1 <= y0) return;
      // close to, the view goes down through the mist and it thins to nothing
      const near = Math.max(0, Math.min(1, (r / this.sharp / WHIRL.r - .50) / .55)), low = 1 - near * near * (3 - 2 * near);
      if (storm > 0 && low > 0) { drawSky(r, T, power.map(v => v * storm), spots, O.mist); gl.viewport(0, 0, W, H); }
      gl.useProgram(g.g); gl.uniform1i(U.cloud, 11); gl.uniform4f(U.sky, ...SKY.map(v => v / small)); gl.uniform1f(U.low, low); gl.uniform1i(U.waves, 1); gl.uniform1i(U.foams, 2); gl.uniform1i(U.foam, 8); gl.uniform1i(U.churn, 9);
      gl.uniform4f(U.box, x0 / W * 2 - 1, 1 - y1 / H * 2, x1 / W * 2 - 1, 1 - y0 / H * 2); gl.uniform2f(U.eye, x, y); gl.uniform1f(U.R, r * small); gl.uniform1f(U.high, H); gl.uniform1f(U.yards, yards);
      gl.uniform1f(U.seen, O.seen); gl.uniform1f(U.from, O.from); gl.uniform1f(U.hue, O.hue);
      gl.uniform1f(U.t, T - O.turn); gl.uniform1f(U.strong, strong); gl.uniform1f(U.fine, 250 * this.sharp); gl.uniform1f(U.depth, L.depth * O.depth); gl.uniform1f(U.steep, L.waves); gl.uniform1f(U.froth, L.foam);
      gl.uniform1f(U.storm, storm); gl.uniform1f(U.glow, L.glow); gl.uniform1f(U.flash, flash * storm); gl.uniform1f(U.line, line * storm); gl.uniform1f(U.reach, reach / small); gl.uniform1f(U.glowing, Math.max(...power)); gl.uniform2fv(U.bolt, pts.map(v => v / small)); gl.uniform2fv(U.fork, fork.map(v => v / small)); gl.uniform3f(U.sea, ...sea.map(v => v / 255));
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    },
    sharp: 1                                                            // canvas pixels a screen pixel, set by seaflow.js
  };
}
