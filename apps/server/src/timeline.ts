import { eq } from "drizzle-orm";
import { config } from "./config";
import { client, db } from "./db";
import { readableHead } from "./heads";
import { runTrail } from "./lua";
import { timelineOptOuts, trails } from "./schema";
import { FORMAT, LAUNCH, type Trail, timelineFiles, trailOf } from "@road-to-sixty/map/timeline";

// The world timeline on the website: each night, every player's Forever
// characters as nameless trails, but for the players who left it (the
// app's Account screen). Made from the stored journeys into a public
// bucket of its own, whose keys can touch nothing else.

// A day behind, so the timeline never says where anyone is now.
const LATE = 24 * 3600;
// More journeys than this share failing is a fault here, not bad journeys:
// last night's timeline stays up.
const MOST_FAILED = 0.05;

export async function inTimeline(userId: string): Promise<boolean> {
  const rows = await db.select().from(timelineOptOuts).where(eq(timelineOptOuts.userId, userId));
  return rows.length === 0;
}

export async function setTimeline(userId: string, shown: boolean): Promise<void> {
  if (shown) {
    await db.delete(timelineOptOuts).where(eq(timelineOptOuts.userId, userId));
    return;
  }
  await db.insert(timelineOptOuts).values({ userId }).onConflictDoNothing();
  await dropTrails(userId);
}

const dropTrails = (userId: string) => client`DELETE FROM trails USING characters c WHERE c.id = character_id AND c.user_id = ${userId}`;

type Head = { user_id: string; character_id: string; class: string | null; id: string; fingerprint: string };

// Every character to show, in any order, so neighbours in the files aren't
// one player's characters. A name's newest journey, as earlier ones were
// erased or a deleted namesake's; and one row a journey, as two PCs that
// named its realm two ways have one each: the one added to last.
const heads = (): Promise<Head[]> => client`
  SELECT c.user_id, c.id AS character_id, c.class, v.id, v.fingerprint FROM (
    SELECT DISTINCT ON (user_id, coalesce(journey, id::text)) * FROM (
      SELECT DISTINCT ON (user_id, realm, name) * FROM characters
      WHERE game = '_forever_' AND user_id NOT IN (SELECT user_id FROM timeline_opt_outs)
      ORDER BY user_id, realm, name, id DESC
    ) named WHERE head_version_id IS NOT NULL ORDER BY user_id, coalesce(journey, id::text), head_version_id DESC
  ) c JOIN versions v ON v.id = c.head_version_id ORDER BY random()`;

const NOTHING = new Uint8Array(0);

// A character's trail: the one kept from an earlier night, or made again
// when its journey has changed since. Null when it has nothing to show.
async function trail(h: Head): Promise<Trail | null> {
  const characterId = Number(h.character_id), versionId = Number(h.id);
  const [kept] = await db.select().from(trails).where(eq(trails.characterId, characterId));
  if (kept && kept.versionId === versionId && kept.format === FORMAT) {
    return kept.data.length > 0 ? JSON.parse(new TextDecoder().decode(Bun.gunzipSync(new Uint8Array(kept.data)))) : null;
  }
  const head = await readableHead(h.user_id, { id: versionId, characterId, fingerprint: h.fingerprint });
  if (!head) throw new Error("no file in storage");
  const made = trailOf(await runTrail(head.journey), h.class);
  // Not kept when an earlier version stood in for a missing file, which may come back.
  if (head.id === versionId) {
    const data = made ? Bun.gzipSync(JSON.stringify(made)) : NOTHING;
    // Nothing is kept for a character removed, or a player gone from the timeline, meanwhile.
    await client`
      INSERT INTO trails (character_id, version_id, format, data)
      SELECT id, ${versionId}, ${FORMAT}, ${Buffer.from(data)} FROM characters
      WHERE id = ${characterId} AND user_id NOT IN (SELECT user_id FROM timeline_opt_outs)
      ON CONFLICT (character_id) DO UPDATE SET version_id = excluded.version_id, format = excluded.format, data = excluded.data`;
  }
  return made;
}

