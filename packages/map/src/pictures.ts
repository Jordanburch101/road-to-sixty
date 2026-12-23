// Pictures for a canvas, each kept on a canvas of its own. Drawn from an <img>
// or an ImageBitmap, Chrome sent a large one to the graphics card again each
// time (8 ms a cloud); from a canvas it is there already (0.05 ms).
export type Pictures = {
  // The picture, or null until it has come; asked for unless load is false.
  get(src: string, load?: boolean): HTMLCanvasElement | null;
  // Asks for one; done once it has come, or never will.
  load(src: string): Promise<void>;
  // Those asked for and still on their way.
  coming(): Promise<void>[];
  // Milliseconds since a picture came, to fade it in.
  age(picture: HTMLCanvasElement): number;
};

async function fetched(src: string): Promise<Blob> {
  const answer = await fetch(src);
  if (!answer.ok) throw new Error(`${src}: ${answer.status}`);
  return answer.blob();
}

// most: how many to keep, the longest unused going first. onReady: told of each that comes. read: where from, if not each by its address.
export function createPictures(most: number | (() => number), onReady: () => void, read = fetched): Pictures {
  type Entry = { picture: HTMLCanvasElement | null; come: Promise<void> | null };      // come: until it has
  const kept = new Map<string, Entry>(), since = new WeakMap<HTMLCanvasElement, number>();
  async function fetchInto(src: string, entry: Entry) {
    const bitmap = await createImageBitmap(await read(src));
    if (kept.get(src) === entry) {      // (not let go while on its way)
      const picture = document.createElement("canvas");
      picture.width = bitmap.width;
      picture.height = bitmap.height;
      picture.getContext("2d")!.drawImage(bitmap, 0, 0);
      entry.picture = picture;
      since.set(picture, performance.now());
      onReady();
    }
    bitmap.close();
  }
  const self: Pictures = {
    get(src, load = true) {
      const found = kept.get(src);
      if (found) {
        kept.delete(src);       // used now, so the last to go
        kept.set(src, found);
        return found.picture;
      }
      if (!load) return null;
      const entry: Entry = { picture: null, come: null };
      kept.set(src, entry);
      entry.come = fetchInto(src, entry).catch((error) => console.warn(error)).then(() => void (entry.come = null));
      const room = typeof most === "number" ? most : most();
      while (kept.size > room) {
        const [oldest, gone] = kept.entries().next().value!;
        kept.delete(oldest);
        if (gone.picture) gone.picture.width = 0;      // its memory back now, not when the browser gets to it
      }
      return null;
    },
    load(src) {
      self.get(src);
      return kept.get(src)?.come ?? Promise.resolve();
    },
    coming: () => [...kept.values()].flatMap((entry) => entry.come ?? []),
    age: (picture) => performance.now() - (since.get(picture) ?? 0),
  };
  return self;
}
