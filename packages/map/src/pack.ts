// A ground's tiles from one PMTiles file (scripts/relief/webpack.py), read a
// piece at a time with range requests: a plain file store is all it needs.
// A tile is asked for as "zoom/x/y".
import { PMTiles } from "pmtiles";

export function fromPack(file: string): (tile: string) => Promise<Blob> {
  const pack = new PMTiles(new URL(file, location.href).href);
  return async (tile) => {
    const [z, x, y] = tile.split("/").map(Number), found = await pack.getZxy(z, x, y);
    if (!found) throw new Error(`${file}: no tile ${tile}`);
    return new Blob([found.data]);
  };
}
