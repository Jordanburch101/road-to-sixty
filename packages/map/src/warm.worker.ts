// Opens WebGL once, away from the page (warm.ts).
new OffscreenCanvas(1, 1).getContext("webgl2");
postMessage(true);
