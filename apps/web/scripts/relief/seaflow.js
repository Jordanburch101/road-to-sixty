// The map's water, moving: drawn by the graphics card on a canvas over the map, from water.py's small tiles of where the
// water is. The render under it keeps its colour and its reflections; this only lightens and darkens it.
// It costs the same at any zoom. Waves come in sizes, each twice the last, and only the four that are a good size on the
// screen are drawn: zooming in, the largest fade out as finer ones fade in. Surf and the light on a shallow floor come in
// as the view gets near enough for them. Only the tiles in view with water in them are drawn, and a slow computer gets
// fewer pixels.
"use strict";
const SEAFLOW_LOOK = { waves: 1, glints: 1, surf: 1, speed: 1, glow: .22 };

// fog: islefog.js's meta and where its pictures are from, if the map has an isle in mist. The water runs in under that mist,
// so the plain sea it needs beneath it, in place of the render's still fog, is painted here (islefog.js does it while there is
// no moving water); and the two meet: no sparkle and smaller waves under the fog, its paleness on the water, and smoke
// lying in the troughs along its edge
// whirlBase: where whirl.js's pictures are from, if that is loaded: the Maelstrom is then drawn in this sea, whose waves turn into it
function seaFlow(meta, base, changed, fog, fogBase, whirlBase) {
  const canvas = document.createElement("canvas");
  const gl = canvas.getContext("webgl2", { premultipliedAlpha: true, antialias: false, alpha: true, powerPreference: "low-power" });
  if (!gl) return null;                                             // no WebGL 2: the map stays as it is
  const VS = `#version 300 es
  in vec2 p; uniform vec4 at, cut; uniform vec2 span; uniform vec4 whole; out vec2 uv, rel, all;       // at: the tile on the canvas (0 to 1); cut: its part of its picture
  void main(){ vec2 q = at.xy + p * at.zw; uv = cut.xy + p * cut.zw; rel = (q - .5) * span; all = whole.xy + q * whole.zw; gl_Position = vec4(q.x * 2. - 1., 1. - q.y * 2., 0., 1.); }`;
  // One square of sea that repeats without a seam, worked out afresh each frame: sixty wave trains before a north-west
  // wind, the long ones outrunning the short as real ones do, so the sea changes shape and never just slides. Drawn
  // together towards their crests, as water is. Out: its slopes (red, green), height (blue), how pinched a crest is (alpha)
  const WAVES = 60, SEA = `#version 300 es
  precision highp float; uniform vec4 k[${WAVES}]; out vec4 o;                 // each wave: across, down, height, where it has got to
  void main(){
    vec2 p = gl_FragCoord.xy / 256. * 6.2831853, d = vec2(0.);
    for (int i = 0; i < ${WAVES}; i++) d += normalize(k[i].xy) * k[i].z * sin(dot(k[i].xy, p) + k[i].w);
    p += d * .085; vec2 s = vec2(0.); float h = 0., c = 0.;
    for (int i = 0; i < ${WAVES}; i++){ float q = dot(k[i].xy, p) + k[i].w, l = length(k[i].xy) / 12.; h += k[i].z * cos(q); s -= normalize(k[i].xy) * l * k[i].z * sin(q); c += l * l * k[i].z * cos(q); }
    o = vec4(s, h, c) / 6. + .5;
  }`;
  const FS = `#version 300 es
  precision highp float;
  precision highp sampler2DArray;
  in vec2 uv, rel, all; out vec4 o;
  uniform sampler2D mask, foams, flow, isle, isleFlow, shine; uniform vec4 isleAt; uniform vec3 plain; uniform float low; uniform vec4 rolls; uniform vec2 isleYards, worldYards; uniform vec3 molten; uniform sampler2D hush; uniform vec4 hushAt; uniform sampler2DArray liquid; uniform sampler2DArray waves; uniform vec3 whirl;
  const int WAYS = 12;
  uniform vec4 turned[60], w; uniform vec2 foamAt[2], runs, capAt;                // each size of wave, turned each of twelve ways: the turn, and where the view's middle is in its square; and how much of each size shows
  uniform float size, ypp, t, surf, spacing, turn, near, strong; uniform vec3 look;
  vec4 sea(int i, float L, int way){
    vec4 r = turned[i * WAYS + way]; vec4 a = (texture(waves, vec3(vec2(r.x * rel.x - r.y * rel.y, r.y * rel.x + r.x * rel.y) / L + r.zw, float(i))) - .5) * 6.;
    return vec4(r.x * a.x + r.y * a.y, -r.y * a.x + r.x * a.y, a.zw);
  }
  // The waves run the way the water goes here (water.py's flow). A pattern can't be bent without tearing, so there is one of
  // the whole sea for each of twelve ways, and a spot between two ways has some of both
  void two(vec2 v, out int a, out int b, out float k){
    float q = atan(v.y, v.x) / 6.2831853 * float(WAYS) + float(WAYS), f = floor(q); k = smoothstep(.22, .78, q - f); a = int(f) % WAYS; b = (a + 1) % WAYS;
  }
  vec4 blend(int i, float L, int a, int b, float k){
    if (k < .01) return sea(i, L, a); if (k > .99) return sea(i, L, b);
    return (sea(i, L, a) * (1. - k) + sea(i, L, b) * k) / sqrt(k * k + (1. - k) * (1. - k));
  }
  // foam's picture at a size that goes with the zoom, by halves and doubles, one passing into the next
  vec4 foamed(vec2 spot, float k, vec2 by){ return mix(texture(foams, spot / (size * k) + by), texture(foams, spot / (size * k * 2.) + by), w.w / .75); }
  // --- lava and fel, which are no kind of water: one calm colour each, with broad soft patches of lighter and darker that
  // wander slowly through it, and a little of their light on the banks. Kept plain, to sit in a painted map. Drawn whole over
  // the render, from foam's cloud at a size of their own: true to the ground from near to, never too fine to see from afar
  float cloud(vec2 yards, float k, vec2 by){ return mix(texture(foams, yards * k / molten.x + by).g, texture(foams, yards * k / molten.x * .5 + by).g, molten.y); }
  // the game's own lava and fel, laid on the ground at its own size (or as large as can be seen from further off), one size
  // passing into the next, and each laid twice, turned, so that its square doesn't show
  vec3 art(float layer, vec2 yards, float k){
    vec2 u = yards * k / molten.x, v = mat2(.80, .60, -.60, .80) * u * .83 + .37;
    float pick = smoothstep(.35, .65, texture(foams, yards / molten.x * .23).g);
    vec3 a = mix(texture(liquid, vec3(u, layer)).rgb, texture(liquid, vec3(v, layer)).rgb, pick), b = mix(texture(liquid, vec3(u * .5, layer)).rgb, texture(liquid, vec3(v * .5, layer)).rgb, pick);
    return mix(a, b, molten.y);
  }
  vec4 pool(vec3 c, float in_, float over){
    if (in_ < -4. - ypp) discard;
    float body = smoothstep(-1.8 - ypp * .8, .8 + ypp * .3, in_ + over), deep = smoothstep(-2., 6., in_);
    return vec4(c * (.42 + .58 * deep) * body, body);
  }
  // it stirs: each layer wanders its own small round, pushed about by a slow cloud, and never goes anywhere
  vec2 stir(vec2 yards, float turn){
    float wide = molten.x * exp2(molten.y);
    return yards + wide * .16 * (vec2(cloud(yards, .5, vec2(t * .0060, turn)), cloud(yards, .5, vec2(turn + .5, -t * .0052))) - .5) + wide * .05 * vec2(sin(t * .11 + turn * 9.), cos(t * .09 + turn * 7.));
  }
  vec4 lava(vec2 at, float in_, float over){                                  // Forever's molten lava: its bright threads over its slow glowing body
    return pool(max(art(2., stir(at, 0.), .8), art(3., stir(at, .37), .6) * (.42 + .05 * sin(t * .5))), in_, over);
  }
  vec4 fel(vec2 at, float in_, float over, bool slime){                       // Felwood's fel: its deep, and its scum gathered by the banks
    vec3 c = art(0., stir(at, 0.), .8) * vec3(.78, .74, .8), scum = art(1., stir(at, .61), 1.1);
    c = mix(c, c * .35, .55 * (1. - smoothstep(2., 11., in_)) * smoothstep(.02, .16, max(scum.g, scum.r))) + scum * .5;
    if (slime) c = mix(vec3(dot(c, vec3(.3, .6, .1))), c, .55) * .6;
    return pool(c, in_, over);
  }
  // Boats: each stirs the water as it goes. White water rises along the bow and peels off it to each side, a soft swell under
  // it, spreading and breaking up as it goes; and from the stern runs a track of churned water, pale with the air in it, its
  // foam dense at first and torn to lace. All of it stays where it was made, and dies away there. Lying still, a boat only
  // sends small rings out. Out: how the surface tilts, foam, how flat it is, and the air in it
  // boat: where, in yards from the view's middle, and which way it goes. how: how many times its true size it is drawn (its
  // waves with it), how much it is under way, how far its course behind it bends aside in 150 yards, and how many yards it has come
  const int BOATS = 12; uniform int boats; uniform vec4 boat[BOATS], how[BOATS];
  void stirred(vec2 place, out vec2 tilt, out float white, out float flat_, out float air){
    tilt = vec2(0.); white = flat_ = air = 0.;
    for (int i = 0; i < boats; i++) {
      vec2 q = (rel - boat[i].xy) / how[i].x, on = boat[i].zw, across = vec2(-on.y, on.x); float going = how[i].y, reach = min(how[i].w, 400.);
      float b = 42. - dot(q, on); if (b < -40. || b > 420. || abs(dot(q, across)) > 150.) continue;      // yards behind the bow
      float s = dot(q, across) - how[i].z * pow(max(b - 42., 0.) / 150., 2.), y = abs(s); vec2 out_ = across * (s < 0. ? -1. : 1.), at = place / how[i].x;
      float hull = 11. * sqrt(clamp(b / 26., 0., 1.)) * smoothstep(100., 78., b);      // half its width there
      float gone = smoothstep(reach, reach * .35, b) * going;
      // the foam's own shapes, on the water: wide rags; streaks, along its course (told by how far it had come, or they would swim as it turns); and lace of two sizes
      vec2 rags = texture(foams, at / 96. + .2).gr - .5, along = vec2(how[i].w - b, s); float rag = rags.x + .5;
      float streak = texture(foams, along / vec2(150., 26.) + rags * .08).g * .6 + texture(foams, along / vec2(64., 13.) + .4).g * .4;
      vec4 l1 = texture(foams, (at + rags * 14.) / 74.), l2 = texture(foams, (at.yx - rags * 10.) / 43. + .37); float lace = (l1.r + l1.g * .5) * .42 + (l2.r + l2.g * .5) * .34;
      // the two lines off the bow: along the hull, then away from it, less and less steeply
      float line = b < 24. ? hull + 1.2 : 12.2 + (b - 24.) * .27 - (b - 24.) * (b - 24.) * .00022, wide = 1.8 + b * .045, d = y - line - rags.y * b * .05;
      float arm = exp(-d * d / (wide * wide)) * smoothstep(-3., 4., b), dies = exp(-b / 105.);
      tilt += out_ * (d / wide) * arm * gone * dies * 3.0 - on * arm * gone * dies * .8;                            // (one swell under it)
      float spray = arm * (d < 0. ? 1. : .8) * dies * smoothstep(300., 60., b);
      // the track: a little wider than the stern and wider further on, its edges where it shears the still water
      float half_ = 6.5 + max(b - 80., 0.) * .062 + (rags.x * 9. + (streak - .5) * 8.) * smoothstep(80., 150., b), in_ = smoothstep(half_ * 1.45, half_ * .35, y) * smoothstep(72., 88., b), age = max(b - 84., 0.);
      float churn = in_ * (exp(-age / 24.) * .46 + exp(-age / 125.) * .66) + exp(-pow((y - half_) / (1.6 + age * .012), 2.)) * smoothstep(80., 96., b) * exp(-age / 95.) * .30;
      // inside the V the water is smoother, and pale for a long way behind the stern
      flat_ = max(flat_, max(in_ * .75, smoothstep(line, line * .5, y) * smoothstep(60., 110., b) * .35) * gone * exp(-age / 170.));
      air = max(air, (in_ * exp(-age / 130.) + arm * dies * .7) * gone * (.65 + .7 * rag));
      float thick = clamp(max(churn * (.25 + 1.5 * streak), spray * (.45 + 1.1 * streak)), 0., 1.) * gone, torn = smoothstep(.92 - thick * .85, 1.30 - thick * .62, lace + .30);
      white = max(white, clamp(torn * (.16 + thick * .80) + thick * thick * .20, 0., 1.) * smoothstep(0., .22, thick));
      // lying still: rings, and the sea lapping at its sides
      float idle = 1. - going, px = ypp / how[i].x, off = length(vec2(max(abs(b - 42.) - 34., 0.), max(y - 8., 0.)));
      vec2 away = normalize(-on * sign(b - 42.) * max(abs(b - 42.) - 34., 0.) + out_ * max(y - 8., 0.) + 1e-4);
      tilt += away * -sin(off * .62 - t * 1.5) * exp(-off / 20.) * smoothstep(0., 3., off) * idle * smoothstep(9., 3.5, px) * 1.6;
      white = max(white, idle * smoothstep(3.2 + sin(t * 1.1 + b * .13), 0., abs(y - hull - .8)) * smoothstep(-2., 6., b) * smoothstep(94., 84., b) * smoothstep(.35, .7, lace) * .5);
    }
  }
  void main(){
    vec4 m = texture(mask, uv); float in_ = (m.r * 255. - 128.) / 8., sd = m.g * 127.5;        // yards inside the water in view; and from the nearest ground
    float b8 = floor(m.b * 255. + .5); int kind = int(b8 / 32.); float land = fract(b8 / 32.) * 32. / 31.;
    // (over: they reach a little up their banks, or the render's brighter colour under them shows as a rim; but not over a bridge)
    float over = 2.2 * smoothstep(7., 3., sd);
    if (kind >= 3 && kind <= 5 && molten.z < .5) discard;                     // (as rendered, until their art has come)
    if (kind == 3) { o = lava(all * worldYards, in_, over); return; } if (kind == 5 || kind == 4) { o = fel(all * worldYards, in_, over, kind == 4); return; }
    if (in_ < -.3 - ypp * .5) discard;
    float fog = 0., bare = 0., seen = 1., push = 0., gust = 0., shove = 0.; vec2 outward = vec2(1., 0.); vec2 iu = all * isleAt.xy + isleAt.zw, spot = iu * isleYards;   // (spot: yards on the isle's picture, so what is drawn by it stays put as the view moves)
    if (kind == 2 && iu.x > 0. && iu.y > 0. && iu.x < 1. && iu.y < 1.) {     // (the sea's, not the isle's own lakes')
      float r = texture(isle, iu).r; fog = r * r * 1.75;                      // as islefog.js reckons them: how thick the fog is, and where the plain sea goes
      vec2 rim = smoothstep(vec2(0.), vec2(.14), iu) * (1. - smoothstep(vec2(.76, .86), vec2(.92, 1.), iu));
      bare = (1. - smoothstep(.62, 1.12, fog)) * (1. - min(1., (1. - texture(isleFlow, iu).a) * 2.)) * rim.x * rim.y * smoothstep(-.2, .6, in_);
      seen = 1. - smoothstep(.50, 1.0, fog);                                  // the thickest of it, by the cliffs, is the render's own and hides the sea
      // The fog pours off the isle and drives the sea before it: waves run out from under it every way, and gusts with them
      vec2 e = 24. / vec2(textureSize(isle, 0)), g = vec2(texture(isle, iu - vec2(e.x, 0.)).r - texture(isle, iu + vec2(e.x, 0.)).r, (texture(isle, iu - vec2(0., e.y)).r - texture(isle, iu + vec2(0., e.y)).r) * .82);
      outward = g / (length(g) + 1e-4); push = smoothstep(.015, .11, length(g)) * smoothstep(.0, .05, fog + .012);
      // rolls of water pushed out, each a front with a steep outer face. Their lines are the fog's own, bent a little
      float bend = (foamed(spot, 9., vec2(0.)).g - .5) * 1.4;
      for (int i = 0; i < 2; i++) {
        float q = r * rolls.x * float(2 - i) + bend + (i == 0 ? rolls.y : rolls.z), f = fract(q), k = i == 0 ? 1. - rolls.w : rolls.w;
        shove += k * (smoothstep(0., .18, f) * pow(1. - f, 1.6) * 1.9 - .55);
      }
      float patchy = foamed(spot, 5., vec2(.3)).g;
      shove *= push * smoothstep(.12, .55, patchy); gust = max(shove, 0.);
    }
    vec3 go = texture(flow, all).rgb; float held = go.b; int A, B; float mixed; vec2 toward = mix(normalize(go.xy - .5 + 1e-4), outward, push);
    // round the Maelstrom (whirl: its eye and radius, in yards) the waves turn in towards it, their crests along its spiral, steeper and breaking more the nearer they are
    float spin = 0.; if (whirl.z > 0.) { vec2 e = all * worldYards - whirl.xy; float r = length(e) / whirl.z; e /= max(length(e), 1.); spin = smoothstep(5.2, 1.4, r); toward = mix(toward, normalize(vec2(-e.y, e.x) * .36 - e), smoothstep(0., .55, spin)); }
    two(toward, A, B, mixed);
    vec4 a = blend(0, size, A, B, mixed), b = blend(1, size * 2., A, B, mixed), c = blend(2, size * 4., A, B, mixed), d = blend(3, size * 8., A, B, mixed);
    // Ponds, lakes, canals and moats go nowhere: only the wind is on them. Their ripples are two alike running into each
    // other, which rock where they are, small, and rougher where a breath of wind wanders over
    bool open = kind == 2; float run = open ? 1. : smoothstep(.25, .75, held), breath = 0.;
    if (run < .99) {
      float k = 1. / sqrt((1. - run) * (1. - run) + run * run);
      a = mix((sea(0, size, 1) + sea(0, size, 7)) * .7, a, run) * k; b = mix((sea(1, size * 2., 1) + sea(1, size * 2., 7)) * .7, b, run) * k; c *= run; d *= run;
      vec2 place = all * worldYards; breath = smoothstep(.30, .80, texture(foams, place / 520. - vec2(.0085, .0064) * t).g * .65 + texture(foams, place / 190. - vec2(.017, .012) * t + .4).g * .35);
    }
    vec4 sum = a * w.x + b * w.y + c * w.z + d * w.w;
    float edge = smoothstep(-.2 - ypp * .3, 2.2 + ypp * .8, in_);              // all of it fades in from the edge, so nothing is outlined
    float calm = open ? mix(.40, 1., smoothstep(2., 70., sd)) * (1. - .25 * held) : mix(.30 + .20 * breath, .50, run);          // smaller waves on lakes, and in the lee of the shore
    if (kind == 7) calm = .2;
    float under = smoothstep(.04, .75, fog); calm *= (1. - .5 * under) * (1. + .9 * gust) * (1. + .75 * spin); edge *= seen;
    vec2 tilt; float churned, flat_, air; stirred(all * worldYards, tilt, churned, flat_, air); calm *= 1. - flat_;
    float lit = dot(sum.xy, vec2(.80, .60)) * calm + dot(tilt, vec2(.80, .60)) + shove * dot(outward, vec2(.80, .60)) * .9 + gust * .35, up = max(lit, 0.), down = max(-lit, 0.);      // the sun is in the north-west
    float sparkling = lit - dot(tilt, vec2(.80, .60)) * .75;                   // (a boat's waves are smooth: they shine more than they glitter)
    // the sky in the sides that face it, the deep in those that don't, and light through the thin tops of the waves
    vec3 add = vec3(.50, .68, .80) * up * up * .034 * look.x * strong + vec3(.10, .34, .32) * smoothstep(.4, 2.4, sum.z * calm) * .10 * strong;
    float dark = down * .085 * look.x * strong;
    add += vec3(.46, .62, .72) * up * (.042 + .014 * breath) * (1. - run) * strong;             // (small ripples show by the sky in their sides, or not at all)
    // sparkles: ripples too fine to draw, seen only where one throws the sun back, on the sides that face it
    vec4 fine = blend(4, size * .43, A, B, mixed);
    float spark = smoothstep(1.75, 2.7, dot(fine.xy, vec2(.80, .60)) + sparkling * mix(1.6, .75, run)) * smoothstep(mix(.02, .1, run), mix(.5, .9, run), sparkling) * mix(.25 + .6 * breath, 1., run);
    add += vec3(1., .95, .84) * spark * .55 * look.y * strong * strong * (1. - under);
    if (near > 0. && sd < 40.)                                             // the light the surface gathers on a shallow floor, soft
      add += vec3(.42, .75, .66) * smoothstep(-.4, 2.2, a.w * w.x + b.w * w.y) * exp(-sd * .10) * .10 * near;
    if (surf > 0. && sd < 120.) {
      // surf: fronts running in, each a bright lip with lace torn open behind it, no two alike along the shore
      float foam = 0., coast = smoothstep(.44, .66, land) * (1. - .7 * smoothstep(.85, 1., land)) * (1. - .65 * held * float(kind == 2));
      for (int i = 0; i < 2; i++){
        float S = spacing * float(1 + i), k = i == 0 ? 1. - turn : turn; if (k < .01 || sd > S * 4.) continue;
        vec2 at = rel / (S * 5.) + foamAt[i] + sum.xy * .006; vec4 lace = mix(texture(foams, at), texture(foams, at * 2.7 + .4), .5), broad = texture(foams, at * .23 + vec2(.3, .7));
        float q = sd / S + runs[i] + (broad.g - .5) * 1.5, f = fract(q), row = floor(q);
        float here = smoothstep(.40, .66, texture(foams, at * .31 + vec2(row * .37, row * .71)).g) * coast;
        float reach = smoothstep(2.6, .3, sd / S), body = smoothstep(0., .22, f) * pow(1. - f, 1.4) * here * reach;
        float lip = smoothstep(0., .13, f) * smoothstep(.34, .13, f) * here * reach;
        float torn = smoothstep(.98 - body * .72, 1.52 - body * .66, lace.r + lace.g * .35) * smoothstep(.02, .55, body);
        // and the wash along the edge itself, in and out
        float wash = smoothstep((S * .34 * coast + .01) * (1. + .35 * sin(runs[i] * 6.2831853 * .5 + broad.g * 14.)), 0., sd) * coast;
        torn = max(torn, smoothstep(.9 - wash * .8, 1.4 - wash * .75, lace.r + lace.g * .35) * wash);
        torn = max(torn, wash * wash * .30);                                 // under the lace, a soft paleness
        foam += k * clamp(torn * .75 + lip * (.12 + .42 * lace.r), 0., 1.);
      }
      foam *= smoothstep(120., 60., sd) * (open ? .66 : .12 * run) * surf * (kind == 7 ? 0. : 1.);
      add = mix(add, vec3(.90, .95, .97) * .80, foam); dark *= 1. - foam;
      if (kind == 6) add *= vec3(.7, 1., .6);
    }
    if (open && sd > 40.) {                                                   // here and there a crest breaks, out at sea
      float cap = smoothstep(2.1 - .7 * spin, 3.1 - .7 * spin, (b.z * .7 + c.z * .7) + .25 * b.w) * smoothstep(40., 110., sd);
      add += vec3(.85, .92, .95) * cap * texture(foams, rel / (size * .5) + capAt).r * .32 * strong * surf;
    }
    add += vec3(.08, .24, .26) * air;                                         // (air beaten into the water makes it pale)
    if (churned > 0.) { add = mix(add, vec3(.88, .94, .96) * .82, churned * .85); dark *= 1. - churned; }
    if (push > 0.) {                                                          // a roll the fog drives out: pale along its crest, torn to foam where it is highest, dark in the hollow before it
      float crest = smoothstep(.35, 1.15, shove * (1. + .35 * sum.z)), lee = smoothstep(-.12, -.5, shove);
      vec4 lace = foamed(spot, .8, vec2(.6));
      add += vec3(.42, .60, .68) * crest * .15 * strong + vec3(.86, .92, .95) * crest * crest * smoothstep(.35, .95, lace.r + .3 * lace.g) * .34 * strong * (1. - .6 * under);
      dark += lee * .16 * strong;
    }
    float smoke = 0.;
    if (fog > .004) {
      float swell = sum.z * .55, sides = clamp(-lit, -1., 1.);
      add += vec3(.60, .68, .73) * under * (.085 + .06 * clamp(dot(sum.xy, vec2(-.2, 1.)), -1., 1.));      // the fog's paleness, on the sides of the waves that face it
      // smoke off the sea: in the troughs, in rags, from where the fog thins out to a little past it
      vec2 drift = vec2(-.012, -.009) * t - outward * push * .02; float cloud = foamed(spot, 2.6, drift).g * .6 + foamed(spot, 1.1, drift * 2.3 + .3).g * .4;
      smoke = smoothstep(.02, .30, fog) * (1. - smoothstep(.6, 1.3, fog)) * smoothstep(1.3, -1.5, swell) * smoothstep(.30, .90, cloud) * .22 * low;
    }
    float cover = clamp(dark + max(add.r, max(add.g, add.b)) * .7, 0., 1.);
    vec4 sheet = vec4(add, cover) * edge;
    sheet = vec4(vec3(.80, .85, .88), 1.) * smoke * edge + sheet * (1. - smoke * edge);
    o = sheet + vec4(plain, 1.) * bare * (1. - sheet.a);
    if (hushAt.z > 0.) o *= 1. - texture(hush, all * hushAt.xy).r;           // (none over what the map's fog of war hides: there all is still)
  }`;
  function shader(kind, text) {
    const s = gl.createShader(kind); gl.shaderSource(s, text); gl.compileShader(s); return s;
  }
  function program(vs, fs) {
    const g = gl.createProgram(), u = {}; gl.attachShader(g, shader(gl.VERTEX_SHADER, vs)); gl.attachShader(g, shader(gl.FRAGMENT_SHADER, fs));
    gl.bindAttribLocation(g, 0, "p"); gl.linkProgram(g);
    making.push({ g, u }); return { g, u };
  }
  // The programs are built in the background where the browser can, and asked after each frame: waited for, they held the
  // page up for a second. Until they are there no water is drawn
  const aside = gl.getExtension("KHR_parallel_shader_compile"), making = [], held = []; let failed = false, done = false;
  const give = f => { if (done) f(); else held.push(f); };                     // a picture for the card, once the programs are built: it waited for them, and the page with it
  function built() {
    if (done || failed) return done;
    if (aside && !making.every(p => gl.getProgramParameter(p.g, aside.COMPLETION_STATUS_KHR))) { setTimeout(changed, 150); return false; }
    for (const { g, u } of making) {
      if (!gl.getProgramParameter(g, gl.LINK_STATUS)) { failed = true; console.error("water", gl.getProgramInfoLog(g), ...gl.getAttachedShaders(g).map(s => gl.getShaderInfoLog(s))); return false; }
      for (let i = gl.getProgramParameter(g, gl.ACTIVE_UNIFORMS); i--;) { const n = gl.getActiveUniform(g, i).name; u[n.replace("[0]", "")] = gl.getUniformLocation(g, n); }
    }
    gl.useProgram(main.g); for (const [n, unit] of Object.entries({ shine: 6, liquid: 7, isle: 4, isleFlow: 5, mask: 0, waves: 1, foams: 2, flow: 3, hush: 8 })) gl.uniform1i(U[n], unit);
    done = true; for (const f of held.splice(0)) f();
    gl.useProgram(main.g); return true;
  }
  // The light lava and fel throw over the country round them (water.py's glow.png): laid down first, over all of the view,
  // as it reaches past the tiles with water in them. From far off its blurs widen, so that it glows at any zoom
  const LIGHT = `#version 300 es
  precision highp float; uniform sampler2D shine, foams; uniform vec4 whole; uniform vec2 res, yards; uniform float lod, t, gain; out vec4 o;
  void main(){
    vec2 at = whole.xy + vec2(gl_FragCoord.x, res.y - gl_FragCoord.y) / res * whole.zw; vec3 l = textureLod(shine, at, lod).rgb; l *= l; if (max(l.r, max(l.g, l.b)) < .0008) discard;
    float beat = .90 + .20 * (texture(foams, at * yards / 1400. + vec2(t * .011, t * .007)).g - .5) + .04 * sin(t * 1.1);
    vec3 c = vec3(1., .23, .025) * pow(l.r, .72) + vec3(.16, 1., .05) * pow(l.g, .72) * .62 + vec3(.20, .30, .03) * pow(l.b, .72) * .5;
    o = vec4(c * beat * gain, 0.);
  }`;
  const main = program(VS, FS), light = program("#version 300 es\nin vec2 p; void main(){ gl_Position = vec4(p * 2. - 1., 0., 1.); }", LIGHT), square = program("#version 300 es\nin vec2 p; void main(){ gl_Position = vec4(p * 2. - 1., 0., 1.); }", SEA);
  const U = main.u;
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);

  let seed = 7; const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const N = 256, trains = [];
  for (let i = 0; i < WAVES; i++) {
    const far = 5 + 21 * ((i + rnd()) / WAVES) ** 1.25, way = .75 + (rnd() + rnd() + rnd() - 1.5) * 1.25;     // shorter waves, and off the wind, are smaller
    const x = Math.round(Math.cos(way) * far), y = Math.round(Math.sin(way) * far), l = Math.hypot(x, y) || 1;
    trains.push([x || 1, y, (12 / l) ** 1.15 * (.45 + .55 * Math.cos(way - .75) ** 2), rnd() * 6.283, .62 * Math.sqrt(l)]);
  }
  const all = Math.sqrt(trains.reduce((v, k) => v + k[2] ** 2 / 2, 0)); for (const k of trains) k[2] /= all;
  const texture = (unit, w, h, px) => {
    const x = gl.createTexture(); gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, x);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, px); gl.generateMipmap(gl.TEXTURE_2D);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); return x;
  };
  // a square for each of the four sizes of wave drawn, the sparkles' and the Maelstrom's, as each keeps its own time
  const SQUARES = 6, waves = gl.createTexture(), into = [];
  gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D_ARRAY, waves); gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 9, gl.RGBA8, N, N, SQUARES);
  gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
  for (let i = 0; i < SQUARES; i++) { into.push(gl.createFramebuffer()); gl.bindFramebuffer(gl.FRAMEBUFFER, into[i]); gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, waves, 0, i); }
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  const K = new Float32Array(WAVES * 4);
  // How fast things of a size go, against those 256 yards a square: big seas take their time, so from far off nearly nothing moves
  const pace_ = yards => Math.min(1.5, (256 / yards) ** .85);
  function stir(t, sizes) {
    gl.useProgram(square.g); gl.viewport(0, 0, N, N); gl.disable(gl.BLEND);
    sizes.forEach((L, n) => {
      trains.forEach((k, i) => { K[i * 4] = k[0]; K[i * 4 + 1] = k[1]; K[i * 4 + 2] = k[2]; K[i * 4 + 3] = (k[3] - k[4] * pace_(L) * t) % 6.2831853; });
      gl.uniform4fv(square.u.k, K); gl.bindFramebuffer(gl.FRAMEBUFFER, into[n]); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    });
    gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.activeTexture(gl.TEXTURE1); gl.generateMipmap(gl.TEXTURE_2D_ARRAY); gl.activeTexture(gl.TEXTURE0); gl.useProgram(main.g);
  }
  // Foam's lace (red: the walls between bubbles of three sizes) and a soft cloud (green), made once
  function lace() {
    const px = new Uint8Array(N * N * 4), sheet = n => { const c = []; for (let i = 0; i < n * n; i++) c.push(rnd(), rnd(), rnd()); return c; };
    const sheets = [[7, sheet(7)], [15, sheet(15)], [31, sheet(31)]], clouds = [[4, sheet(4), .55], [8, sheet(8), .3], [16, sheet(16), .15]];
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
      let v = 0, g = 0;
      sheets.forEach(([n, c], o) => {
        const X = x / N * n, Y = y / N * n; let a = 9, b = 9;
        for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) {
          const cx = Math.floor(X) + i, cy = Math.floor(Y) + j, q = (((cy + n) % n) * n + (cx + n) % n) * 3, e = Math.hypot(cx + c[q] - X, cy + c[q + 1] - Y);
          if (e < a) { b = a; a = e; } else if (e < b) b = e;
        }
        v += [.52, .34, .14][o] * Math.max(0, 1 - (b - a) * 1.7) ** 1.3;
      });
      for (const [n, c, k] of clouds) {
        const X = x / N * n, Y = y / N * n, i = Math.floor(X), j = Math.floor(Y), s = f => f * f * (3 - 2 * f), u = s(X - i), w = s(Y - j), at = (a, b) => c[(((j + b) % n) * n + (i + a) % n) * 3];
        g += k * ((at(0, 0) * (1 - u) + at(1, 0) * u) * (1 - w) + (at(0, 1) * (1 - u) + at(1, 1) * u) * w);
      }
      const i = (y * N + x) * 4; px[i] = Math.min(255, v * 290); px[i + 1] = Math.max(0, Math.min(255, (g - .5) * 380 + 128)); px[i + 3] = 255;
    }
    return px;
  }
  texture(2, N, N, lace());
  // A picture of numbers, not colours, read away from the page: decoded on it, each held it up for a tenth of a second
  // (the mist's two are islefog.js's as well: whichever asks first keeps them for the other)
  const read = src => fetch(src).then(r => r.ok ? r.blob() : Promise.reject(new Error(src))), shared = src => (window.reliefSheets ||= {})[src] ||= read(src);
  const numbers = (src, then, from = read) => from(src).then(b => createImageBitmap(b, { colorSpaceConversion: "none", premultiplyAlpha: "none" })).then(b => give(() => then(b))).catch(e => console.warn("water:", e));
  const kind = meta.kind || "png";                                              // (the site has them repacked: webworld.py)
  // which way the water goes, over the whole map (with the wind, until it has come)
  const way = texture(3, 1, 1, new Uint8Array([230, 204, 0, 255]));
  const flowed = fim => {
    gl.activeTexture(gl.TEXTURE3); gl.bindTexture(gl.TEXTURE_2D, way); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, fim);
    for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
    gl.activeTexture(gl.TEXTURE0); changed();
  };
  if (meta.flow) numbers(`${base}flow.${kind}?${meta.updated}`, flowed);
  const shine = texture(6, 1, 1, new Uint8Array([0, 0, 0, 255]));
  const shone = gim => {
    gl.activeTexture(gl.TEXTURE6); gl.bindTexture(gl.TEXTURE_2D, shine); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, gim); gl.generateMipmap(gl.TEXTURE_2D); gl.activeTexture(gl.TEXTURE0); changed();
  };
  if (meta.glow) numbers(`${base}glow.${kind}?${meta.updated}`, shone);
  // the game's own lava and fel (water.py's liquid/): 0 fel, 1 the scum on it, 2 lava's threads, 3 its body
  const liquid = gl.createTexture(), onUnit7 = f => { gl.activeTexture(gl.TEXTURE7); f(); gl.activeTexture(gl.TEXTURE0); };
  onUnit7(() => { gl.bindTexture(gl.TEXTURE_2D_ARRAY, liquid); gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 10, gl.RGBA8, 512, 512, 4); gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); });
  let arts = 0;
  if (meta.liquid) for (let i = 0; i < 4; i++) {
    const im = new Image(); im.crossOrigin = "anonymous";      // (the site keeps the pictures at another address)
    im.onload = () => give(() => {
      onUnit7(() => { gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE); gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, 0, 0, 0, i, 512, 512, 1, gl.RGBA, gl.UNSIGNED_BYTE, im); gl.generateMipmap(gl.TEXTURE_2D_ARRAY); });
      arts++; changed();
    });
    im.src = `${base}liquid/${i}.jpg?${meta.updated}`;
  }
  const mist = texture(4, 1, 1, new Uint8Array([0, 0, 0, 255])); let misted = 0;
  const lying = mim => {
    misted++;
    gl.activeTexture(gl.TEXTURE4); gl.bindTexture(gl.TEXTURE_2D, mist); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, mim); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR); gl.activeTexture(gl.TEXTURE0); changed();
  };
  if (fog) numbers(fogBase + fog.file, lying, shared);
  const mistWay = texture(5, 1, 1, new Uint8Array([128, 128, 0, 0]));
  const drifting = wim => {
    misted++;
    gl.activeTexture(gl.TEXTURE5); gl.bindTexture(gl.TEXTURE_2D, mistWay); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, wim); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR); gl.activeTexture(gl.TEXTURE0); changed();
  };
  if (fog) numbers(fogBase + fog.flow, drifting, shared);
  gl.activeTexture(gl.TEXTURE0);

  const eddy = whirlBase !== undefined && window.seaWhirl ? seaWhirl(gl, whirlBase, SQUARES - 1, changed) : null;

  // the tiles: fetched as they come into view, the longest unused let go of
  const has = Object.fromEntries(Object.entries(meta.has).map(([l, v]) => [l, new Set(v)])), tiles = new Map(), KEEP = 160;
  let count = 0;
  function tile(lv, x, y) {
    const key = `${lv}/${x}_${y}`; let e = tiles.get(key);
    if (!e) {
      tiles.set(key, e = { tex: null, used: 0 });
      numbers(`${base}${key}.${kind}?${meta.updated}`, im => {
        if (tiles.get(key) !== e) return;                                         // (let go of before it came)
        e.tex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, e.tex);
        gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);            // numbers, not colours
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB8, gl.RGB, gl.UNSIGNED_BYTE, im);
        for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
        changed();
      });
    }
    e.used = ++count; return e;
  }
  // before: the count when the frame began. What the frame itself uses is kept however many it is: a big screen can need more than KEEP
  function tidy(before) {
    if (tiles.size <= KEEP) return;
    for (const [k, e] of [...tiles].filter(([, e]) => e.used <= before).sort((a, b) => a[1].used - b[1].used).slice(0, tiles.size - KEEP)) { if (e.tex) gl.deleteTexture(e.tex); tiles.delete(k); }
  }

  const smooth = (a, b, v) => { v = Math.max(0, Math.min(1, (v - a) / (b - a))); return v * v * (3 - 2 * v); };
  const COS = Math.cos(35 * Math.PI / 180), UNIT = 512, YARD = 533.3333 / UNIT;  // the viewer's picture pixels, 512 a game tile
  const wrap = v => v - Math.floor(v);
  const MAIN = .75, TURNS = [0, .16, -.14, .08, -.19, .12];                     // each size of wave's turn, by its size, so it keeps it as the view zooms
  // quality: canvas pixels a screen pixel, stepped down while frames come late
  let quality = 1, late = 0, seen = 0, last = 0;
  let hushTex = null, hushed = -1;                                  // the fog of war's still places, and which of their pictures is on the card
  function pace(now) {
    const gap = now - last; last = now;
    if (gap > 250 || gap <= 0) return;
    seen++; if (gap > 48) late++;
    if (seen >= 45) { if (late > 15 && quality > .4) quality *= .75; seen = late = 0; }
  }
  return {
    sea: [17, 42, 60],                                                  // the open sea's colour in the tiles under it
    // Boats in the view, or near it: {x, y} in picture pixels, {on: [cos, sin]} the way each goes on the ground (down the page is
    // south), and the four of the shader's how: size, going, bend, come. Set by the page before each draw
    boats: [],
    hush: null,
    canvas, eddy, risen: 1, get quality() { return quality; }, set quality(v) { quality = v; }, get under() { return misted === 2; },
    // risen: how far the Maelstrom has opened, 0 to 1 (whirl.js), which the page moves on once it can be seen
    // Draws the view: cx, cy its centre and scale its screen pixels a picture pixel, w by h screen pixels, t seconds. False if it
    // shows no water, so the page can hide the canvas and rest
    draw(cx, cy, scale, w, h, t, now) {
      if (!built()) return false;
      const before = count;
      gl.useProgram(main.g);
      if (now) pace(now);
      const lv = Math.max(1, Math.min(meta.levels, meta.levels + Math.ceil(Math.log2(scale * UNIT / meta.px) - .25)));
      const side = meta.tile * UNIT / meta.px * 2 ** (meta.levels - lv), left = cx - w / 2 / scale, top = cy - h / 2 / scale, list = [];
      for (let y = Math.max(0, Math.floor(top / side)); y * side < top + h / scale; y++)
        for (let x = Math.max(0, Math.floor(left / side)); x * side < left + w / scale; x++) {
          if (!has[lv].has(`${x}_${y}`)) continue;
          // until a tile has come, its part of the coarser one it is in
          let e = tile(lv, x, y), l = lv, X = x, Y = y;
          while (!e.tex && l > 1 && l > lv - 3) { l--; X >>= 1; Y >>= 1; e = tiles.get(`${l}/${X}_${Y}`) || { tex: null }; e.used = count; }          // (in use, so not let go of below)
          const n = 2 ** (lv - l); list.push([x, y, e.tex, (x - X * n) / n, (y - Y * n) / n, 1 / n]);
        }
      tidy(before);
      if (!list.length) return false;
      const W = Math.max(1, Math.round(w * quality)), H = Math.max(1, Math.round(h * quality));
      if (canvas.width !== W || canvas.height !== H) { canvas.width = W; canvas.height = H; }
      const ypp = YARD / scale, x = Math.log2(ypp * 250), k = Math.floor(x), f = x - k, T = t * SEAFLOW_LOOK.speed;
      const sizes = [0, 1, 2, 3].map(i => 2 ** (k + i)).concat(2 ** k * .43), turning = eddy && eddy.on && eddy.ready; const risen = this.risen, wide = WHIRL.r * smooth(0, .3, risen); stir(T, turning ? sizes.concat(200) : sizes);     // (the Maelstrom's keeps one pace at any zoom)
      gl.viewport(0, 0, W, H); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
      // where the view's middle is in each square, worked out here, where numbers are long enough for the whole world
      const X = cx * YARD, Y = cy / COS * YARD, at = [];
      sizes.forEach((L, i) => {
        const turn = TURNS[(((i < 4 ? k + i : k + 3) % 6) + 6) % 6];
        for (let j = 0; j < 12; j++) { const a = MAIN - turn - j / 12 * 6.2831853, c = Math.cos(a), s = Math.sin(a); at.push(c, s, wrap((c * X - s * Y) / L), wrap((s * X + c * Y) / L)); }
      });
      gl.uniform4fv(U.turned, at); gl.uniform4f(U.w, (1 - f) * .75, .75, .75, f * .75); gl.uniform2f(U.capAt, wrap(X / (2 ** k * .5)), wrap(Y / (2 ** k * .5)));
      if (meta.flow) { const F = 4096 / meta.px, fw = meta.flow[0] * F / 2, fh = meta.flow[1] * F / 2; gl.uniform4f(U.whole, left / fw, top / fh, w / scale / fw, h / scale / fh);
        gl.uniform1f(U.low, smooth(.22, .7, scale));
        // the rolls the fog drives out: some seventy screen pixels apart at any zoom, by halves and doubles as the waves are
        const rl = Math.log2(1500 / (ypp * 70)), rk = Math.max(0, Math.floor(rl)), pace = pace_(1500 / 2 ** rk * 3) * .16 * T;
        gl.uniform4f(U.rolls, 2 ** rk, pace_(1500 / 2 ** (rk + 1) * 3) * .16 * T % 100, pace % 100, rk ? 1 - (rl - rk) : 1); gl.uniform3f(U.plain, ...this.sea.map(v => v / 255));
        // lava's and fel's own size: cells of some dozen yards, or as many as make a good size on the screen from further off
        const ml = Math.max(Math.log2(48), Math.log2(ypp * 110)), mk = Math.floor(ml - Math.log2(48)) + Math.log2(48);
        gl.uniform3f(U.molten, 2 ** mk, ml - mk, arts === 4 ? 1 : 0);
        gl.uniform2f(U.worldYards, fw * YARD, fh * YARD / COS);
        gl.uniform3f(U.whirl, ...(turning && wide > 0 ? [WHIRL.x * YARD, WHIRL.y * YARD / COS, wide * YARD] : [0, 0, 0]));
        if (fog) gl.uniform2f(U.isleYards, fog.w * YARD, fog.h * YARD / COS);
        if (fog) gl.uniform4f(U.isleAt, fw / fog.w, fh / fog.h, -fog.x / fog.w, -fog.y / fog.h); else gl.uniform4f(U.isleAt, 0, 0, -1, -1);
        // the places a page's fog of war hides ({image, version, world: its size in grid tiles}, set before each draw): no waves there
        const hz = this.hush;
        if (hz && hz.image) {
          if (hz.version !== hushed) {
            gl.activeTexture(gl.TEXTURE8);
            if (!hushTex) { hushTex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, hushTex); for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v); }
            else gl.bindTexture(gl.TEXTURE_2D, hushTex);
            gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, hz.image);
            gl.activeTexture(gl.TEXTURE0); hushed = hz.version;
          }
          gl.uniform4f(U.hushAt, fw / UNIT / hz.world[0], fh / UNIT / hz.world[1], 1, 0);
        } else gl.uniform4f(U.hushAt, 0, 0, 0, 0); }
      gl.uniform1f(U.size, 2 ** k); gl.uniform1f(U.ypp, ypp); gl.uniform1f(U.t, T % 6283.185);
      // the surf's fronts: 9 yards apart near to, further as the view draws off, so they stay lines and not a haze
      const sl = Math.max(Math.log2(9), Math.log2(ypp * 24)), sk = Math.floor(sl - Math.log2(9)) + Math.log2(9), sf = sl - sk;
      gl.uniform2fv(U.runs, [0, 1].map(i => (T * .10 * pace_(2 ** (sk + i) * 28)) % 100));      // (a hundred fronts on, all is as it was)
      gl.uniform2fv(U.foamAt, [0, 1].flatMap(i => [wrap(X / (2 ** (sk + i) * 5)), wrap(Y / (2 ** (sk + i) * 5))]));
      gl.uniform1f(U.spacing, 2 ** sk); gl.uniform1f(U.turn, sf);
      gl.uniform1f(U.surf, smooth(.09, .30, scale) * SEAFLOW_LOOK.surf); gl.uniform1f(U.near, smooth(.5, 1.3, scale));
      const strong = .35 + .65 * smooth(.05, .5, scale); gl.uniform1f(U.strong, strong); gl.uniform3f(U.look, SEAFLOW_LOOK.waves, SEAFLOW_LOOK.glints, SEAFLOW_LOOK.speed);
      gl.uniform2f(U.span, w * ypp, h * ypp / COS);
      const near = this.boats.slice(0, 12); gl.uniform1i(U.boats, near.length);
      if (near.length) {
        gl.uniform4fv(U.boat, near.flatMap(b => [(b.x - cx) * YARD, (b.y - cy) * YARD / COS, ...b.on]));
        gl.uniform4fv(U.how, near.flatMap(b => [b.size, b.going, b.bend, b.come]));
      }
      if (meta.glow && meta.flow) {
        const F = 2048 / meta.px, fw = meta.flow[0] * F, fh = meta.flow[1] * F, L = light.u;
        gl.useProgram(light.g); gl.uniform1i(L.shine, 6); gl.uniform1i(L.foams, 2); gl.uniform4f(L.whole, left / fw, top / fh, w / scale / fw, h / scale / fh); gl.uniform2f(L.res, W, H);
        gl.uniform2f(L.yards, fw * YARD, fh * YARD / COS); gl.uniform1f(L.lod, Math.max(0, Math.log2(ypp * 5 / 17))); gl.uniform1f(L.t, T % 6283.185); gl.uniform1f(L.gain, SEAFLOW_LOOK.glow);
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); gl.useProgram(main.g);
      }
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
      for (const [tx, ty, tex, u, v, n] of list) {
        if (!tex) continue;
        gl.bindTexture(gl.TEXTURE_2D, tex);
        gl.uniform4f(U.at, (tx * side - left) * scale / w, (ty * side - top) * scale / h, side * scale / w, side * scale / h); gl.uniform4f(U.cut, u, v, n, n);
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
      }
      if (turning) { const k = scale * W / w; eddy.sharp = W / w; eddy.draw(W, H, (WHIRL.x - left) * k, (WHIRL.y - top) * k, WHIRL.r * k, WHIRL.r * YARD, T, strong, this.sea, risen); gl.useProgram(main.g); }
      return true;
    }
  };
}
