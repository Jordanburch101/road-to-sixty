// The world a map page opens on: our own relief, whose files
// scripts/relief/webworld.py makes.
import { readHeights, type Lean, type World } from "./journey";
import { readFloors } from "./under";

export async function openWorld(base: string): Promise<World> {
  const { world, whole } = await openLand(base);
  await whole;
  return world;
}

// The land alone, to be shown at once. whole: until its heights are there too, before which no place, road or name may be put on it.
export async function openLand(base: string): Promise<{ world: World; whole: Promise<unknown> }> {
  const answer = await fetch(`${base}/relief.json`);
  if (!answer.ok) throw new Error(`relief.json: ${answer.status}`);
  const world = (await answer.json()) as World, { lean } = world;
  const whole = lean ? Promise.all([
    loadHeights(lean, `${base}/${lean.heights}`),
    // (without them every road is over the land, as it was)
    loadFloors(lean, `${base}/${world.ground.living}`).catch((e) => console.warn("No floors under the ground:", e)),
  ]) : Promise.resolve();
  whole.catch(() => {});        // (met by whoever waits for it)
  return { world, whole };
}

async function loadFloors(lean: Lean, folder: string) {
  const [table, file] = await Promise.all([fetch(`${folder}/floors.json`), fetch(`${folder}/floors.bin`)]);
  if (!table.ok || !file.ok) throw new Error(`${folder}/floors: ${table.status}, ${file.status}`);
  const zipped = await file.blob();
  lean.floors = readFloors(await new Response(zipped.stream().pipeThrough(new DecompressionStream("gzip"))).arrayBuffer(), await table.json());
}

async function loadHeights(lean: Lean, src: string) {
  const answer = await fetch(src);
  if (!answer.ok) throw new Error(`${src}: ${answer.status}`);
  // The pixels as they were saved: a browser may otherwise fit them to the screen's colours.
  const picture = await createImageBitmap(await answer.blob(), { colorSpaceConversion: "none", premultiplyAlpha: "none" });
  const canvas = new OffscreenCanvas(picture.width, picture.height), pen = canvas.getContext("2d", { willReadFrequently: true })!;
  pen.drawImage(picture, 0, 0);
  readHeights(lean, picture.width, picture.height, pen.getImageData(0, 0, picture.width, picture.height).data);
}
