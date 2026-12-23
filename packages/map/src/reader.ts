// The timeline's journeys, read by a worker (reader.worker.ts) or, where that
// cannot be, on the page itself in pieces.
import { decodeInPieces, type Character, type Saved } from "./crowd";
import type { Tonight } from "./files";
import type { World } from "./journey";
import type { Told } from "./reader.worker";

export type Read = { saved: Omit<Saved, "characters" | "steps">; all: Character[] };

// from: the address of the nightly files. Starts at once; the world is given once it is there.
export function createReader(from: string, tell: (part: "file" | "read", share: number) => void) {
  let worker: Worker | null = null;
  try {
    worker = new Worker(new URL("./reader.worker.ts", import.meta.url), { type: "module" });
  } catch (e) {
    console.warn("The journeys are read on the page:", e);
  }
  worker?.postMessage(from);
  const reading = new Promise<Read>((done, failed) => {
    if (!worker) return failed(new Error("no worker"));
    worker.onerror = (e) => failed(new Error(e.message || "the worker did not start"));
    worker.onmessage = ({ data }: MessageEvent<Told>) => {
      if ("file" in data) tell("file", data.file);
      else if ("read" in data) tell("read", data.read);
      else if ("failed" in data) failed(new Error(data.failed));
      else {
        tell("read", 1);
        done(data);
      }
    };
  });
  reading.catch(() => {});           // (met below)
  return {
    async read(world: World, night: Tonight, pause: () => Promise<void>): Promise<Read> {
      try {
        worker?.postMessage(world);
        return await reading;
      } catch (e) {
        console.warn("The journeys are read on the page:", e);
        const { characters, steps, ...saved } = await night.file<Saved>("light", (share) => tell("file", share));
        return { saved, all: await decodeInPieces(world, { ...saved, characters, steps }, pause, (share) => tell("read", share)) };
      } finally {
        worker?.terminate();
      }
    },
  };
}
