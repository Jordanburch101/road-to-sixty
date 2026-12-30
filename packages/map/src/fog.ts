// Fog of war over the parts of each zone's map a journey hasn't uncovered (#373; Jordan's pick is look 2, the fog
// bank, the others are the prototypes it was picked from). Its pictures are made by apps/web/scripts/relief/fog.py:
// fog.webp, each spot's discovery (the overlay or the road walked that uncovers it) and its zone's, how much an
// overlay covers it and the zone's shape; events.json, when each discovery was made; and land.webp, the land's
// slopes, how far a spot stands over the land about it, its height and where water is. night.ts notes the moment the
// journey's time passes each discovery (the reveals texture) and the fog lifts there, in billows, over REVEAL seconds.
// Drawn in the mists' own pass (mists.ts), over them.

// What the page sets: the look (0 none, 1 to 9), and the moment of the journey shown (Unix seconds; Infinity: its end).
export const fog = { mode: 0, time: Infinity, changed: () => {} };
export const REVEAL = 3.4;
export const FOG_LOOKS = ["Off", "Unpainted", "Fog bank", "Haze", "Dusk", "Cloud deck", "After Civ V", "After Civ VI", "After Heroes III", "After Heroes V"];

// The mask at its own size, worked out again when the journey's moment moves on and at every frame of a reveal: for
// each sample, how hidden it is, how much is being revealed there, and whether its zone is still unentered. (Worked out
// in the fog's own shader, at every one of its samples, it made a program the browser took for ever to build.)
export const MASK_F = `#version 300 es
  precision highp float; out vec4 o;
  uniform sampler2D fogs, reveals, drift; uniform float now;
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
  uniform sampler2D veil, land; uniform vec2 fogWorld; uniform float fogMode;
  // how hidden a spot is (veil.r), the lit front of a reveal running through it (g), whether its zone is still unentered
  // (b), and the warm light on land just revealed (a): worked out at the mask's own size by MASK_F (night.ts), filtered
  // as a picture between its samples
  // a picture read between its samples on a smooth curve, not straight lines: straight, its edges showed as steps and
  // diamonds close by
  vec4 smoothly(sampler2D s, vec2 uv){
    vec2 n = vec2(textureSize(s, 0)), x = uv * n - .5, i = floor(x), f = x - i;
    return textureLod(s, (i + f * f * (3. - 2. * f) + .5) / n, 0.);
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
    vec2 wv = vec2(t * .0035, t * .0015);      // (and slowly wanders on, so the edge breathes)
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
  void fogOver(inout vec4 c, vec2 g, vec3 day, float fine){
    if (fogMode < .5) return;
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
      // 2 Fog bank: Zephras Isle's fog (islefog.js), its colour, its light and its torn edge, lying in a bank on the land
      // not seen. Its top stands a little above the land, so its south face shows in its own shade and it throws a soft
      // shadow south-east of it; ridges stand out of it; over the sea it thins to a sea mist, so the coast still reads
      float T = .09;
      vec2 p = g + vec2(0., T);
      // a reveal under way here: the fog burns off along a front, lit at its edge and rising off the land as it goes
      float front = frontAt(p), after = afterAt(g);
      front = max(front, (frontAt(p + vec2(.07, .04)) + frontAt(p - vec2(.07, .04))) * .5);
      p.y += front * .06;
      float hs = softly(p, .13), hw = softly(p, .55), body = softly(g + vec2(0., T * .35), .15), shadow = softly(g + vec2(-.13, -.07 + T), .3);
      if (hs < .003 && body < .003 && shadow < .003 && after < .003) return;
      // a zone never entered lies deeper under it: taken broadly, as the zones' shapes are coarse
      float deep = 0.;
      for (int k = 0; k < 6; k++) { float an = float(k) * 1.0472; deep += freshAt(p + vec2(cos(an), sin(an)) * .5); }
      deep = deep / 6.;
      vec3 Lp = landAt(p); float n0 = texture(drift, p * 2.2 + 4.).r;
      float sea = 1. - smoothly(land, p / fogWorld).a, lift = .07 * (1. - smoothstep(110., 320., tile));
      // how far the land stands out here, taken over a little round (some 40 yards): so a lone bump never comes out by
      // itself, only ground that rises as a whole
      float stand = Lp.g * 2.;
      for (int k = 0; k < 6; k++) {
        float an = float(k) * 1.0472 + .5; vec2 d = vec2(cos(an), sin(an));
        stand += smoothly(land, (p + d * .07) / fogWorld).g + smoothly(land, (p + d.yx * vec2(-1., 1.) * .14) / fogWorld).g * .75;
      }
      stand = stand / 12.5 - .5;
      float ridge = smoothstep(.08 + lift, .22 + lift, stand + (n0 - .5) * .10);      // (from further off the small hills only came out as crumbs)
      // and whole ranges stand out of it: how far a spot stands over the land in a wide ring round it (1.3 tiles)
      // (of the land only: the sea round a coast made whole highlands stand out; and only on crests, not on plateaus)
      float ring = 0., ringW = .001;
      for (int k = 0; k < 6; k++) { float an = float(k) * 1.0472 + .3; vec4 r = texture(land, (p + vec2(cos(an), sin(an)) * 1.3) / fogWorld); ring += r.b * r.a; ringW += r.a; }
      float range = smoothstep(120., 190., (Lp.b - ring / ringW) * 1020. + (n0 - .5) * 30.) * smoothstep(.05, .15, stand);
      ridge = max(ridge, range) * (1. - .2 * deep);
      // how thick it lies: thicker the further in, swelling and drawing back as slow shapes pass through it
      // the whole sea of cloud drifts slowly east and a little south, its billows changing as they go (the noise's own
      // motion), and its reach swells and draws back
      vec2 fl = vec2(t * .034, t * .012), pc = p - fl;
      // The way it runs here: out of the hidden land towards its edges (down the slope of the mask taken broadly, its
      // mipmaps), down the land's slopes into the valleys, and a little before the wind. Its billows are carried along it,
      // and past its edge it spills out along it into the land seen
      vec2 uvp = p / fogWorld, tx = 12. / vec2(textureSize(veil, 0));
      vec2 gH = vec2(textureLod(veil, uvp + vec2(tx.x, 0.), 4.).r - textureLod(veil, uvp - vec2(tx.x, 0.), 4.).r,
                     textureLod(veil, uvp + vec2(0., tx.y), 4.).r - textureLod(veil, uvp - vec2(0., tx.y), 4.).r);
      vec2 gL = vec2(smoothly(land, (p + vec2(.25, 0.)) / fogWorld).b - smoothly(land, (p - vec2(.25, 0.)) / fogWorld).b,
                     smoothly(land, (p + vec2(0., .25)) / fogWorld).b - smoothly(land, (p - vec2(0., .25)) / fogWorld).b);
      vec2 flow = -gH / (length(gH) + .08) * .75 - gL / (length(gL) + .02) * .35 + vec2(.30, .11);
      float swell = texture(drift, p * .19 - vec2(t * .004, t * .002)).r;
      float D = hs * (.50 + .50 * hw) * (1. + .30 * deep) * (.62 + .85 * swell) * (1. - .55 * sea);      // (peaks clear it only by out_, below: thinned here as well, the torn edge cut them sharp)
      // the billows: broad banks and, closer, wisps on them; closer still a finer grain of them, so it is never a smear
      float n = carried(p, flow, fine), nl = carried(p - vec2(.05, .05), flow, fine);
      // close by, the tops of the billows: lumps on the banks that only catch the light, so it never looks a smear
      float close = smoothstep(160., 600., tile), lump = 0., lumpl = 0.;
      if (close > 0.) {
        vec2 q = pc * 2.7 + vec2(t * .0025, t * .0009), q2 = pc * 6.2 + vec2(t * .004, 0.);
        lump = texture(drift, q).r * .65 + texture(drift, q2).r * .35;
        lumpl = texture(drift, q - vec2(.035, .035) * 2.7).r * .65 + texture(drift, q2 - vec2(.035, .035) * 6.2).r * .35;
      }
      // the thinner it lies, the more of a billow it takes to show at all: so its edge parts into wisps
      float thin = 1. - smoothstep(.05, .95, D), torn = clamp((n - .34 - .08 * thin) / (.32 + .06 * thin), 0., 1.);
      torn = torn * torn * (3. - 2. * torn) * .5 + .5;
      float full = clamp((D - .30) / .55, 0., 1.);
      float a = pow(clamp(D, 0., 1.), .6) * mix(torn, .80 + .20 * torn, full) * smoothstep(0., .16, D) * 1.15;
      // from far off the wisps are only busy: a plain soft bank, that swells a little here and there
      float far = 1. - smoothstep(22., 70., tile);
      float Dw = (hs * .35 + hw * .65) * (.75 + .5 * swell) * (1. - .5 * sea), broadA = texture(drift, p * .32 - vec2(t * .0006, 0.)).r;      // (from far off its edge is softer, and wider)
      a = clamp(mix(a, smoothstep(.10, .78, Dw) * (.80 + .17 * smoothstep(.30, .70, broadA)), far), 0., .97);
      // its body: the banks lit from the north-west, warm on their sunny sides, cool and blue-grey in the hollows between
      // where the land comes out of it: never a hard edge, the fog thinning over a wide band of how far the land stands
      // out. (Widened by fwidth it went in steps of two pixels, as the card works that out for each square of four)
      float e = ridge + (texture(drift, p * .9 + 7.).r - .5) * .22,      // (by a broad noise: the fine wisps scattered crumbs of land)
        soft = .32, out_ = smoothstep(.55 - soft, .55 + soft, e);
      a *= 1. - out_;
      float lit = clamp((n - nl) * 2.6 + (lump - lumpl) * 3.2 * close, -1., 1.), body2 = smoothstep(.22, .78, n * (1. - .25 * close) + lump * .25 * close);
      vec3 hollow = vec3(.71, .77, .83), crest = vec3(.90, .92, .935);
      // (from far off, broad soft shapes in it instead, lit the same way, and it is thinner at its edge)
      float broad = texture(drift, pc * .22).r, broadl = texture(drift, (pc - vec2(.22, .22)) * .22).r;
      float shape = mix(.62, body2, fine * (1. - far));
      shape = mix(shape, .45 + .4 * smoothstep(.30, .70, broad), far * .7);
      lit = mix(lit, clamp((broad - broadl) * 3.5, -1., 1.) * .7, far * .7);
      vec3 col = mix(hollow, crest, shape) * (.92 + .08 * a) + lit * vec3(.10, .083, .06);
      // Its top as a sea of cloud seen from above: heaps at three sizes, lit by a sun in the north-west, warm white on the
      // sides it falls on and cool in their shade, darker in the crevices between them. The broad domes carry it from far
      // off, the billows at the zone's size, and close by the small heaps on them
      float wB = mix(.45, .8, far), wS = .20 * close, wM = 1. - wB - wS * .5;
      vec2 dB = vec2(t * .0005, t * .0002), dS = vec2(t * .002, t * .0006);
      float ee = mix(.10, .04, close), kk = mix(.45, .26, close);
      vec3 hh = vec3(0.);      // its height here, a little east, a little south
      for (int k = 0; k < 3; k++) {
        vec2 q = pc + (k == 1 ? vec2(ee, 0.) : k == 2 ? vec2(0., ee) : vec2(0.));
        // (the small heaps in two layers, turned and bent apart, or the noise's own tiling showed as a pattern)
        vec2 wq = q * 2.3 + (texture(drift, q * .7 + 3.).r - .5) * .8;
        float small = texture(drift, mat2(.8, .6, -.6, .8) * wq + dS).r * .55 + texture(drift, mat2(.6, -.8, .8, .6) * wq * 1.9 - dS + 5.).r * .45;
        hh[k] = texture(drift, q * .30 - dB).r * wB + (k == 0 ? n : carried(q + fl, flow, fine)) * wM + small * wS;
      }
      vec3 nrm = normalize(vec3(-(hh.y - hh.x) / ee * kk, -(hh.z - hh.x) / ee * kk, 1.)), sun = normalize(vec3(-.55, -.65, .6));
      float sunny = clamp(dot(nrm, sun) * 1.25 - .05, 0., 1.), crevice = smoothstep(.22, .62, hh.x);
      vec3 heaped = mix(vec3(.69, .74, .83), vec3(1., .975, .94), sunny) * mix(.83, 1., crevice);
      col = mix(col, heaped, .78 * (1. - far * .45));
      // under the bank's top, its south face, and its shadow on the land beyond that
      float face = smoothstep(.20, .62, body * (.62 + .45 * n) * (1. - .55 * sea) - ridge * .2) * (1. - a) * (1. - out_);
      over(c, vec3(.03, .05, .08) * day, smoothstep(.1, .8, shadow) * (1. - .7 * sea) * .13 * (1. - face) * (1. - a) * (1. - far * .5) * (1. - smoothstep(.3, .7, hs)));      // (only on the land seen, beside it: never on the peaks out of it)
      over(c, day * (vec3(.60, .66, .73) + (n - .5) * .10), face * .80);
      // spilling past its edge into the land seen: streaks of mist running out along the flow, more into the low ground,
      // thinning as they go
      float nearby = max(textureLod(veil, uvp, 4.5).r, textureLod(veil, uvp, 5.5).r * .8), spill = smoothstep(.0, .45, nearby) * (1. - smoothstep(.12, .55, hs)) * (1. - .6 * sea) * (1. - .7 * far);
      if (spill > .01) {
        float st = streaks(p, normalize(flow)), low = clamp(.5 - stand * 3., 0., 1.);
        over(c, day * (vec3(.86, .89, .92) + (st - .5) * .10), smoothstep(.40, .64, st) * spill * (.45 + .55 * low) * .80);
      }
      // the reveal: the fog's edge lit like the sunny side of a cloud as the front reaches it, thicker for a moment as it
      // banks up; and behind the front the land warm with the light that broke through, cooling as the reveal ends
      col = mix(col, vec3(1., .96, .86) + lit * .06, smoothstep(.0, .7, front) * .75);
      a = min(.97, a + front * .25 * (1. - a));
      over(c, day * col, a);
      float warm = after * (1. - a) * (.75 + .5 * n);
      c.rgb += vec3(1., .78, .44) * warm * .42;
      c.a = max(c.a, warm * .16);
      // high above the bank, thin wisps going their own faster way, and their shadows on it, south-east of them: so it
      // has depth, and moves as weather does
      vec2 up = p + vec2(0., .22), wv = vec2(t * .030, t * .010);
      float over_ = smoothstep(.10, .55, hw) * (1. - far * .6);
      if (over_ > .003) {
        float wisp = smoothstep(.60, .84, texture(drift, up * .42 + wv).r * .7 + texture(drift, up * 1.3 + wv * 1.6).r * .3);
        float wshade = smoothstep(.60, .84, texture(drift, (up - vec2(.16, .10)) * .42 + wv).r * .7 + texture(drift, (up - vec2(.16, .10)) * 1.3 + wv * 1.6).r * .3);
        c.rgb *= 1. - wshade * .10 * a * over_;
        over(c, day * vec3(.97, .975, .985), wisp * .30 * over_);
      }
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
