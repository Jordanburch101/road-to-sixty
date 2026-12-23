import { afterEach, beforeEach, expect, mock, spyOn, test } from "bun:test";
import type { CharacterInfo, Settings } from "@road-to-sixty/api";
import { deleteEverything } from "../src/account";
import { config, timelineMode } from "../src/config";
import { db } from "../src/db";
import * as lua from "../src/lua";
import { timelineOptOuts, trails } from "../src/schema";
import * as storage from "../src/storage";
import { type Latest, publishTimeline, untilNext } from "../src/timeline";
import { asText, unpacked } from "@road-to-sixty/map/columns";
import { LAUNCH, STEP, TICK, type Trail, timelineFiles, trailOf } from "@road-to-sixty/map/timeline";
import { call, journey, newDevice, reset, savedFile, session, upload, workAll } from "./helpers";

const s3 = new Bun.S3Client(config.timeline.s3);
const names = async () => ((await s3.list()).contents ?? []).map((o) => o.key).sort();
const unzip = async (key: string) => asText(unpacked(Bun.gunzipSync(new Uint8Array(await s3.file(key).arrayBuffer()))));
type Light = { until: number; characters: Trail[] };
async function published() {
  const latest = (await s3.file("latest.json").json()) as Latest;
  return { latest, light: (await unzip(`${latest.build}/light.bin.gz`)) as Light };
}

beforeEach(async () => {
  await reset();
  await fetch(`${config.timeline.s3.endpoint}/${config.timeline.s3.bucket}`, { method: "PUT" });
  for (const key of await names()) await s3.delete(key);
});
afterEach(() => mock.restore());
beforeEach(() => void spyOn(console, "log").mockImplementation(() => {}));

const DAY = 24 * 3600;
// The night these tests are in, long enough after launch.
const NOW = (LAUNCH + 10 * DAY) * 1000;
// A character that logs on at t, walks north, and logs off.
const walk = (t: number, fields: object = {}) =>
  journey({ class: "MAGE", events: session(t), levels: { 10: { t } }, segments: [{ c: 0, t, x: 1000, y: -2000, m: 0, d: "10,50,0;10,50,0;10,0,60" }], ...fields });
const FOREVER = { game: "_forever_", realm: "Secret Realm", name: "Ann Hidden" };
async function add(player: string, name: string, saved = walk(LAUNCH + 100), extra: Record<string, string> = {}) {
  const pc = await newDevice(player, "Desk");
  expect((await upload(pc.token, savedFile(saved), { ...FOREVER, name, ...extra })).ok).toBe(true);
  await workAll();
  return pc.token;
}

test("a night's files hold each character's road, and nothing that names anyone", async () => {
  await add("player-one", "Ann Hidden", walk(LAUNCH + 100, {
    journeyId: "Player-77-0ABC:123",
    people: { "Player-1-0001": { name: "Bob Other", guild: "Quiet Guild", groups: { server: 2 } } },
    events: [...session(LAUNCH + 100), [LAUNCH + 130, "zone", 0, 1000, -2000, 1411]],
  }));
  expect(await publishTimeline(NOW)).toEqual({ characters: 1, failed: 0 });
  const { latest, light } = await published();
  expect(light.characters).toEqual([{ k: "MAGE", l: [[50, 10]], o: [[50, 110]], p: [expect.objectContaining({ c: 0, t: 50, x: 500, y: -1000 })] }]);
  let all = await s3.file("latest.json").text();
  for (const key of await names()) if (key.endsWith(".gz")) all += JSON.stringify(await unzip(key));
  for (const secret of ["Ann", "Hidden", "Secret", "Realm", "player-one", "Player-", "0ABC", "Bob", "Quiet", "1411", "Desk"]) expect(all).not.toContain(secret);
  expect(await names()).toEqual(expect.arrayContaining(["latest.json", `${latest.build}/light.bin.gz`]));
});

