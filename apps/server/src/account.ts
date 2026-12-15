import type { CharacterInfo, DeviceInfo, RestoreResponse, Settings, VersionInfo } from "@road-to-sixty/api";
import { TransactionRollbackError, and, desc, eq, inArray, isNull, lt, or, sql } from "drizzle-orm";
import { alias } from "drizzle-orm/pg-core";
import { config } from "./config";
import { db, lockFiles } from "./db";
import { type Device, pcName } from "./devices";
import { runWindows } from "./lua";
import { pcRoutes } from "./pc";
import { characters, devices, jobs, user, versionParents, versions } from "./schema";
import { exportSlot, exports, restoreSlot, restores } from "./limits";
import { rowId } from "./ids";
import { readableHead } from "./heads";
import { getPackedIfThere, remove, removeAll, unpack } from "./storage";
import { currentIds } from "./sync";
import { inTimeline, setTimeline } from "./timeline";
import { zip } from "./zip";

const HISTORY = 100;
// The export holds every journey uncompressed, so it is refused past this.
const MAX_EXPORT = 512 * 1024 * 1024;

export type Character = typeof characters.$inferSelect;

// The character with this id, if it belongs to the PC's player.
export async function own(device: Device, id: string): Promise<Character | null> {
  const n = rowId(id);
  if (n === null) return null;
  const [c] = await db
    .select()
    .from(characters)
    .where(and(eq(characters.id, n), eq(characters.userId, device.userId)));
  return c ?? null;
}

// The name of the PC whose upload made each of these merged versions.
async function madeBy(ids: number[]): Promise<Map<number, string>> {
  if (ids.length === 0) return new Map();
  const upload = alias(versions, "upload");
  const rows = await db
    .select({ id: versionParents.versionId, name: devices.name })
    .from(versionParents)
    .innerJoin(upload, and(eq(upload.id, versionParents.parentId), eq(upload.kind, "upload")))
    .innerJoin(devices, eq(devices.id, upload.deviceId))
    .where(inArray(versionParents.versionId, ids));
  return new Map(rows.map((r) => [r.id, r.name]));
}

// The version each of these restores brought back.
async function restoredFrom(ids: number[]): Promise<Map<number, { id: number; createdAt: string }>> {
  if (ids.length === 0) return new Map();
  const source = alias(versions, "source");
  const rows = await db
    .select({ id: versionParents.versionId, sourceId: source.id, createdAt: source.createdAt })
    .from(versionParents)
    .innerJoin(source, eq(source.id, versionParents.parentId))
    .where(inArray(versionParents.versionId, ids));
  return new Map(rows.map((r) => [r.id, { id: r.sourceId, createdAt: r.createdAt.toISOString() }]));
}

const info = (d: typeof devices.$inferSelect): DeviceInfo => ({
  id: d.id,
  name: d.name,
  platform: d.platform,
  appVersion: d.appVersion,
  addonVersion: d.addonVersion,
  lastSeenAt: d.lastSeenAt?.toISOString() ?? null,
});

