// Mist over the relief, and clouds as thin as it (night.ts lays them between
// the light and the lamps). Both are made as Zephras Isle's mist is
// (islefog.js): soft, pale and slow, in broad shapes, without curls. Mist
// lies in the low ground of the lands that have it, ash and the plague's haze
// in theirs (scripts/relief/mists.py); the clouds are veils of the same,
// high up, over all of the world, and gone close by.
import { FOG_DECL } from "./fog";

// foggy: with the fog of war over them (fog.ts). Its looks are a large program, slow to build, which the light waits for: a page
// without it isn't given it.
export const mists = (foggy: boolean) => `#version 300 es
  precision highp float; in vec2 uv; out vec4 o; uniform vec4 view; uniform vec2 world; uniform vec3 sky; uniform float t, tile, dawn, clouds, mists;
  uniform sampler2D lies, drift;      // where it lies (mists.webp), over world grid tiles; and what it is made of (drift.webp)
  void over(inout vec4 c, vec3 light, float a){ a = clamp(a, 0., 1.); c = vec4(light * a, a) + c * (1. - a); }
  float hash(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
  // its billows at a spot: banks, and wisps on them, both bent by a third, broader one, each going its own slow way before the wind
  float billow(vec2 p, float fine){
    vec2 bend = vec2(texture(drift, p * .031 + vec2(.1, t * .00035)).r, texture(drift, p * .031 + vec2(.6 - t * .0003, .4)).r) - .5;
    float banks = texture(drift, mat2(.8, .6, -.6, .8) * p * .075 + bend * .22 - vec2(t * .0011, t * .0004)).r, wisps = texture(drift, p * vec2(.21, .29) + bend * .5 - vec2(t * .0026, t * .0007) + .37).r;
    return mix(banks, .60 * banks + .40 * wisps, fine);
  }
  ${foggy ? FOG_DECL : ""}
  void main(){
    vec2 g = view.xy + uv * view.zw; vec4 c = vec4(0.); vec3 day = sky * 1.02, pale = vec3(.81, .85, .88);
    float fine = smoothstep(18., 90., tile);
    if (mists > 0.) {
      vec4 l = texture(lies, g / world); float some = max(l.r, max(l.g, l.b));
      if (some > .015) {
        float n = billow(g, fine), lit = clamp((n - billow(g - vec2(.06, .06), fine)) * 2.2, -1., 1.) * .07;
        // the thinner it lies, the more of a billow it takes to show at all: so its edge parts into wisps
        float k = min(l.r, .82), a = smoothstep(.60 - .38 * k, 1.02 - .22 * k, n + .10) * (.25 + .75 * k) * smoothstep(.05, .22, l.r);      // (a trace of it is none: over the open sea it was a pattern)
        over(c, day * (pale + .06 * a + lit), a * (.76 + .20 * dawn) * mix(1., .60, smoothstep(120., 420., tile)));
        // ash is the same, dark, and the plague's haze a sallow one
        over(c, mix(day, vec3(1.), .2) * (vec3(.36, .31, .29) + lit), l.g * smoothstep(.34, .85, n) * .42);
        over(c, day * (vec3(.72, .60, .42) + lit), l.b * smoothstep(.30, .85, n) * .34);
      }
    }
    float high = clouds * (1. - smoothstep(80., 300., tile)) * smoothstep(3., 15., tile);      // (nor on a phone's whole world: so small they were only a pattern on the sea)
    if (high > 0.) {
      // (its own way and size, so that it never moves with the mist under it)
      vec2 p = g * .40 + vec2(-t * .008, -t * .0025) + 60.; float own = .12 + .43 * fine, n = billow(p, own), where = texture(drift, p * .021 + .7).r;      // (from far off the wisps are only busy)
      float a = smoothstep(.44, .92, n + (where - .5) * .9), lit = clamp((n - billow(p - vec2(.07, .07), own)) * 2.2, -1., 1.) * .06;
      over(c, day * (vec3(.90, .93, .96) + lit), a * .20 * high);
    }
    ${foggy ? "fogOver(c, g, day, fine);" : ""}
    c.rgb += (hash(gl_FragCoord.xy + fract(t)) - .5) / 255. * c.a; o = c;
  }`;
