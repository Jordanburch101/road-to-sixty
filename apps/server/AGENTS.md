# Sync server (apps/server)

The backend for sync and backup (#1): Elysia on Bun, Postgres through
Drizzle, journeys in an S3 store (Cloudflare R2 in production), sign-in with
Battle.net through Better Auth. Dokploy builds it from `Dockerfile` on every
push to `main` that touches its watch paths (`apps/server/**`,
`packages/**`, `apps/addon/RoadToSixty/*.lua`, `package.json`,
`bun.lock`): any addon Lua file, not only the pure files its image copies.
So a merge to `main` that touches them is a deploy. The design is
`docs/superpowers/specs/2026-10-12-sync-and-backup-design.md`.

## Layout

- `src/index.ts` starts the server and the merge worker; `src/app.ts` puts
  the routes together; `src/config.ts` reads the settings `.env.example`
  lists.
- `src/sync.ts` is the API the desktop app calls with its PC token:
  upload, check, download. `src/account.ts` is the account API the app's
  window calls (characters, history, restore, remove one character, PCs,
  export). Both start from `src/pc.ts`, the PC token check. Delete
  everything is the delete page's (`src/delete.ts`), behind a fresh
  Battle.net sign-in.
- `src/auth.ts` is Better Auth with Battle.net (the account ID is kept only
  as a keyed hash); `src/auth-schema.ts` holds its tables.
- `src/link.ts`, `src/link.html` and `src/link-page.ts` link a PC: the
  app's link fills its code in on `/link`, the player sees the PC's name the app sent
  in the code's `scope`, and approves it; the app trades it for a PC token
  (`src/devices.ts`, which keeps only the token's hash). The page's script
  is built once by `Bun.build`, draws the fog from `packages/ui` (so the
  image copies that package), and is typechecked with the browser's types
  by `tsconfig.page.json`, kept apart so they don't clash with Bun's.
- `src/limits.ts` counts each PC's and account's requests, uploads and
  exports; `src/proxies.ts` lists the proxies sign-in trusts (Dokploy's and
  Cloudflare's); `src/prune.ts` is the daily clean-up of old versions,
  finished jobs and expired sign-in rows, and its check of the heads'
  files (`src/heads.ts`).
- `src/worker.ts` runs merge jobs one at a time per character; it fills
  each character's level, class and time played, and each merged
  version's level, from the runner's `ok` line;
  `src/lua.ts` starts `src/runner.lua` under standard Lua 5.1, with the
  addon's pure files, under a memory and time limit.
- `src/schema.ts` holds the tables; migrations are in `drizzle/`, made by
  `bun run db:generate`, never by hand.
- `src/storage.ts` reads and writes journeys in the bucket and refuses
  anything that unpacks past 32 MB.
- `test/` holds the tests; `test/battlenet-server.ts` stands in for
  Battle.net's sign-in. `bunfig.toml` loads it before any test, as it takes
  a free port and sets `BATTLENET_URL`, which `src/config.ts` reads once: it
  must import nothing from `src`. `test/helpers.ts` waits, as it loads,
  until the S3 store can keep a file, since a fresh store's first write
  takes seconds: a test that stores anything imports it, and any test that
  imports it needs the store running. `scripts/` holds tools to try a
  running server by hand.
- `src/timeline.ts` makes the website's world timeline each night at 16:00
  UTC, in a process of its own (`timeline-run.ts`): every player's Forever
  characters as nameless trails, read by `runner.lua`'s `trail` mode and
  turned into files by `packages/map/src/timeline.ts` (no server calls in it), into a
  public bucket. `TIMELINE` is `off` by default.

## Commands (from apps/server)

```
docker compose up -d      # Postgres and an S3 store for the tests and a local server
bun test                  # needs Lua 5.1 on the path, or LUA51 naming it (not LuaJIT:
                          # its count hook doesn't fire, so the limit tests fail)
bun run typecheck
bun run dev               # port 3000, with .env copied from .env.example
```

## Rules that bite

- A change goes live when it merges, not when the addon or app is
  released: players keep the released addon and app for days after. A
  server change, and a change to the pure files `src/runner.lua` loads
  (Merge.lua above all), must work with the addon and app versions already
  out. #109's merge rules were live from the merge while players still ran
  1.19.5. Each redeploy also kills the old container after its stop
  timeout (exit 137), cutting off a request or merge job in flight; the
  worker takes a stuck job back, and the app retries an upload.
- The request and response shapes live in `packages/api`; the desktop
  app's Rust side mirrors them by hand. Change all three together.
- Never change `ACCOUNT_HASH_KEY` once players have signed in: everyone
  would come back as a new account.
- Uploads are untrusted. Keep the size cap and the bytecode refusal, and
  never run a journey anywhere but inside the runner's process limits.
- The runner tells a refusal from a fault. Only an `error(why, 0)` from the
  merge rules rejects an upload. Anything else (a limit, a crash, a bug with
  a file and line, storage down) makes `runMerge` throw, and the worker
  tries again for about a day with a doubling wait; a time or memory limit
  gets one more try only. A job left running past `STALE_SECONDS` is taken
  back by the next claim. The worker takes the next job from the account it
  served least recently.
- An upload made before the latest restore reached its PC is merged
  without the play inside every restore's windows (`versions.removed`,
  worked out by the restore route with `runWindows`). Only a restore made
  before windows were kept (`removed` is null) still sets it aside.
- The link page fills the code in from the app's link (Jordan's call), so
  a link with someone else's code works too. Keep the PC's name and the
  "check the code matches" note on the page; they are what's left of the
  protection.
- Test journeys are made up (`test/helpers.ts`). Real saved files hold other
  players' names and never go into a test.
- Limits (spec 2026-10-15, `src/limits.ts`): per PC, 120 uploads in 15
  minutes and 600 requests an hour; per account, 240 uploads in 15
  minutes, 500 and 200 MB a day, 2,000 requests an hour, 10 links a day, 5
  exports and 10 restores an hour; 200 new players an hour; one export and
  one restore at a time; per address (Better Auth's rules in
  `src/auth.ts`), 10 link codes and 20 code lookups, approvals and denials
  a minute (its rules match whole paths, so each path is listed), and 60
  requests with an unknown PC token a minute (`badTokens`, by the address
  `getIP` finds; none when it finds none). All answer
  429. The lookup rule replaces the device plugin's own 5 per half hour,
  too few for one household linking two PCs; keep it. `/v1/link` checks
  the day's links and the 20 PCs first, then with the player's row locked
  counts the PCs again, uses up the sign-in and counts the link, undoing
  it all on a refusal: a refusal always leaves the code working. Unknown
  PC tokens are refused per address only; a known PC from the same
  address always gets through. 20 linked PCs per
  account (409), 100 characters (422, plain text the app shows on the
  row), 8 MB uploads and 16 KB for any other body (413), 64-character
  names (400). The counts are in memory, so a restart forgets them.
- `api.roadtosixty.online` is behind Cloudflare's proxy. When
  Cloudflare changes its ranges (https://www.cloudflare.com/ips/), update
  `src/proxies.ts`, or sign-in limits count Cloudflare instead of visitors.
- The clean-up never deletes a version row, only files, and sets
  `pruned_at` before deleting. It keeps each character's newest 100
  versions, the head, and those marked `weekly` (each finished week's
  newest, and any version a restore replaced). Anything that reads a
  version's file must skip pruned versions, and a restore must lock its
  source `FOR SHARE` and check it isn't pruned. `PRUNE` is `dry` by
  default: read its log before setting `on` in Dokploy.
- Identical files are stored once and `put` skips one that is there, so
  anything that stores a journey file does it inside the transaction
  that adds its version row, after `lockFiles` (`src/db.ts`); the
  clean-up holds the same lock while it marks, and again for each batch of
  50 deletes (so the one merge worker never waits long), and removing a
  character holds it for its deletes. Otherwise a delete can take a file a
  new head just reused, and every download of that head fails (#112). An
  upload waits at most 5 seconds for the lock (`tryLockFiles`), then
  answers 429, so waiting uploads can't fill the connection pool. A
  version whose file is missing anyway answers 410, so the app shows it on
  that character and still delivers the others.
- A head whose file is missing never stops a character (#114): the merge
  and the restore build on the nearest version the head was made from
  whose file is there (`readableHead`, `src/heads.ts`), or merge the upload
  alone. It walks the parents, never by age: the newest earlier version
  may be one a restore replaced, and building on it brings back what the
  restore took out. A stamped upload on a pre-stamp row with nothing left
  to compare goes to its own row. The export
  leaves that character out and names it in `Missing.txt`; restoring a
  version whose file is missing answers 410. The daily clean-up logs each
  missing head (`checkHeads`), in a dry run too. Read a head's file through
  `readableHead`, never `get`.
- A name has a row per journey (spec 2026-10-15, journeys): the addon's
  stamp, `journeyId`, is read from each upload (`stampOf`) and kept on the
  row and the upload. The newest row of a name is its current journey;
  check offers only that, so a PC is never handed an earlier one. A stamped
  upload queued against a row from before stamps joins it only when
  `runner.lua`'s `same` mode says it continues it; otherwise the worker
  moves it to its own row. An upload without a stamp never goes to a newer
  journey than the oldest.
- On Forever only a character's full name is unique, and addons up to
  1.20.5 sent the first name alone, so characters sharing one were one name
  (#141). A stamped upload whose name has no row for its stamp finds the
  same journey under its first name (and renames that row to the full
  name it sent) or under its full name (an older addon on another PC):
  `fullNameRow`, that pair only. A rename to another name still gets its
  own row (#124).
- Removing a character locks its jobs and answers 409 while one runs, and
  while it is a name's current journey with earlier ones left (removed
  first, an earlier one would become current again); its files go only
  when no other version of the account shares them. The app's Remove all (beta
  and stress test characters) takes every journey of each such name,
  oldest first (`testJourneys`), so it never meets that 409.
- Delete everything (`deleteEverything`) runs only from the delete page
  (`src/delete.ts`, `delete.html`, `delete-page.ts`): `POST /delete` from
  this server's origin with a Battle.net sign-in cookie made in the last 10
  minutes. Only the cookie counts, never a bearer token, since a link
  code's device sign-in is a fresh session whoever phished it holds.
  `DELETE /v1/account` with a PC token answers 403 (#99).
- Delete everything locks the player's row and characters before its
  deletes, so an upload or merge landing meanwhile waits and then fails,
  instead of failing the delete half way. Removing a character and a
  restore lock the character row first too: one order, so they never
  deadlock.
- Ids from a request go through `rowId` (`src/ids.ts`) before a query:
  anything else is not found. A fault answers 500 with a plain message
  (`onError` in `src/app.ts`), never drizzle's, which holds the SQL.
- The merge's level, time played and last played go into integer and date
  columns through `column` and `lastPlayed` (`src/worker.ts`): a value no
  column holds is kept as null, or the job would fail on every try.
- The world timeline shows everyone but the players with a row in
  `timeline_opt_outs` (`PATCH /v1/settings`, the app's Account screen), and
  the Privacy page promises they are gone within a day. So each night
  starts from the rows there now, the kept trails (`trails`) go with a
  character or an opt-out, and every other night's files are deleted as
  soon as `latest.json` names the new ones. A trail is kept uncut, and only
  `timelineFiles` leaves out the last day: never publish one any other way.
  When more than 5% of journeys can't be read the night fails and the last
  one stays up, opted-out players in it too, so a missed
  `TIMELINE_HEARTBEAT` needs looking at the same day.
- The files hold a class, levels, times and places, and nothing else.
  Anything more added to `trail` mode or `Trail` is public the next night.
  Raise `FORMAT` when what a kept trail holds changes.
- The timeline's bucket is its own, with keys that reach nothing else:
  never the downloads bucket, which holds the app's installers.
- Secrets live in Dokploy and in `.env`, which git ignores. Never put one in
  code, a test or an issue.
