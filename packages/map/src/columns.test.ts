import { expect, test } from "bun:test";
import { asText, packed, unpacked } from "./columns";
import { decode, type Saved } from "./crowd";
import type { World } from "./journey";

const world: World = { size: 512, depth: 7, continents: { 0: { dx: 0, dy: 0 } }, ground: { sea: "", tiles: "", first: 0, side: 4, have: [], living: "" }, zones: [] };
const run = (c: number, d: string) => ({ c, t: 5, x: -7, y: 9, d });
const saved = {
  launch: 1, until: 9, tick: 2, step: 2, simulated: 0,
  characters: [
    { k: "MAGE", l: [[0, 1]] as [number, number][], o: [[0, 9]] as [number, number][], p: [run(0, "1,-1,0;63,64,-64;65,-8192,1000000"), run(9, "3,3,3;4,4,4"), run(0, "")] },
    { k: "ROGUE", l: [[0, 1]] as [number, number][], o: [[0, 9]] as [number, number][], p: [run(0, "2000000,-1000000000,1000000000")] },
  ],
};

test("roads come back as they were, small steps and large", () => {
  expect(asText(unpacked<Saved>(packed(saved)))).toEqual(saved);
});

// (the second run's continent has no map: its steps must still be passed over)
test("the map decodes them as it does steps kept as text", () => {
  expect(decode(world, unpacked<Saved>(packed(saved)))).toEqual(decode(world, saved));
});

test("a file cut short is not taken for whole", () => {
  expect(() => unpacked(packed(saved).slice(0, -1))).toThrow("not whole");
});