// Characters as folder names: no slashes or characters Windows refuses, and
// no leading dots, so a realm named ".." can't put a file outside the
// folder the zip unpacks into.
export const safe = (s: string) =>
  s.replace(/[\\/:*?"<>|\u0000-\u001f]/g, "_").replace(/^\.+/, (dots) => "_".repeat(dots.length)) || "_";

const mine = (device: Device, id: string) => and(eq(devices.id, id), eq(devices.userId, device.userId), isNull(devices.revokedAt));

// Which of the player's rows are current, counting rows with nothing merged yet.
async function current(userId: string): Promise<Set<number>> {
  return currentIds(
    await db
      .select({ id: characters.id, game: characters.game, realm: characters.realm, name: characters.name })
      .from(characters)
      .where(eq(characters.userId, userId)),
  );
}

// The account API (spec, "Account API"), for the app's window.
export const account = pcRoutes()
  .get("/characters", async ({ device }): Promise<CharacterInfo[]> => {
    const rows = await db
      .select({ c: characters, head: versions })
      .from(characters)
      .innerJoin(versions, eq(versions.id, characters.headVersionId))
      .where(eq(characters.userId, device!.userId))
      .orderBy(characters.id);
    const from = await madeBy(rows.map((r) => r.head.id));
    const now = await current(device!.userId);
    return rows.map(({ c, head }) => ({
      id: c.id,
      game: c.game,
      realm: c.realm,
      name: c.name,
      class: c.class,
      level: c.level,
      played: c.played,
      lastPlayedAt: c.lastPlayedAt?.toISOString() ?? null,
      syncedAt: head.createdAt.toISOString(),
      syncedFrom: from.get(head.id) ?? null,
      earlier: !now.has(c.id),
    }));
  })

  .get("/characters/:id/versions", async ({ device, params, set }): Promise<VersionInfo[] | { error: string }> => {
    const c = await own(device!, params.id);
    if (!c) {
      set.status = 404;
      return { error: "no such character" };
    }
    const shown = and(eq(versions.characterId, c.id), inArray(versions.kind, ["merged", "restore"]), isNull(versions.prunedAt));
    const recent = await db.select().from(versions).where(shown).orderBy(desc(versions.id)).limit(HISTORY);
    // Past the newest 100, the one version kept for each week, so the
    // clean-up never keeps a version the player can't get back to.
    const older =
      recent.length === HISTORY
        ? await db
            .select()
            .from(versions)
            .where(and(shown, eq(versions.weekly, true), lt(versions.id, recent.at(-1)!.id)))
            .orderBy(desc(versions.id))
        : [];
    const rows = [...recent, ...older];
    const from = await madeBy(rows.filter((v) => v.kind === "merged").map((v) => v.id));
    const restored = await restoredFrom(rows.filter((v) => v.kind === "restore").map((v) => v.id));
    return rows.map((v) => ({
      id: v.id,
      kind: v.kind as "merged" | "restore",
      createdAt: v.createdAt.toISOString(),
      level: v.level,
      from: from.get(v.id) ?? null,
      restoredFrom: restored.get(v.id) ?? null,
      current: v.id === c.headVersionId,
    }));
  })

  .post("/characters/:id/restore", async ({ device, params, body, set }): Promise<RestoreResponse | { error: string }> => {
    if (!restores.take(device!.userId)) {
      set.status = 429;
      set.headers["retry-after"] = String(restores.retryAfter(device!.userId));
      return { error: "too many restores; try again later" };
    }
    const c = await own(device!, params.id);
    const id = rowId((body as { version?: unknown } | null)?.version);
    const [source] =
      c && id !== null
        ? await db
            .select()
            .from(versions)
            .where(
              and(eq(versions.id, id), eq(versions.characterId, c.id), inArray(versions.kind, ["merged", "restore"]), isNull(versions.prunedAt)),
            )
        : [];
    if (!c || !source) {
      set.status = 404;
      return { error: "no such version" };
    }
    if (source.id === c.headVersionId) {
      set.status = 400;
      return { error: "that is already the current version" };
    }
    if (!restoreSlot.take()) {
      set.status = 429;
      set.headers["retry-after"] = "5";
      return { error: "the server is busy; try again in a moment" };
    }
    try {
      // Worked out before anything is written: a fault here answers 500 and
      // leaves the journey as it was.
      const packed = await getPackedIfThere(c.userId, source.fingerprint);
      if (!packed) {
        console.error(`restore: version ${source.id} has no file in storage (character ${c.id})`);
        set.status = 410;
        return { error: "that version's file is missing on the server; pick another" };
      }
      // A current version whose file is missing doesn't stop the restore,
      // which is the player's way out of it (#114): what it took out is
      // worked out from the nearest version the head was made from whose
      // file is there, or is nothing. Play only the lost file held can't be
      // seen, so a PC that hasn't taken the restore in yet may bring it
      // back with its upload: the one way that play comes back at all.
      const [current] = await db.select().from(versions).where(eq(versions.id, c.headVersionId!));
      const from = await readableHead(c.userId, current!);
      const removed = from ? await runWindows(from.journey, unpack(packed)) : [];
      // The restore, its parent and the head move are one change: a merge
      // finishing in between must either see all of it or none.
      const version = await db
        .transaction(async (tx) => {
          // The character first, as removing it and delete everything lock it
          // first too: taken in another order, a restore and a delete running
          // together could each wait on the other.
          await tx.select({ id: characters.id }).from(characters).where(eq(characters.id, c.id)).for("no key update");
          // The clean-up marks a version pruned before deleting its file, and
          // waits on this lock: so either it sees the restore's new row, which
          // shares the source's file, and keeps the file, or the source is
          // already marked and the restore is refused.
          const [still] = await tx
            .select({ id: versions.id })
            .from(versions)
            .where(and(eq(versions.id, source.id), isNull(versions.prunedAt)))
            .for("share");
          if (!still) return "gone" as const;
        // The version being replaced is kept for good, so the player can
        // always switch back.
        await tx.update(versions).set({ weekly: true }).where(eq(versions.id, c.headVersionId!));
          const [made] = await tx
            .insert(versions)
            .values({
              characterId: c.id,
              deviceId: device!.id,
              kind: "restore",
              fingerprint: source.fingerprint,
              rawSize: source.rawSize,
              dataVersion: source.dataVersion,
              level: source.level,
              removed: JSON.stringify(removed),
              status: "accepted",
            })
            .returning({ id: versions.id });
          await tx.insert(versionParents).values({ versionId: made!.id, parentId: source.id });
          const moved = await tx
            .update(characters)
            .set({ headVersionId: made!.id, level: source.level, updatedAt: new Date() })
            .where(and(eq(characters.id, c.id), sql`${characters.headVersionId} IS NOT DISTINCT FROM ${c.headVersionId}::bigint`))
            .returning({ id: characters.id });
          if (moved.length === 0) tx.rollback();
          return made!.id;
        })
        .catch((e) => {
          if (e instanceof TransactionRollbackError) return null;
          throw e;
        });
      if (version === "gone") {
        set.status = 404;
        return { error: "no such version" };
      }
      if (version === null) {
        set.status = 409;
        return { error: "the journey changed just now; try again" };
      }
      return { version };
    } finally {
      restoreSlot.give();
    }
  })

  // Spec 2026-10-15 journeys, "Removing a character". Its files go after its
  // rows, each only when no other version of the account has it.
  .delete("/characters/:id", async ({ device, params, set }) => {
    const c = await own(device!, params.id);
    if (!c) {
      set.status = 404;
      return { error: "no such character" };
    }
    // The current journey goes last: removed first, the earlier one would
    // become current again and be handed to every PC, where a journey from
    // before stamps merges into whatever character has the name now.
    const named = await db
      .select({ id: characters.id })
      .from(characters)
      .where(and(eq(characters.userId, c.userId), eq(characters.game, c.game), eq(characters.realm, c.realm), eq(characters.name, c.name)));
    if (named.every((r) => r.id <= c.id) && named.some((r) => r.id < c.id)) {
      set.status = 409;
      return { error: "Remove this character's earlier journeys first" };
    }
    const files = await db.transaction(async (tx) => {
      // The character first, in the same order as a restore (see there).
      await tx.select({ id: characters.id }).from(characters).where(eq(characters.id, c.id)).for("update");
      // Locked, so the worker's claim skips them; a job it already took
      // shows as running, and its commit would meet a deleted row.
      const held = await tx.select({ state: jobs.state }).from(jobs).where(eq(jobs.characterId, c.id)).for("update");
      if (held.some((j) => j.state === "running")) return null;
      const theirs = tx.select({ id: versions.id }).from(versions).where(eq(versions.characterId, c.id));
      const fps = await tx.selectDistinct({ fp: versions.fingerprint }).from(versions).where(eq(versions.characterId, c.id));
      await tx.delete(jobs).where(eq(jobs.characterId, c.id));
      await tx.delete(versionParents).where(or(inArray(versionParents.versionId, theirs), inArray(versionParents.parentId, theirs)));
      await tx.delete(versions).where(eq(versions.characterId, c.id));
      await tx.delete(characters).where(eq(characters.id, c.id));
      return fps.map((f) => f.fp);
    });
    if (files === null) {
      set.status = 409;
      return { error: "Its latest upload is being merged; try again in a minute" };
    }
    // Under the account's file lock, as the clean-up deletes: an upload
    // storing the same file meanwhile either has its row in already, or
    // stores the file again after this (#112).
    await db.transaction(async (tx) => {
      await lockFiles(tx, c.userId);
      for (const fp of files) {
        const [shared] = await tx
          .select({ id: versions.id })
          .from(versions)
          .innerJoin(characters, eq(characters.id, versions.characterId))
          .where(and(eq(characters.userId, c.userId), eq(versions.fingerprint, fp)))
          .limit(1);
        if (!shared) await remove(c.userId, fp);
      }
    });
    return { ok: true };
  })

  .get("/settings", async ({ device }): Promise<Settings> => ({ timeline: await inTimeline(device!.userId) }))

  .patch("/settings", async ({ device, body, set }): Promise<Settings | { error: string }> => {
    const timeline = (body as { timeline?: unknown } | null)?.timeline;
    if (typeof timeline !== "boolean") {
      set.status = 400;
      return { error: "timeline is true or false" };
    }
    await setTimeline(device!.userId, timeline);
    return { timeline };
  })

  .get("/devices", async ({ device }): Promise<DeviceInfo[]> =>
    (
      await db
        .select()
        .from(devices)
        .where(and(eq(devices.userId, device!.userId), isNull(devices.revokedAt)))
        .orderBy(sql`${devices.lastSeenAt} DESC NULLS LAST`, devices.name)
    ).map(info),
  )

  .patch("/devices/:id", async ({ device, params, body, set }): Promise<DeviceInfo | { error: string }> => {
    const name = pcName((body as { name?: unknown } | null)?.name);
    if (!name) {
      set.status = 400;
      return { error: "a PC needs a name" };
    }
    const [renamed] = await db.update(devices).set({ name }).where(mine(device!, params.id)).returning();
    if (!renamed) {
      set.status = 404;
      return { error: "no such PC" };
    }
    return info(renamed);
  })

  // Each character's current journey as the game would save it, so a
  // player can keep it, or put it back in their SavedVariables folder.
  .get("/export", async ({ device, set }) => {
    if (!exports.take(device!.userId)) {
      set.status = 429;
      set.headers["retry-after"] = String(exports.retryAfter(device!.userId));
      return { error: "too many downloads; try again later" };
    }
    const rows = await db
      .select({ c: characters, head: versions })
      .from(characters)
      .innerJoin(versions, eq(versions.id, characters.headVersionId))
      .where(eq(characters.userId, device!.userId))
      .orderBy(characters.id);
    const now = await current(device!.userId);
    if (rows.reduce((sum, r) => sum + r.head.rawSize, 0) > MAX_EXPORT) {
      set.status = 413;
      return { error: "too big to download in one go" };
    }
    if (!exportSlot.take()) {
      set.status = 429;
      set.headers["retry-after"] = "30";
      return { error: "the server is busy; try again in a moment" };
    }
    try {
      const files = [];
      const missing: string[] = [];
      for (const { c, head } of rows) {
        // An earlier journey of a name sits beside the current one.
        const file = now.has(c.id) ? safe(c.name) : `${safe(c.name)} (earlier ${c.id})`;
        const name = `${safe(c.game)}/${safe(c.realm)}/${file}.lua`;
        // One character's missing file leaves that one out, not the whole
        // download (#114).
        const packed = await getPackedIfThere(c.userId, head.fingerprint);
        if (!packed) {
          console.error(`export: character ${c.id}'s head, version ${head.id}, has no file in storage`);
          missing.push(name);
          continue;
        }
        const data = Buffer.concat([new TextEncoder().encode("RoadToSixtyCharDB = "), unpack(packed), new TextEncoder().encode("\n")]);
        files.push({ name, data: new Uint8Array(data) });
      }
      if (missing.length > 0) {
        const note = ["These journeys are missing on the server, so they aren't in this download:", ...missing, ""].join("\n");
        files.push({ name: "Missing.txt", data: new TextEncoder().encode(note) });
      }
      return new Response(zip(files), {
        headers: { "content-type": "application/zip", "content-disposition": 'attachment; filename="road-to-sixty.zip"' },
      });
    } finally {
      exportSlot.give();
    }
  })

  // The token stops working at once; the PC's journeys stay where they are.
  .delete("/devices/:id", async ({ device, params, set }) => {
    const [gone] = await db
      .update(devices)
      .set({ revokedAt: new Date() })
      .where(mine(device!, params.id))
      .returning({ id: devices.id });
    if (!gone) {
      set.status = 404;
      return { error: "no such PC" };
    }
    return { ok: true };
  })

  // Deleting everything takes a fresh Battle.net sign-in on the delete page
  // (src/delete.ts): a PC token alone may have come from a code the player
  // was tricked into approving (#99). An app from before says this.
  .delete("/account", ({ set }) => {
    set.status = 403;
    return { error: `Delete everything now asks you to sign in with Battle.net: update the app, or open ${DELETE_PAGE}` };
  });

// The page the app opens for Delete everything.
export const DELETE_PAGE = `${new URL(config.auth.url).origin}/delete`;

// Spec, "Deleting an account". Every PC is unlinked first so nothing new
// arrives; the player's sign-in on the delete page stays until the end, so
// if anything fails part way they can try again from there. Files go before
// rows, and once more after, for a merge or upload that stored one meanwhile.
export async function deleteEverything(userId: string) {
  await db
    .update(devices)
    .set({ revokedAt: new Date() })
    .where(and(eq(devices.userId, userId), isNull(devices.revokedAt)));
  const theirs = db.select({ id: characters.id }).from(characters).where(eq(characters.userId, userId));
  await db.delete(jobs).where(inArray(jobs.characterId, theirs));
  await removeAll(userId);
  await db.transaction(async (tx) => {
    // Locked first, so an upload or merge adding a character, version or
    // job for this player now waits for the delete and then fails on the
    // rows it is gone from (its file goes with the last removeAll). Without
    // it, a row added between two of the deletes below makes the next fail
    // on its foreign key, leaving rows whose files are gone.
    await tx.select({ id: user.id }).from(user).where(eq(user.id, userId)).for("update");
    await tx.select({ id: characters.id }).from(characters).where(eq(characters.userId, userId)).for("update");
    // Again: an upload that got past the token check may have queued one.
    await tx.delete(jobs).where(inArray(jobs.characterId, theirs));
    const theirVersions = tx.select({ id: versions.id }).from(versions).where(inArray(versions.characterId, theirs));
    await tx.delete(versionParents).where(inArray(versionParents.versionId, theirVersions));
    await tx.delete(versions).where(inArray(versions.characterId, theirs));
    await tx.delete(characters).where(eq(characters.userId, userId));
    await tx.delete(devices).where(eq(devices.userId, userId));
    // Sessions, Battle.net accounts and device codes go with the user.
    await tx.delete(user).where(eq(user.id, userId));
  });
  // ponytail: an upload still reading its body can store a file after this
  // one; a sweep for files with no rows if that ever turns up.
  await removeAll(userId);
}