test("a player who leaves is in no file after the next night, and comes back when they say so", async () => {
  const token = await add("player-one", "Ann Hidden");
  await add("player-two", "Cat Seen", walk(LAUNCH + 100, { class: "ROGUE" }));
  await publishTimeline(NOW);
  const first = await names();
  const settings = async (init?: RequestInit) => (await (await call(token, "/v1/settings", init)).json()) as Settings;
  const change = (timeline: unknown) => ({ method: "PATCH", body: JSON.stringify({ timeline }), headers: { "content-type": "application/json" } });
  expect(await settings()).toEqual({ timeline: true });
  expect(await settings(change(false))).toEqual({ timeline: false });
  expect(await settings()).toEqual({ timeline: false });
  expect(await db.select().from(trails)).toHaveLength(1);

  await publishTimeline(NOW + DAY * 1000);
  expect((await published()).light.characters.map((c) => c.k)).toEqual(["ROGUE"]);
  // The night they were still in can't be fetched either.
  for (const key of first.filter((k) => k !== "latest.json")) expect(await s3.exists(key)).toBe(false);

  expect((await call(token, "/v1/settings", change("no"))).status).toBe(400);
  await settings(change(false));      // twice is fine
  expect(await settings(change(true))).toEqual({ timeline: true });
  expect((await publishTimeline(NOW)).characters).toBe(2);
});

test("a removed character and a deleted player are gone the next night, trail and all", async () => {
  const token = await add("player-one", "Ann Hidden");
  await add("player-two", "Cat Seen");
  await publishTimeline(NOW);
  const [c] = (await (await call(token, "/v1/characters")).json()) as CharacterInfo[];
  expect((await call(token, `/v1/characters/${c!.id}`, { method: "DELETE" })).ok).toBe(true);
  expect(await db.select().from(trails)).toHaveLength(1);
  await db.insert(timelineOptOuts).values({ userId: "player-two" });
  await deleteEverything("player-two");
  expect(await db.select().from(trails)).toHaveLength(0);
  expect(await db.select().from(timelineOptOuts)).toHaveLength(0);
  expect((await publishTimeline(NOW)).characters).toBe(0);
});

test("nothing under a day old shows, and it does once it is old enough, without the journey changing", async () => {
  const now = NOW / 1000;
  await add("player-one", "Ann Hidden", walk(LAUNCH + 100, {
    events: [...session(LAUNCH + 100), ...session(now - DAY / 2)],
    segments: [{ c: 0, t: LAUNCH + 100, x: 0, y: 0, d: "10,50,0" }, { c: 1, t: now - DAY / 2, x: 900, y: 900, d: "10,50,0" }],
  }));
  await publishTimeline(NOW);
  let [c] = (await published()).light.characters;
  expect([c!.p.map((r) => r.c), c!.o.length]).toEqual([[0], 1]);
  const read = spyOn(lua, "runTrail");
  await publishTimeline(NOW + DAY * 1000);
  [c] = (await published()).light.characters;
  expect([c!.p.map((r) => r.c), c!.o.length]).toEqual([[0, 1], 2]);
  expect(read).not.toHaveBeenCalled();      // from the trail kept
});

test("a changed journey is read again, and only that one", async () => {
  const token = await add("player-one", "Ann Hidden");
  await add("player-two", "Cat Seen");
  await publishTimeline(NOW);
  await upload(token, savedFile(walk(LAUNCH + 100, { events: [...session(LAUNCH + 100), ...session(LAUNCH + 5000)] })), FOREVER);
  await workAll();
  const read = spyOn(lua, "runTrail");
  await publishTimeline(NOW);
  expect(read).toHaveBeenCalledTimes(1);
});

test("other games, names from before an Erase and a journey two PCs named two ways don't count twice", async () => {
  const stamped = (id: string, t: number) => walk(t, { journeyId: id });
  await add("player-one", "Ann Hidden", stamped("Player-1-A:1", LAUNCH + 100));
  await add("player-one", "Ann Hidden", stamped("Player-1-A:1", LAUNCH + 100), { realm: "Normal" });
  await add("player-one", "Cat Seen", stamped("Player-1-B:1", LAUNCH + 100));
  await add("player-one", "Cat Seen", stamped("Player-1-B:2", LAUNCH + 900));
  await add("player-one", "Era Only", walk(LAUNCH + 100), { game: "_classic_era_" });
  expect((await publishTimeline(NOW)).characters).toBe(2);
});

test("when the journeys can't be read, last night's timeline stays up", async () => {
  await add("player-one", "Ann Hidden");
  await publishTimeline(NOW);
  const before = await names();
  await db.delete(trails);
  spyOn(console, "error").mockImplementation(() => {});
  spyOn(storage, "getPackedIfThere").mockRejectedValue(new Error("storage is down"));
  await expect(publishTimeline(NOW + DAY * 1000)).rejects.toThrow("1 of 1");
  expect(await names()).toEqual(before);
});

