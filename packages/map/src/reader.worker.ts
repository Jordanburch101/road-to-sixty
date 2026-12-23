// Reads the timeline's journeys away from the page (reader.ts), so that it
// goes on being drawn: the file fetched, unzipped and taken apart, then every
// road decoded onto the map. It starts on the file at once, and is sent the
// world when the page has it.
import { decoding, type Character, type Saved } from "./crowd";
import { tonight } from "./files";
import type { World } from "./journey";

export type Told = { file: number } | { read: number } | { saved: Omit<Saved, "characters" | "steps">; all: Character[] } | { failed: string };

const say = (told: Told, give: Transferable[] = []) => (self as unknown as Worker).postMessage(told, give);
let from!: (address: string) => void, given!: (world: World) => void;
const address = new Promise<string>((come) => (from = come)), world = new Promise<World>((come) => (given = come));
self.onmessage = ({ data }: MessageEvent<string | World>) => (typeof data === "string" ? from(data) : given(data));

async function read() {
  let last = 0;
  const saved = await (await tonight(await address)).file<Saved>("light", (share) => {
    if (share - last > 0.01 || share === 1) say({ file: (last = share) });
  });
  const work = decoding(await world, saved), many = saved.characters.length;
  for (let n = 1; ; n++) {
    const { done, value } = work.next();
    if (done) {
      const { characters: _, steps: __, ...rest } = saved;
      say({ saved: rest, all: value }, value.flatMap((c) => [c.t, c.x, c.y, c.starts, c.bands, c.boxes, c.down, c.inside].flatMap((a) => (a ? [a.buffer as ArrayBuffer] : []))));
      return;
    }
    if (n % 20 === 0) say({ read: n / many });
  }
}
read().catch((e) => say({ failed: String(e) }));
