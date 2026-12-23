// A ground's tiles, kept in small files of 4 by 4 with the first levels in one
// (scripts/relief/blocks.py, which has the format). A browser and Cloudflare
// keep such files, as they don't the pieces of one great one, and a screen of
// tiles is a few requests. A tile is asked for as "zoom/x/y", and is there as
// soon as its own bytes have come, not the whole file's.
import type { Ground } from "./journey";

const KEPT = 96;                        // files kept whole, the longest unused going first: a tile asked for next to one that was there is there at once
const TRIES = [500, 2500];              // milliseconds after which a file that didn't come is asked for again

export type Tiles = {
  has(z: number, x: number, y: number): boolean;      // open sea is not in any file
  read(tile: string): Promise<Blob>;
  // Has the file with this tile, its first, fetched behind whatever is wanted now.
  warmBlock(z: number, x: number, y: number): void;
};

// A file on its way: its tiles are taken out of it as they come.
export function createFile() {
  let bytes = new Uint8Array(1 << 16), come = 0;
  let table: Map<string, [number, number]> | null = null;
  function grow(size: number) {
    if (size <= bytes.length) return;
    const wider = new Uint8Array(size);
    wider.set(bytes.subarray(0, come));
    bytes = wider;
  }
  return {
    take(piece: Uint8Array) {
      grow(come + piece.length > bytes.length ? Math.max(come + piece.length, bytes.length * 2) : 0);
      bytes.set(piece, come);
      come += piece.length;
      if (table || come < 4) return;
      const view = new DataView(bytes.buffer), many = view.getUint32(0, true);
      if (come < 4 + many * 20) return;
      table = new Map();
      let end = 0;
      for (let k = 0; k < many; k++) {
        const [z, x, y, from, size] = [0, 4, 8, 12, 16].map((n) => view.getUint32(4 + k * 20 + n, true));
        table.set(`${z}/${x}/${y}`, [from, size]);
        end = Math.max(end, from + size);
      }
      grow(end);
    },
    // The tile's picture; null while it isn't there yet, undefined if it is in no such file.
    tile(name: string): Uint8Array<ArrayBuffer> | null | undefined {
      if (!table) return null;
      const at = table.get(name);
      return at && (at[0] + at[1] <= come ? bytes.slice(at[0], at[0] + at[1]) : null);
    },
  };
}

export function fromBlocks(ground: Ground, base: string): Tiles {
  const bits = ground.have.map(([, , text]) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0)));
  type Open = { file: ReturnType<typeof createFile>; more: Promise<void>; over: boolean; failed?: unknown };      // more: until some more of it has come
  const open = new Map<string, Open>();

  async function fetchInto(name: string, it: Open, came: () => void, priority: RequestPriority) {
    for (let n = 0; ; n++) {
      try {
        const answer = await fetch(`${base}/${ground.tiles}/${name}.bin`, { priority });
        if (!answer.ok) throw new Error(`${name}.bin: ${answer.status}`);
        it.file = createFile();         // (from its start, if this is not the first try)
        const reader = answer.body!.getReader();
        for (;;) {
          const { done, value } = await reader.read();
          if (done) return;
          it.file.take(value);
          came();
        }
      } catch (e) {
        if (n >= TRIES.length) throw e;
        await new Promise((done) => setTimeout(done, TRIES[n]));
      }
    }
  }
  const fileOf = (z: number, x: number, y: number) => (z <= ground.first ? "first" : `${z}/${Math.floor(x / ground.side)}_${Math.floor(y / ground.side)}`);
  function get(name: string, priority: RequestPriority = "auto"): Open {
    const found = open.get(name);
    if (found) {
      open.delete(name);                // used now, so the last to go
      open.set(name, found);
      return found;
    }
    let came = () => {};
    const it: Open = { file: createFile(), more: Promise.resolve(), over: false };
    const wait = () => (it.more = new Promise((done) => (came = done)));
    wait();
    open.set(name, it);
    fetchInto(name, it, () => {
      came();
      wait();
    }, priority).catch((e) => {
      it.failed = e;
      open.delete(name);                // (asked for afresh next time)
    }).finally(() => {
      it.over = true;
      came();
    });
    for (const [old, { over }] of open) {
      if (open.size <= KEPT) break;
      if (over) open.delete(old);
    }
    return it;
  }

  function has(z: number, x: number, y: number) {
    const [w, h] = ground.have[z] ?? [0, 0], n = y * w + x;
    return x >= 0 && y >= 0 && x < w && y < h && ((bits[z][n >> 3] >> (n & 7)) & 1) === 1;
  }
  return {
    has,
    warmBlock(z, x, y) {
      for (let k = 0; k < ground.side ** 2; k++) if (has(z, x + (k % ground.side), y + Math.floor(k / ground.side))) return void get(fileOf(z, x, y), "low");
    },
    async read(tile) {
      const [z, x, y] = tile.split("/").map(Number);
      const it = get(fileOf(z, x, y));
      for (;;) {
        const { more, over } = it, found = it.file.tile(tile);
        if (found) return new Blob([found]);
        if (over || found === undefined) throw it.failed ?? new Error(`no tile ${tile}`);
        await more;
      }
    },
  };
}
