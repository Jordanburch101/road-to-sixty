// The world a map page opens on: our own relief, whose files
// scripts/relief/webworld.py makes.
import { layStreets, pavedBy, readHeights, type Lean, type Streets, type World } from "./journey";
import { readFloors } from "./under";

// A file whole, asked for once more if it breaks off: the map can't be without these. Never through a blob: Chrome fails
// one made from a file the page asked for early (a preload) that is still on its way.
async function whole(src: string): Promise<ArrayBuffer> {
  for (let tries = 0; ; tries++) {
    try {
      const answer = await fetch(src);
      if (!answer.ok) throw new Error(`${src}: ${answer.status}`);
      return await answer.arrayBuffer();
    } catch (e) {
      if (tries > 0) throw e;
    }
  }
}
const json = async (src: string) => JSON.parse(new TextDecoder().decode(await whole(src)));

export async function openWorld(base: string): Promise<World> {
  const { world, lifted } = await openLand(base);
  await lifted;
  return world;
}

// The land alone, to be shown at once. lifted: when its heights are there too, before which no place, road or name may be put on it.
export async function openLand(base: string): Promise<{ world: World; lifted: Promise<unknown> }> {
  const world = (await json(`${base}/relief.json`)) as World, { lean } = world;
  // (without its streets a city's roads lie as the land under it does; without floors every road is over the land)
  const streets: Promise<Streets[]> = lean ? json(`${base}/${world.ground.living}/streets.json`).catch((e) => (console.warn("No streets of the cities:", e), [])) : Promise.resolve([]);
  const lifted = lean ? Promise.all([
    loadHeights(lean, `${base}/${lean.heights}`).then(async () => layStreets(lean, await streets)),
    loadFloors(lean, `${base}/${world.ground.living}`, streets).catch((e) => console.warn("No floors under the ground:", e)),
  ]) : Promise.resolve();
  lifted.catch(() => {});       // (met by whoever waits for it)
  return { world, lifted };
}

async function loadFloors(lean: Lean, folder: string, streets: Promise<Streets[]>) {
  const [table, zipped] = await Promise.all([json(`${folder}/floors.json`), whole(`${folder}/floors.bin`)]);
  lean.floors = readFloors(await new Response(new Response(zipped).body!.pipeThrough(new DecompressionStream("gzip"))).arrayBuffer(), table, pavedBy(lean, await streets));
}

async function loadHeights(lean: Lean, src: string) {
  // The pixels as they were saved: a browser may otherwise fit them to the screen's colours.
  const picture = await createImageBitmap(new Blob([await whole(src)]), { colorSpaceConversion: "none", premultiplyAlpha: "none" });
  const canvas = new OffscreenCanvas(picture.width, picture.height), pen = canvas.getContext("2d", { willReadFrequently: true })!;
  pen.drawImage(picture, 0, 0);
  readHeights(lean, picture.width, picture.height, pen.getImageData(0, 0, picture.width, picture.height).data);
}