test("a trail keeps near the road, and the patches hold what the light file leaves out", () => {
  // A wavy walk: 20 yards to either side every 40 north.
  const steps = Array.from({ length: 400 }, (_, i) => `5,10,${Math.round(20 * Math.sin((i + 1) / 4) - 20 * Math.sin(i / 4))}`);
  const t = trailOf(`class MAGE\nfrom ${LAUNCH}\nto ${LAUNCH + 3000}\nrun 0 ${LAUNCH} 0 0 ${steps.join(";")}`, null)!;
  const files = timelineFiles(LAUNCH + 10 * DAY);
  expect(files.add(t)).toBe(true);
  expect(files.add({ ...t, o: [[10 * DAY, 10 * DAY + 5]] })).toBe(false);      // all of it too new: uses no run's number
  files.add({ ...t, k: "ROGUE" });
  const { light, patches } = files.done(), count = (d: string) => (d ? d.split(";").length + 1 : 1);
  const few = count((asText(unpacked(light)) as Light).characters[0]!.p[0]!.d), all = count(t.p[0]!.d);
  const lines = [...patches.values()].flatMap((p) => JSON.parse(p) as [number, number, number, number, string][]);
  expect(few).toBeLessThan(all / 3);
  expect(lines.filter(([run]) => run === 0).reduce((n, l) => n + count(l[4]), 0)).toBe(all - few);
  expect(new Set(lines.map(([run]) => run))).toEqual(new Set([0, 1]));
  expect(patches.size).toBe(4);       // 4,000 yards north, either side of the middle, in patches of 2,133
  expect([TICK, STEP]).toEqual([2, 2]);
});

test("a session a crash cut short ends at the last thing seen in it, and a seeded journey shows nothing", async () => {
  const text = async (j: object) => lua.runTrail(new TextEncoder().encode((await import("./helpers")).lua(j)));
  const crashed = trailOf(await text(walk(LAUNCH + 100, { events: [[LAUNCH + 100, "on", 0, 0, 0, 5], [LAUNCH + 200, "die", 0, 0, 0], ...session(LAUNCH + 5000)] })), null);
  expect(crashed!.o).toEqual([[50, 100], [2500, 2560]]);
  expect(await text(walk(LAUNCH + 100, { seeded: true }))).toBe("");
  expect(trailOf(await text(walk(LAUNCH - 9000)), null)).toBeNull();      // only played before launch
});

test("it is off unless told otherwise, and runs at 16:00 UTC", () => {
  expect(timelineMode(undefined)).toBe("off");
  expect(timelineMode("on")).toBe("on");
  expect(() => timelineMode("yes")).toThrow("TIMELINE");
  const hour = 3600 * 1000, day = Date.UTC(2026, 11, 16);
  expect([15, 16, 17].map((h) => untilNext(day + h * hour) / hour)).toEqual([1, 24, 23]);
});

test("the home page's copy is smaller, and counts everyone by day", () => {
  const steps = Array.from({ length: 2000 }, (_, i) => `5,${Math.round(30 * Math.cos(i / 9))},${Math.round(30 * Math.sin(i / 9) + 6)}`).join(";");
  const walker = (k: string, at: number, level: number) =>
    trailOf(`class ${k}\nlevel ${LAUNCH + at + 5000} ${level}\nfrom ${LAUNCH + at}\nto ${LAUNCH + at + 10000}\nrun 0 ${LAUNCH + at} 0 0 ${steps}`, null)!;
  const files = timelineFiles(LAUNCH + 3 * DAY);
  for (const t of [walker("MAGE", 0, 60), walker("ROGUE", DAY, 12), walker("DRUID", 2 * DAY, 60)]) files.add(t);
  const { light, home } = files.done(), small = asText(unpacked(home)) as Light & { tick: number; step: number; days: number[][] };
  expect(small.days).toEqual([[1, 1], [2, 1], [3, 2]]);
  expect(small.characters.map((c) => c.k)).toEqual(["MAGE", "ROGUE", "DRUID"]);
  expect([small.tick, small.step, small.until]).toEqual([60, 30, 3 * 24 * 60]);
  expect(small.characters[0]!.o).toEqual([[0, 167]]);
  expect(home.length).toBeLessThan(light.length / 2);
});
