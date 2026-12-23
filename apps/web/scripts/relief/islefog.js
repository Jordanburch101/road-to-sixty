// Zephras Isle's mist, moving: drawn by the graphics card over the map each frame, from islefog.py's two small pictures
// of the isle. The renders have the still fog in them (islemist.py), and this goes on top and works with it: mist
// pouring off the cliffs into the fog (spill), and wisps carried over it, out to sea (drift) or round the isle (swirl).
// By the shore it only adds what moves. Further out, where the still fog thins into wisps over plain sea, it paints the
// sea over them and draws its own in their place, torn away to nothing: so the fog is never doubled. The wisps are noise slid along in two layers, each starting
// afresh while the other shows, so they flow for ever without stretching.
"use strict";
const ISLE_FOG_LOOK = { speed: 1, drift: 0.9, spill: 1, swirl: 0.1, thick: 1 };

function isleFog(meta, base, onready) {
  const canvas = document.createElement("canvas");
  const gl = canvas.getContext("webgl", { premultipliedAlpha: true, antialias: false, alpha: true });
  if (!gl) return null;                                   // no WebGL: the map stays as it is
  const VS = "attribute vec2 p; void main(){ gl_Position = vec4(p, 0., 1.); }";
  const FS = `precision highp float;
  uniform sampler2D isle, flow; uniform vec2 res, texel, corner, tiles; uniform vec4 view;   // view: the canvas's corner on the isle's picture, and its size there (0 to 1)
  uniform vec3 sea; uniform float apart, detail, t, drift, spill, swirl, thick;
  float hash(vec2 p){ p = fract(p * vec2(123.34, 345.45)); p += dot(p, p + 34.345); return fract(p.x * p.y); }
  float vn(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*f*(f*(f*6.-15.)+10.);
    return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y); }
  const mat2 R = mat2(.8, .6, -.6, .8);
  float fbm(vec2 p){ float s = 0., a = .5; for (int i = 0; i < 5; i++){ s += a * vn(p); p = R * p * 2.03 + 17.1; a *= .5; } return s / .97; }
  float fbm3(vec2 p){ float s = 0., a = .5; for (int i = 0; i < 3; i++){ s += a * vn(p); p = R * p * 2.03 + 9.7; a *= .5; } return s / .875; }
  // the billows at a spot of the sea (grid tiles): big banks, and wisps on them, bent so that they curl
  float billow(vec2 q){
    if (detail < .01) return fbm3(q * .7 + vec2(3.1, t * .02));          // from far off: broad soft shapes only
    vec2 b = vec2(fbm3(q * .85 + vec2(40., 7. + t * .02)), fbm3(q * .85 + vec2(9. - t * .017, 60.))) - .5;
    float n1 = fbm(q * vec2(1.15, 1.6) + 1.5 * b + 3.1), n2 = fbm(q * vec2(3.6, 5.) + 3. * b + vec2(11., 2. + t * .03));
    return mix(fbm3(q * .7 + vec2(3.1, t * .02)), .62 * n1 + .38 * n2, detail);
  }
  float carried(vec2 q, vec2 way, float rate){          // the billows carried along way, in two layers that take turns
    float a = fract(t * rate), c = fract(t * rate + .5), wa = 1. - abs(2. * a - 1.);
    float na = billow(q - way * (a - .5) / rate * .05), nc = billow(q - way * (c - .5) / rate * .05 + 23.7);
    return mix(nc, na, wa);
  }
  void main(){
    vec2 uv = view.xy + vec2(gl_FragCoord.x, res.y - gl_FragCoord.y) / res * view.zw;
    if (uv.x < 0. || uv.y < 0. || uv.x > 1. || uv.y > 1.) { gl_FragColor = vec4(0.); return; }
    vec4 s = texture2D(isle, uv);
    float D = s.r * s.r * 1.75, up = s.b * 600.;
    vec2 q = corner + uv * tiles;
    vec4 fl = texture2D(flow, uv);
    float close = min(1., fl.b * 2.), edge = 1. - clamp(fl.b * 2. - 1., 0., 1.);   // to the shore from the sea, and to it from inland
    vec2 away = fl.rg * 2. - 1.;                                         // the way mist runs here (islefog.py's flow)
    vec2 e = texel * 26.;                                               // out at sea, the wide way out from the isle
    vec2 g = vec2(texture2D(isle, uv - vec2(e.x, 0.)).r - texture2D(isle, uv + vec2(e.x, 0.)).r,
                  texture2D(isle, uv - vec2(0., e.y)).r - texture2D(isle, uv + vec2(0., e.y)).r);
    vec2 wide = g / (length(g) + .012);
    vec2 way = wide * drift * (.55 + .75 * smoothstep(.1, 1., D)) + vec2(-wide.y, wide.x) * swirl + vec2(.15, .11);      // and before the wind the waves run with (seaflow.js)
    float n = carried(q, way, .045);
    float n_lit = carried(q - vec2(.05, .05), way, .045);              // a little to the north-west, for light
    float wisp = clamp((n - .35) / .27, 0., 1.);
    float over = pow(clamp(D / 1.15, 0., 1.), .8) * wisp * wisp * .55;   // by the shore, over the render's own fog
    // The outer fog, all of it ours. Its reach swells and draws back as slow shapes pass through it, and the thinner it
    // lies the more of a billow it takes to show at all, so its edge is torn into wisps that part and dissolve
    float swell = fbm3(q * .75 - vec2(t * .021, t * .013)), Do = D * (.60 + .95 * swell);
    float far = 1. - smoothstep(.05, .95, Do), torn = clamp((n - .34 - .07 * far) / (.25 + .06 * far), 0., 1.);
    torn *= torn * (3. - 2. * torn) * .5 + .5;
    float fullo = clamp((Do - .35) / 1., 0., 1.);
    float outer = pow(clamp(Do / 1.15, 0., 1.), .70) * mix(torn, .62 + .38 * torn, fullo) * .95 * smoothstep(0., .22, Do);
    // clear of the shore, and of the floating stones and chains, which stand in the render
    float standing = (1. - fl.a) * 2.;
    float take = (1. - smoothstep(.62, 1.12, D)) * (1. - min(1., standing)) * step(.01, thick);
    // the sea is painted well past the last of the fog, and stops nowhere: it gives way to the map's own pixel by pixel
    // over a wide band, as the two can be a shade apart. (Short of the picture's east side, where the mainland begins)
    vec2 rim = smoothstep(vec2(0.), vec2(.14), uv) * (1. - smoothstep(vec2(.76, .86), vec2(.92, 1.), uv));
    float speck = hash(gl_FragCoord.xy * .713 + 3.1);
    if (apart < .5 && take > 0. && rim.x * rim.y < 1.) { if (speck > rim.x * rim.y) { gl_FragColor = vec4(0.); return; } }

    // from far off the wisps are only busy: a plain soft ring in their place, that swells a little here and there
    float ring = smoothstep(.10, 1.25, D) * (.62 + .30 * smoothstep(.35, .65, n));
    float m = mix(over * detail, mix(ring, outer, detail), take);
    m *= s.g * edge;
    // mist pouring off the edges. Each strand is found by going back up the way it ran: the noise is gathered along
    // that line, so strands bend with the cliff faces, keep to the gullies and run on into the banks on the water
    float pour = 0.;
    float ashore = smoothstep(2., 60., up);
    float reach = mix(close * .62, exp(-up / 250.), ashore) * edge * smoothstep(.0, .12, D);
    if (spill * detail > .01 && reach > .02) {
      vec2 pic = tiles * vec2(1., ${meta.cos.toFixed(5)}), at = uv; float sum = 0., tot = 0.;
      float a0 = fract(t * .16), a1 = fract(t * .16 + .5), w0 = 1. - abs(2. * a0 - 1.), w1 = 1. - w0;
      for (int i = 0; i < 22; i++) {
        float s = float(i) * .026;                                      // tiles back up the strand
        float d0 = (s - a0 * .36 - .10) / .075, d1 = (s - a1 * .36 - .10) / .075;
        float w = w0 * exp(-d0 * d0) + w1 * exp(-d1 * d1);
        // nothing finer than two of these steps, or the steps themselves show as ripples across the strand
        vec2 p = at * pic;
        sum += w * (vn(p * 4.5) * .45 + vn(p * 10. + 5.) * .37 + vn(p * 18. + 31.) * .18); tot += w;
        vec2 f = texture2D(flow, at).rg * 2. - 1.;
        at -= f / max(length(f), .3) * .026 / pic;
      }
      float strand = sum / max(tot, .001);
      // a gully lies lower than the ground to its sides: mist gathers there, and ridges stand out of it. Four spots
      // together, as the picture's heights go in steps
      vec2 side = vec2(-away.y, away.x) * texel;
      float hollow = (texture2D(isle, uv + side * 5.).b + texture2D(isle, uv - side * 5.).b
                    + texture2D(isle, uv + side * 8.).b + texture2D(isle, uv - side * 8.).b) * 150. - up;
      strand += clamp(hollow / 160., -.07, .06) * ashore;
      // a thin curtain, thicker towards the cliff's foot, that the strands only make denser and lighter: no hard edges
      float veil = smoothstep(.30, .72, strand) * (.75 + .5 * smoothstep(.3, .7, n));
      pour = smoothstep(0., 1., reach) * veil * spill * .85 * detail;
    }
    float a = clamp((1. - (1. - m) * (1. - pour)) * thick, 0., 1.);
    vec3 c = vec3(206., 217., 224.) / 255. * (.88 + .10 * a) + clamp((n - n_lit) * 2.6, -1., 1.) * vec3(.086, .071, .051);
    float grain = (hash(gl_FragCoord.xy * .37) - .5) / 255.;            // so that the faintest mist doesn't show in bands
    if (apart > .5) {
      // over moving water (seaflow.js paints the sea): the mist alone, and the shadow it throws on the water south-east of it
      float shade = clamp((n_lit - .36) / .26, 0., 1.); shade *= shade * smoothstep(.06, .55, D) * take * s.g * detail * .34 * thick;
      gl_FragColor = vec4(c * a + (vec3(.012, .03, .045) * shade + grain * step(.002, a)) * (1. - a), 1. - (1. - a) * (1. - shade)); return;
    }
    gl_FragColor = vec4(c * a + sea * take * (1. - a) + grain * max(a, take), 1. - (1. - take) * (1. - a));
  }`;
  const sh = (k, src) => { const o = gl.createShader(k); gl.shaderSource(o, src); gl.compileShader(o); return o; };
  // built in the background where the browser can: it takes seconds, and asked for at once held the whole page up
  const aside = gl.getExtension("KHR_parallel_shader_compile");
  const pr = gl.createProgram(); gl.attachShader(pr, sh(gl.VERTEX_SHADER, VS)); gl.attachShader(pr, sh(gl.FRAGMENT_SHADER, FS));
  gl.bindAttribLocation(pr, 0, "p"); gl.linkProgram(pr);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
  const NAMES = ["isle", "flow", "res", "texel", "corner", "tiles", "view", "sea", "apart", "detail", "t", "drift", "spill", "swirl", "thick"];
  let ready = false, loaded = 0, u = null, failed = false; const waiting = [];
  function built() {
    if (u || failed) return !failed;
    if (aside && !gl.getProgramParameter(pr, aside.COMPLETION_STATUS_KHR)) { if (onready) setTimeout(onready, 150); return false; }
    if (!gl.getProgramParameter(pr, gl.LINK_STATUS)) { failed = true; console.error("fog shader", gl.getProgramInfoLog(pr), ...gl.getAttachedShaders(pr).map(s => gl.getShaderInfoLog(s))); return false; }
    gl.useProgram(pr); u = Object.fromEntries(NAMES.map(n => [n, gl.getUniformLocation(pr, n)])); gl.uniform1i(u.isle, 0); gl.uniform1i(u.flow, 1);
    for (const give of waiting) give();
    return true;
  }
  [meta.file, meta.flow].forEach((file, unit) => {
    ((window.reliefSheets ||= {})[base + file] ||= fetch(base + file).then(r => r.ok ? r.blob() : Promise.reject(new Error(file)))).then(b => createImageBitmap(b, { colorSpaceConversion: "none", premultiplyAlpha: "none" })).then(img => { waiting.push(() => {        // (read away from the page, and given to the card once the shader is built: either held the page up)
      gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
      gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img);
      for (const [k, v] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR]]) gl.texParameteri(gl.TEXTURE_2D, k, v); });
      if (++loaded === 2) { ready = true; if (onready) onready(); }
    }).catch(e => console.warn("mist:", e));
  });
  return {
    canvas,
    get ready() { return ready && built(); },
    // whether any of it is in a view of the map (x0, y0, x1, y1 in map pixels)
    seen: (x0, y0, x1, y1) => x1 > meta.x + meta.w * .18 && x0 < meta.x + meta.w * .7 && y1 > meta.y + meta.h * .18 && y0 < meta.y + meta.h * .78,
    apart: false,                                                       // whether seaflow.js's moving water lies under it, and paints the sea there
    sea: [30, 63, 82],                                                  // the open sea's colour in the tiles under it (continent.py)
    // drawn for that view, w by h pixels, at a time in seconds
    draw(x0, y0, x1, y1, w, h, time, look = ISLE_FOG_LOOK) {
      if (!ready || !built()) return false;
      if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
      gl.viewport(0, 0, w, h); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
      gl.uniform2f(u.res, w, h); gl.uniform2f(u.texel, 1 / meta.size[0], 1 / meta.size[1]);
      gl.uniform2f(u.corner, meta.corner[0], meta.corner[1]); gl.uniform2f(u.tiles, meta.w / meta.tile, meta.h / (meta.tile * meta.cos));
      gl.uniform4f(u.view, (x0 - meta.x) / meta.w, (y0 - meta.y) / meta.h, (x1 - x0) / meta.w, (y1 - y0) / meta.h);
      gl.uniform3f(u.sea, ...this.sea.map(v => v / 255));
      // how much of its detail to show, by how near the view is (screen pixels a map pixel): none from afar, all close up
      const near = Math.min(1, Math.max(0, (w * 1.5 / (devicePixelRatio || 1) / (x1 - x0) - 0.07) / 0.15));
      gl.uniform1f(u.detail, near * near * (3 - 2 * near));
      gl.uniform1f(u.apart, this.apart ? 1 : 0); gl.uniform1f(u.t, time * look.speed);
      for (const k of ["drift", "spill", "swirl", "thick"]) gl.uniform1f(u[k], look[k]);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      return true;
    },
  };
}
