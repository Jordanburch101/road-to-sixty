// A ground's tiles from one PMTiles file (scripts/relief/webpack.py), read a
// piece at a time with range requests: a plain file store is all it needs.
// A tile is asked for as "zoom/x/y".
import { FetchSource, PMTiles } from "pmtiles";

export function fromPack(file: string): (tile: string) => Promise<Blob> {
  // Chrome sends requests for parts of one file one after another while its cache may keep them: a screen of tiles
  // took 5 s, not 0.2 s. The library knows of it on Windows alone, but it is so on a Mac and on Android too.
  const source = new FetchSource(new URL(file, location.href).href);
  source.chromeWindowsNoCache = true;
  const pack = new PMTiles(source);
  return async (tile) => {
    const [z, x, y] = tile.split("/").map(Number), found = await pack.getZxy(z, x, y);
    if (!found) throw new Error(`${file}: no tile ${tile}`);
    return new Blob([found.data]);
  };
}
