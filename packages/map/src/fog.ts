// Fog of war over the parts of each zone's map a journey hasn't uncovered (#373, a prototype of five looks to pick
// from). Its pictures are made by apps/web/scripts/relief/fog.py: fog.webp, the level each spot was uncovered at,
// how much an exploration overlay covers it, and the level its zone was first entered at; and land.webp, the land's
// slopes, how far a spot stands over the land about it, and its height. Drawn in the mists' own pass (mists.ts),
// over them.

// What the page sets: the look (0 none, 1 to 5), and the level the journey has reached.
export const fog = { mode: 0, level: 60, changed: () => {} };
export const FOG_LOOKS = ["Off", "Unpainted", "Fog bank", "Haze", "Dusk", "Cloud deck"];

export const FOG_DECL = `
  uniform sampler2D fogs, land; uniform vec2 fogWorld; uniform float fogMode, fogLevel;
  // hidden at one of the mask's samples: covered by an overlay not yet uncovered at this level
  // (or anywhere in a zone not yet entered)
  float hid(ivec2 p){ vec4 f = texelFetch(fogs, clamp(p, ivec2(0), textureSize(fogs, 0) - 1), 0); return max(f.g * step(fogLevel + .5, f.r * 63.75), f.a * step(fogLevel + .5, f.b * 63.75)); }
  float fresh(ivec2 p){ vec4 f = texelFetch(fogs, clamp(p, ivec2(0), textureSize(fogs, 0) - 1), 0); return step(fogLevel + .5, f.b * 63.75); }
  // between the samples, as a picture is: so the edge is smooth, and levels are never mixed
  float hidden(vec2 g){
    vec2 s = g / fogWorld * vec2(textureSize(fogs, 0)) - .5; ivec2 i = ivec2(floor(s)); vec2 f = fract(s);
    return mix(mix(hid(i), hid(i + ivec2(1, 0)), f.x), mix(hid(i + ivec2(0, 1)), hid(i + ivec2(1, 1)), f.x), f.y);
  }
  float freshAt(vec2 g){
    vec2 s = g / fogWorld * vec2(textureSize(fogs, 0)) - .5; ivec2 i = ivec2(floor(s)); vec2 f = smoothstep(0., 1., fract(s));
    return mix(mix(fresh(i), fresh(i + ivec2(1, 0)), f.x), mix(fresh(i + ivec2(0, 1)), fresh(i + ivec2(1, 1)), f.x), f.y);
  }
  // softened over r tiles: thirteen samples in two rings
  float softly(vec2 g, float r){
    // its edge wanders a little, a hundred yards at most, so an overlay's square corners read as fog's
    g += (vec2(texture(drift, g * .33).r, texture(drift, g * .33 + .5).r) - .5) * .55;
    float a = hidden(g) * 2.;
    for (int k = 0; k < 6; k++) { float an = float(k) * 1.0472; vec2 d = vec2(cos(an), sin(an)); a += hidden(g + d * r) + hidden(g + d.yx * vec2(-1., 1.) * r * .5); }
    return a / 14.;
  }
  vec3 landAt(vec2 g){ return texture(land, g / fogWorld).rgb; }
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
      // 2 Fog bank: Zephras Isle's fog, a thick bank lying on the land not seen, its south face seen in shade; ridges stand
      // out of its top, lit from the north-west; a zone never entered lies deeper under it
      float T = .14, top = softly(g + vec2(0., T), .2), body = top;
      for (int k = 0; k < 3; k++) body = max(body, softly(g + vec2(0., T * float(k) / 3.), .2));
      if (body < .003) return;
      vec2 p = g + vec2(0., T);
      float deep = freshAt(p), n = billow(p * 1.6, fine), lit = clamp((n - billow(p * 1.6 - vec2(.05, .05), fine)) * 2.6, -1., 1.);
      vec3 Lt = landAt(g); float ridge = smoothstep(.02, .30, Lt.g - .5) * .8 * (1. - deep * .5);
      float ta = smoothstep(.22, .55, top * (.55 + .65 * n + .2 * deep) - ridge * top);
      float ba = smoothstep(.25, .6, body * (.6 + .5 * n) - ridge * body * 1.2);
      over(c, day * (vec3(.60, .65, .72) + (n - .5) * .12), ba * .70);
      float n2 = billow(p * 3.4 + 7., fine);
      over(c, day * (vec3(.80, .84, .88) + (n - .5) * .30 + (n2 - .5) * .12 + lit * .20), ta * (.62 + .25 * n + .12 * deep));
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
  }
`;
