// The world timeline's files, which the server makes each night
// (apps/server/src/timeline.ts), read from wherever they are kept.

import { unpacked } from "./columns";

// An answer that tells how much of it has come. A host that had the browser
// unzip it gives no size to go by: then it nears the end and never says so.
function counted(answer: Response, tell: (share: number) => void): Response {
  const size = answer.headers.get("content-encoding") ? 0 : Number(answer.headers.get("content-length"));
  let come = 0;
  return new Response(answer.body!.pipeThrough(new TransformStream<Uint8Array, Uint8Array>({
    transform(piece, on) {
      come += piece.length;
      tell(size > 0 ? come / size : 1 - Math.exp(-come / 8e6));
      on.enqueue(piece);
    },
  })));
}

export type Tonight = Awaited<ReturnType<typeof tonight>>;
// The newest night's files, by name, and the patches it has.
// from: the address of their folder.
export async function tonight(from: string) {
  // Never from the browser's cache: the files it names go when the next night's are made.
  const answer = await fetch(`${from}/latest.json`, { cache: "no-cache" });
  if (!answer.ok) throw new Error(`latest.json: ${answer.status}`);
  const { build, patches, columns } = (await answer.json()) as { build: string; patches: string[]; columns?: string[] };       // columns: the files that are as columns.ts has them
  return {
    patches,
    // They are kept zipped, and unzipped here unless the host had the browser
    // do it already, as some do for the name (Astro's own, locally).
    // tell: how much of it has come, when that can be known.
    async file<T>(name: string, tell?: (share: number) => void): Promise<T> {
      const whole = columns?.includes(name) ?? false, answer = await fetch(`${from}/${build}/${name}.${whole ? "bin" : "json"}.gz`);
      if (!answer.ok) throw new Error(`${name}: ${answer.status}`);
      const data = await (tell ? counted(answer, tell) : answer).blob(), [a, b] = new Uint8Array(await data.slice(0, 2).arrayBuffer());
      const open = new Response(a === 0x1f && b === 0x8b ? data.stream().pipeThrough(new DecompressionStream("gzip")) : data);
      return whole ? (unpacked(new Uint8Array(await open.arrayBuffer())) as T) : open.json();
    },
  };
}
