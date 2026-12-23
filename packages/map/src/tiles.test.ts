import { afterEach, expect, test } from "bun:test";
import { createFile, fromBlocks } from "./tiles";

// A file as blocks.py writes it.
function file(tiles: [string, number[]][]) {
  const head = 4 + tiles.length * 20, table = [tiles.length], body: number[] = [];
  for (const [name, bytes] of tiles) {
    table.push(...name.split("/").map(Number), head + body.length, bytes.length);
    body.push(...bytes);
  }
  return new Uint8Array([...new Uint8Array(Uint32Array.from(table).buffer), ...body]);
}
const ground = { sea: "", living: "", tiles: "t", first: 1, side: 4, have: [[1, 1, btoa("\x01")], [2, 1, btoa("\x02")], [3, 2, btoa("\x21")], [9, 9, ""]] as [number, number, string][] };
const real = globalThis.fetch;
afterEach(() => void (globalThis.fetch = real));
const bytes = async (b: Blob) => [...new Uint8Array(await b.arrayBuffer())];

test("a tile is there as soon as its own bytes are", () => {
  const f = createFile(), all = file([["5/0/0", [1, 2]], ["5/1/0", [3, 4, 5]]]);
  for (const b of all.slice(0, 45)) f.take(new Uint8Array([b]));
  expect(f.tile("5/0/0")).toBeNull();
  f.take(all.slice(45, 47));
  expect([...f.tile("5/0/0")!]).toEqual([1, 2]);
  expect(f.tile("5/1/0")).toBeNull();
  f.take(all.slice(47));
  expect([...f.tile("5/1/0")!]).toEqual([3, 4, 5]);
  expect(f.tile("5/9/9")).toBeUndefined();
});

test("a file larger than the room made for it at first", () => {
  const f = createFile(), long = Array.from({ length: 300_000 }, (_, i) => i % 251), all = file([["5/0/0", long]]);
  for (let at = 0; at < all.length; at += 40_000) f.take(all.slice(at, at + 40_000));
  expect(Buffer.from(f.tile("5/0/0")!).equals(Buffer.from(long))).toBe(true);
});

test("which tiles there are", () => {
  const t = fromBlocks(ground, "");
  expect([t.has(0, 0, 0), t.has(1, 0, 0), t.has(1, 1, 0), t.has(2, 0, 0), t.has(2, 1, 0), t.has(2, 2, 1)]).toEqual([true, false, true, true, false, true]);
  expect([t.has(2, 3, 0), t.has(2, -1, 0), t.has(2, 0, 2), t.has(7, 0, 0)]).toEqual([false, false, false, false]);
});

test("tiles of one file ask for it once, and the first levels are one file", async () => {
  const asked: string[] = [];
  globalThis.fetch = (async (u: string) => {
    asked.push(u);
    return new Response(u.includes("first") ? file([["0/0/0", [7]], ["1/1/0", [8]]]) : file([["3/4/0", [1]], ["3/7/3", [2, 3]]]));
  }) as unknown as typeof fetch;
  const t = fromBlocks(ground, "b");
  expect(await Promise.all(["0/0/0", "1/1/0", "3/4/0", "3/7/3"].map(async (n) => bytes(await t.read(n))))).toEqual([[7], [8], [1], [2, 3]]);
  await t.read("3/4/0");
  expect(asked).toEqual(["b/t/first.bin", "b/t/3/1_0.bin"]);
  expect(t.read("3/5/0")).rejects.toThrow("no tile 3/5/0");
});

test("a file that broke off is asked for again", async () => {
  let n = 0;
  const all = file([["3/0/0", [1]], ["3/1/0", [2]]]);
  globalThis.fetch = (async () => {
    if (n++ > 0) return new Response(all);
    return new Response(new ReadableStream({ start(on) { on.enqueue(all.slice(0, 45)); }, pull(on) { on.error(new Error("lost")); } }));
  }) as unknown as typeof fetch;
  expect(await bytes(await fromBlocks(ground, "").read("3/1/0"))).toEqual([2]);
  expect(n).toBe(2);
});

test("a block is fetched ahead if it has any tile, and only then", async () => {
  const asked: string[] = [];
  globalThis.fetch = (async (u: string) => {
    asked.push(u);
    return new Response(file([["2/2/1", [5]]]));
  }) as unknown as typeof fetch;
  const t = fromBlocks({ ...ground, first: 0 }, "b");
  t.warmBlock(2, 0, 0);
  t.warmBlock(2, 4, 0);
  t.warmBlock(9, 0, 0);
  expect(await bytes(await t.read("2/2/1"))).toEqual([5]);
  expect(asked).toEqual(["b/t/2/0_0.bin"]);
});
