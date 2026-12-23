// The first WebGL canvas waits for the browser to start its graphics up, most
// of a second in which the page stands still. A worker does that waiting
// (warm.worker.ts), and the page makes its own canvases once it is over.
const LONGEST = 3000;                       // ms: then the page does without

export function warmed(): Promise<void> {
  return new Promise<void>((done) => {
    let worker: Worker | null = null;
    const over = () => {
      clearTimeout(late);
      worker?.terminate();
      done();
    };
    const late = setTimeout(over, LONGEST);
    try {
      worker = new Worker(new URL("./warm.worker.ts", import.meta.url), { type: "module" });
      worker.onmessage = worker.onerror = over;      // (an old browser has no such canvas in a worker)
    } catch {
      over();
    }
  });
}