// What latest.json says: where this night's files are, and which patches
// of the world there are. The website reads it first, and nothing is
// listed in it before it is there.
export type Latest = { build: string; made: string; patches: string[]; columns: string[] };     // columns: those of its files that aren't JSON

const bucket = () => new Bun.S3Client(config.timeline.s3);
const FOLDER = /^\d{4}-\d\d-\d\d-[0-9a-f]+\//;

// Makes and publishes the timeline. Throws, leaving the last one up, when
// the server seems at fault.
export async function publishTimeline(now = Date.now()): Promise<{ characters: number; failed: number }> {
  const started = Date.now(), rows = await heads(), files = timelineFiles(Math.floor(now / 1000) - LATE);
  let failed = 0;
  for (const h of rows) {
    try {
      const t = await trail(h);
      if (t) files.add(t);
    } catch (e) {
      if (failed++ < 5) console.error(`timeline: character ${h.character_id} couldn't be read:`, (e as Error).message);
    }
  }
  if (failed > rows.length * MOST_FAILED) throw new Error(`${failed} of ${rows.length} journeys couldn't be read, so last night's timeline stays up`);

  const s3 = bucket(), { light, home, patches } = files.done();
  // A name no one can guess from the date, as a removed night's files must not be found again.
  const build = `${new Date(now).toISOString().slice(0, 10)}-${crypto.randomUUID().slice(0, 8)}`;
  let bytes = 0;
  for (const [name, text] of [["light", light] as const, ["home", home] as const, ...patches]) {
    const data = Bun.gzipSync(text);
    bytes += data.length;
    await s3.write(`${build}/${name}.${typeof text === "string" ? "json" : "bin"}.gz`, data, { type: "application/gzip" });
  }
  // Last, so the website never finds it naming files still on their way.
  const latest: Latest = { build, made: new Date(now).toISOString(), patches: [...patches.keys()].sort(), columns: ["light", "home"] };
  await s3.write("latest.json", JSON.stringify(latest), { type: "application/json" });
  // Every other night's go at once: they hold players who have left since.
  await removeOthers(s3, build);
  console.log(`timeline: ${files.count} characters, ${failed} couldn't be read, ${patches.size} patches, ${(bytes / 1e6).toFixed(1)} MB, in ${Math.round((Date.now() - started) / 1000)} s`);
  return { characters: files.count, failed };
}

async function removeOthers(s3: Bun.S3Client, build: string) {
  for (let after: string | undefined; ; ) {
    const page = await s3.list(after ? { startAfter: after } : {}), keys = (page.contents ?? []).map((o) => o.key);
    for (const k of keys) if (FOLDER.test(k) && !k.startsWith(`${build}/`)) await s3.delete(k);
    if (!page.isTruncated || keys.length === 0) return;
    after = keys.at(-1);
  }
}

const HOUR = 3600 * 1000;
// 16:00 UTC: the small hours where the server is, and clear of its restart at 4 for updates.
const AT_HOUR = 16;
export const untilNext = (now: number) => (AT_HOUR * HOUR - (now % (24 * HOUR)) + 24 * HOUR) % (24 * HOUR) || 24 * HOUR;

// Each night, as a process of its own (timeline-run.ts): putting millions
// of points together would hold up everyone's requests here.
export function startTimeline(mode: "on" | "off") {
  if (mode === "off") return;
  const run = async () => {
    const proc = Bun.spawn([process.execPath, `${import.meta.dir}/timeline-run.ts`], { stdout: "inherit", stderr: "inherit", timeout: 2 * HOUR });
    if ((await proc.exited) !== 0) console.error("timeline: tonight's wasn't made");
  };
  const nightly = () =>
    setTimeout(() => {
      nightly();
      void run();
    }, untilNext(Date.now()));
  nightly();
  // A night missed to a restart, or the first one, is made once a deploy has settled.
  setTimeout(async () => {
    const latest = await bucket().file("latest.json").json().catch(() => null) as Latest | null;
    if (!latest || Date.now() - Date.parse(latest.made) > 25 * HOUR) void run();
  }, 5 * 60 * 1000);
}
