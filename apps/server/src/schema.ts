import { sql } from "drizzle-orm";
import { bigint, bigserial, boolean, customType, index, integer, pgTable, primaryKey, text, timestamp, unique } from "drizzle-orm/pg-core";
import { user } from "./auth-schema";

export * from "./auth-schema";

// A linked PC. Its id is also the PC ID the addon keeps counts under, so a
// journey uploaded from an older addon is prepared with it. tokenHash is
// the hash of the token /v1/link gave the app; the token itself is never
// stored.
// dataLayout is the newest journey layout its addon has written, from its
// uploads, so check never offers it a version it can't read.
export const devices = pgTable("devices", {
  id: text("id").primaryKey(),
  userId: text("user_id").notNull().references(() => user.id),
  name: text("name").notNull(),
  platform: text("platform"),
  appVersion: text("app_version"),
  addonVersion: text("addon_version"),
  dataLayout: integer("data_layout"),
  tokenHash: text("token_hash").notNull().unique(),
  lastSeenAt: timestamp("last_seen_at", { withTimezone: true }),
  revokedAt: timestamp("revoked_at", { withTimezone: true }),
}, (t) => [index("devices_user").on(t.userId)]);

// One character of one user. The data holds no name, so this row is how
// the server knows two uploads are the same character.
export const characters = pgTable(
  "characters",
  {
    id: bigserial("id", { mode: "number" }).primaryKey(),
    userId: text("user_id").notNull().references(() => user.id),
    game: text("game").notNull(),
    realm: text("realm").notNull(),
    name: text("name").notNull(),
    // The journey's stamp from the addon (Core.lua, "<GUID>:<start>"); null
    // for a row made before addon 1.10.0. A name has a row per journey, and
    // its newest row is the current one.
    journey: text("journey"),
    class: text("class"),
    level: integer("level"),
    played: integer("played"),
    lastPlayedAt: timestamp("last_played_at", { withTimezone: true }),
    headVersionId: bigint("head_version_id", { mode: "number" }),
    updatedAt: timestamp("updated_at", { withTimezone: true }).notNull().defaultNow(),
  },
  (t) => [unique().on(t.userId, t.game, t.realm, t.name, t.journey).nullsNotDistinct()],
);

// Every upload, merge result and restore. Ids only grow: the addon takes a
// version that is higher than the one it last brought in. receivedId is the
// version the uploading PC had last received, so an upload made before a
// restore reached it doesn't undo the restore.
export const versions = pgTable("versions", {
  id: bigserial("id", { mode: "number" }).primaryKey(),
  characterId: bigint("character_id", { mode: "number" }).notNull().references(() => characters.id),
  deviceId: text("device_id").references(() => devices.id),
  kind: text("kind", { enum: ["upload", "merged", "restore"] }).notNull(),
  fingerprint: text("fingerprint").notNull(),
  rawSize: integer("raw_size").notNull(),
  dataVersion: integer("data_version"),
  // The character's level in this version, for the history the app shows.
  level: integer("level"),
  // On a restore: the stretches of time it took out, JSON [[from, to], ...],
  // stripped from any upload made before the restore reached its PC.
  removed: text("removed"),
  addonVersion: text("addon_version"),
  // An upload's stamp, read from the file, so the worker can tell where it belongs.
  journey: text("journey"),
  receivedId: bigint("received_id", { mode: "number" }),
  status: text("status", { enum: ["pending", "accepted", "rejected", "superseded"] }).notNull(),
  rejectReason: text("reject_reason"),
  // Kept for good by the clean-up: the newest merged or restored version of
  // each finished week, and any version a restore replaced.
  weekly: boolean("weekly").notNull().default(false),
  // When the clean-up deleted this version's file. The row stays: restores'
  // windows, parents and the known-file check still need it.
  prunedAt: timestamp("pruned_at", { withTimezone: true }),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
}, (t) => [
  // Check, history, the known-file check and the clean-up read a character's versions.
  index("versions_character").on(t.characterId, t.id),
  // Every upload asks whether the server already has the file.
  index("versions_fingerprint").on(t.characterId, t.fingerprint),
  // Check, folding and a PC's latest upload read one PC's uploads of a character.
  index("versions_device_upload").on(t.deviceId, t.characterId, t.id).where(sql`${t.kind} = 'upload'`),
]);

export const versionParents = pgTable(
  "version_parents",
  {
    versionId: bigint("version_id", { mode: "number" }).notNull().references(() => versions.id),
    parentId: bigint("parent_id", { mode: "number" }).notNull().references(() => versions.id),
  },
  // Deleting an account checks each version against its parents by parent_id.
  (t) => [primaryKey({ columns: [t.versionId, t.parentId] }), index("version_parents_parent").on(t.parentId)],
);

export const jobs = pgTable("jobs", {
  id: bigserial("id", { mode: "number" }).primaryKey(),
  characterId: bigint("character_id", { mode: "number" }).notNull().references(() => characters.id),
  versionId: bigint("version_id", { mode: "number" }).notNull().references(() => versions.id),
  state: text("state", { enum: ["queued", "running", "done", "failed"] }).notNull().default("queued"),
  attempts: integer("attempts").notNull().default(0),
  // A job that threw waits before its next try, so a short storage outage
  // doesn't use up its attempts at once.
  runAfter: timestamp("run_after", { withTimezone: true }).notNull().defaultNow(),
  error: text("error"),
  // When the worker took it. A job left running past the time limit (the
  // worker died, or the database failed under it) is taken back.
  claimedAt: timestamp("claimed_at", { withTimezone: true }),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
  finishedAt: timestamp("finished_at", { withTimezone: true }),
}, (t) => [
  // The worker's claim looks only at jobs still to run.
  index("jobs_due").on(t.id).where(sql`${t.state} IN ('queued', 'running')`),
  index("jobs_version").on(t.versionId),
  index("jobs_character").on(t.characterId),
]);

// Players who keep their characters out of the world timeline (the app's
// Account screen). Everyone else is in it, so a row is a no.
export const timelineOptOuts = pgTable("timeline_opt_outs", {
  userId: text("user_id").primaryKey().references(() => user.id, { onDelete: "cascade" }),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
});

const bytea = customType<{ data: Uint8Array }>({ dataType: () => "bytea" });

// Each character's trail for the world timeline (packages/map/src/timeline.ts),
// compressed, so a night reads only the journeys that changed. It is made
// from the version versionId by the code of that format, isn't cut at a
// day old yet, and so never leaves the server as it is. Goes with its
// character, and when its player leaves the timeline.
export const trails = pgTable("trails", {
  characterId: bigint("character_id", { mode: "number" }).primaryKey().references(() => characters.id, { onDelete: "cascade" }),
  versionId: bigint("version_id", { mode: "number" }).notNull(),
  format: integer("format").notNull(),
  data: bytea("data").notNull(),
});
