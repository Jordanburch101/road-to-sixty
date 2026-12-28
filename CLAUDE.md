# Road to Sixty

WoW Forever addon: records a character's road from level 1 to 60 (path,
events, gear, stats) and replays it on a zoomable world map, in the spirit of
Zelda's Hero's Path. Forever launches 2026-11-04 (cap 60) in the client
folder `_forever_`; the beta was `_classic_beta_` (both 1.60, interface
16001). The toc also lists Classic Era (11509) and Anniversary (20506). The
recorder matters most: journey data lost at launch cannot be recreated.

Public repo (since 2026-10-15) under MIT (LICENSE); outside contributions
come as pull requests to `main` (CONTRIBUTING.md), which Jordan reviews and
tests in game. Only Jordan merges outside contributions.

Jordan's own agents (working as his account) may merge their own pull
requests with `gh pr merge <n> --merge --admin` once the change is verified
and CI's `build`, `web` and `server` checks are green. Two rulesets on
`main` back this: "Protect main" requires those checks and blocks force
pushes and deletion for everyone, admins included; "Require review" asks
for the code owner's approval, which admins may skip, but only by merging
a pull request. Anything that can only be checked in game still waits for
Jordan to try it.

Never commit secrets, personal paths or email addresses. User-facing name is "Road to Sixty", command `/rts`.

## Layout

`apps/addon/RoadToSixty/` is the addon (the repo is a Bun and Turborepo workspace; every part lives under `apps/`); files load in toc order and share the addon
table `ns`. Handlers for one event run in the order their files load. Each file starts with a comment describing what it does and,
for data, its exact format; read that before changing a module.

| File | Role |
|---|---|
| Core.lua | saved variable defaults, `ns.On` (event bus), `ns.Command` (slash commands), `ns.SafeCall`, `ns.Print`, `ns.CreditButton` (the credit, whose click copies the Patreon link; also the line about Smooth Map on the painted map, ReliefMap.lua) |
| Packed.lua | the packed kill and path formats as plain functions (no game calls) |
| Tidy.lua | the login repairs of saved journeys as plain functions (no game calls) |
| Parse.lua | reads and writes saved data in the game's format, refusing anything that isn't data (no game calls) |
| Tally.lua | counts kept per PC so journeys from two PCs can merge (no game calls) |
| Merge.lua | merges two copies of one character's journey, for the sync (no game calls); its rules are in its header and the sync spec; `tests/pure_test.lua` keeps Packed, Tidy, Parse, Tally and Merge pure |
| Sync.lua | at login, brings in the journey the app left in `RoadToSixty_Sync`: merged, or replaced for a restore; the sync folder's format is in its header |
| ChatPatterns.lua | `ns.ChatMatcher`: matches messages against the client's format strings in any language (numbered `%1$s` arguments too) |
| Items.lua | item strings (`ns.ItemString`), what can be worn, items in the gear and bags counted together (`ns.CountItems`) |
| Recorder.lua | path segments (delta-packed world yards); segment format in its header |
| Journal.lua | events, kills (packed), level snapshots; event kinds in its header |
| LevelChat.lua | the summary in chat at each level up, with an Open map link |
| LevelShot.lua | a screenshot at each level up, marked on the level up's tooltip |
| Crafts.lua | professions and recipes (`prof`, `rec` events), `/rts craftprobe` |
| Guilds.lua, Reputation.lua, Mounts.lua, Rares.lua, Groups.lua, Enchants.lua | guilds, reputation, riding and mounts, rare mobs, groups, enchants: each records its own events, listed in its header |
| Gathering.lua | mining, herb and fishing gathers (`gath` events) and the nodes the map shows for them (#78) |
| Battlegrounds.lua | a battleground's result, score, honor and reputation, kept on its run as `pvp` (#80) |
| Deaths.lua | who killed the player, from the death recap, added to the `die` event (#81) |
| Duels.lua | duels the player fights (`duel` events): the opponent, the result, who challenged, `/rts duelprobe` (#88) |
| WorldPvP.lua | enemy players killed in the open world (`hk` events), from the honorable kill message, described from enemies seen just before; `/rts pvpprobe` |
| Sources.lua | where each piece of gear came from (drop, quest, vendor, trade, mail, ...), noted as items arrive and put into the `eq` event when worn |
| PeopleTip.lua | on a player's tooltip, how much this character grouped with them (parties, time, dungeons, raids) from `ns.char.people`; option `peopleTip` |
| Roster.lua | account-wide character list with a copy of each journey; `ns.view`, the journey the map shows |
| Friends.lua | syncing journeys with friends by addon whisper, and automatic sync; friends list through `Roster:Entries` but stay out of the roster; format in its header; `/rts friendprobe` |
| Range.lua | the journey map's range (all time, or from one session, level or day to another): what the map, History, the gear and Stats screens show (#66, #70) |
| RangeBar.lua | the range's buttons on the map's bottom bar: the mode, and From and To menus (#70) |
| Health.lua | `/rts check` |
| Routes.lua | boat and zeppelin docks (`ns.Dock`, `ns.BoatRoute`) and boat sea courses (`ns.SeaCourse`, `ns.CourseCurve`) |
| Style.lua | the journey's look: path colours, jump styles, event and class icons, the item button frame for icon markers (`Style.Frame`), History categories (`ns.Style`) |
| Map.lua | journey map window, layers, replay, markers; the `Together` table is replaying several journeys at once |
| PaintedMap/ | what places and moves the painted relief map (#283), shared with Smooth Map: where a world position lands on the leaning picture, the ground's height, which textures a view needs, the land and the light on it, the moving water. Copies: the source is `packages/painted-map/lua`, then `bun run sync` |
| ReliefMap.lua | the journey map drawn on the relief when Smooth Map Assets is installed and terrain is on, always by the light of one hour (`HOUR`) and without Smooth Map's Maelstrom, both Jordan's choice; without it, or with terrain off, Map.lua draws what it always did. The Terrain button goes between the two while the map is open (Map.lua's `SwapGround`). |
| ReliefTrips.lua | boat and zeppelin trips on the relief: each along its own course from the assets, joined to where tracking stopped and started again (no game calls) |
| LiveMap.lua | the map kept up to date while open on this character's journey: the arrow at the player, points added as they are stored (#136); Map.lua hands it what it needs in `Map.inner` |
| ZoneArt.lua | zone map art: overlays, outline and edge masks, `ZoneView` |
| Gaps.lua | land and sea no zone map covers, painted as zone maps paint theirs (`Gaps/`, Era's set in `Gaps/Era/`, the Anniversary realms' in `Gaps/Anniversary/`), and the soft feather and rim masks (#73) |
| Cosmic.lua | the Cosmic map as the outermost layer where the client has Outland (Anniversary): Azeroth's world map in its globe, Outland in its painting, and world 530's points placed on Outland or the Blood Elf and Draenei zones (#75) |
| Islands.lua | maps the world map leaves out (Zephras Isle, continent 2991), drawn in the sea at a chosen spot, on a layer above the zone art |
| Portals.lua | hearthstone and teleport portals and the replay's dive through them (`ns.Portals`) |
| PathShape.lua | the path's shape: the detail levels' points kept by shape, not distance (`ns.MakeLevel`, `ns.KeepShape`, `ns.LodChunks`); the map draws straight lines between them (#152); lines a newer walk covers, merged so the budget goes on detail (`ns.MergeLines`), and kept between sessions in `RoadToSixtyCache` (`ns.PackMerged`, `ns.UnpackMerged`) |
| PathLines.lua | keeps the map's lines cheap (`ns.PathLines`): a build keeps lines that didn't move, a zoom resizes only the lines in view, nothing already set on a line is set again |
| MarkerPiles.lua | markers piling up on screen: merged with a count, spread apart, fanned out on hover |
| Screens.lua | the map window's modes (Map, Gear, Stats): the switch, and the screens that take the map's and the panel's place (`ns.Screens`); the item button every window's icons sit in (`Screens.ItemButton`, and `Screens.IconButton` for rows) |
| GearTimeline.lua, GearScreen.lua | the gear screen, a mode of the map window: the gear worn over the journey (GearTimeline.lua, no game calls) and the screen (#64) |
| Stats.lua, StatsScreen.lua | the Stats screen, a mode of the map window: running totals over the journey for any window of it (Stats.lua, no game calls) and the screen (#83) |
| Social.lua, SocialScreen.lua | the Social screen, a mode of the map window: the people of the journey for any window of it, as Lately (runs with their party and blues, higher players, groups, players seen again, deaths to players, gifts; marked new since the last visit, `RoadToSixtyDB.socialSeen`) and the all-time Instances history (every dungeon, raid and battleground run, in sections) (Social.lua, no game calls) and the screen (#214) |
| Battles.lua | world PvP battles on the map: players killed and deaths by players close in place and time (`Battles.Scenes`, the same at every zoom; battles within 600 yards of each other are one place, `Battles.Places`, whose marker grows from crests to war banners to gilded ones with its battles; whole places that would overlap on screen show as one, `Battles.Combine`), as one marker (the two factions' crests and the score), until fully zoomed in (`HIDE_ZOOM`, the map's `MAX_ZOOM`); the kills and deaths a shown battle holds stay hidden under it (`Battles.covered`); `/rts battletest` |
| BattleReport.lua | a battle's report while its marker is hovered, after Heroes 3's battle screen: the character against the player who killed them most, the verdict, the casualties |
| WarRecord.lua | a place's war record (the ledger) while the marker of a place fought over several times is hovered: who holds it, each battle's result, the nemesis, the battles as rows whose hover opens their report |
| BattleScene.lua | a battle played through as the replay passes it: the marker springs up, the report counts each kill and death in, the verdict shows; real seconds, the replay held meanwhile (`/rts battletest play`) |
| Panel.lua, FriendsPanel.lua, Parties.lua, GearCard.lua, QuestPop.lua, GuildPop.lua, LevelPop.lua, KillPop.lua, KillMarks.lua | map side panel and replay effects |
| MinimapButton.lua, Options.lua | minimap button and the settings panel |
| WhatsNew.lua | the in-game changelog: once per account for each X.Y (a patch release of an X.Y already seen opens nothing), a window with the notes of every version not seen yet; `/rts changes` (#132) |
| MinimapTiles.lua (Forever's terrain tiles), MinimapTilesAnniversary.lua and MinimapTilesEra.lua (each classic client's own, world 530's included, `scripts/minimap-tiles.py`), ZoneOverlays.lua, ZoneOverlaysEra.lua (Classic Era's overlay file IDs, `zone-overlays.py <build> --era`), ZoneOverlaysAnniversary.lua (the Anniversary realms', `--anniversary`, with its zones' masks), ZoneMasks/, SeedGear.lua | generated data, do not edit by hand (the MinimapTiles.lua generator is not in the repo; SeedGear.lua, the stress seed's gear, is developer only) |
| WhatsNewData.lua | the changelog's notes for WhatsNew.lua, written from CHANGELOG.md by the release build (`scripts/whatsnew-data.lua`); not committed |
| Probe.lua, Seed.lua, Swatch.lua, IconBrowser.lua, GuildProbe.lua, PartyProbe.lua, LevelProbe.lua, MountProbe.lua, PortraitProbe.lua, GearProbe.lua, GearSwatch.lua, BGProbe.lua, LineProbe.lua, PerfLog.lua, ReliefProbe.lua | developer tools, left out of releases (LineProbe: `/rts lineprobe`, what zooming lines cost drawn several ways; PerfLog: `/rts perflog`, every map frame into the saved variables; ReliefProbe: `/rts reliefprobe`, the relief map tried out in a window of its own, #283) |

`apps/server/` is the sync server (#1): Elysia on Bun, Postgres through
Drizzle, an S3 store (R2 in production). `src/sync.ts` is the API the app
calls, `src/auth.ts` is sign-in (Better Auth with Battle.net), `src/link.ts`
and `src/link.html` link a PC, `src/worker.ts` runs the merge jobs, `src/runner.lua` merges under
standard Lua 5.1 with the addon's pure files, and `src/schema.ts` holds the
tables (migrations in `drizzle/`, made by `bun run db:generate`).
`apps/desktop/` is the desktop app (#1). `engine/` is its sync engine in
Rust, with no window: `installs.rs` finds WoW installs and saved journeys,
`inbox.rs` writes the `RoadToSixty_Sync` folder, `api.rs` and `link.rs` talk
to the server, `state.rs` keeps what it remembers (the PC token is in a file of its
own that only the player can read, not the Keychain), `sync.rs` is one sync pass and `watch.rs`
decides when to upload. `src/bin/rts-sync.rs` runs it from a terminal. A
character is named by the `rosterKey` its saved file holds, never by the
game's folder names, which don't give the realm the addon uses.
`src-tauri/` is the app around the engine: `runner.rs` runs the engine on
its own thread and keeps the status, `status.rs` words the tray line and the
window's notes, `tray.rs` is the menu bar or tray icon, `commands.rs` and
`account.rs` are what the window can ask (the account screens' server calls
go through `account.rs`, so the window never holds the token), `window.rs`
opens the window under the icon, `update.rs` is self-update, `addons.rs` installs and updates the addon. `src/` is the window (Vite
and React), styled from `packages/ui`, the look the website shares. App
releases come from `app-v*` tags: CI uploads them to the public R2 bucket
`road-to-sixty-downloads` (`https://dl.roadtosixty.online/app/`), with
`latest.json` for the updater.
`packages/map/` is the browser's world map (#274): where the game's places lie on
it, the drawing, and how the world timeline's nightly files are written and
read. The website shows it and the server writes the files with it.
`packages/painted-map/` is the same map's code for the addons, in Lua: Road to
Sixty and Smooth Map each carry a copy of it (`PaintedMap/`, made by `bun run
sync` and committed), as the game loads files only from an addon's own folder.
`packages/api/` holds the request and response types the server, website
and app share.
`apps/smooth-map-assets/` is the painted relief map's pictures as an addon
of its own, Smooth Map Assets (#283, not released yet), which Road to Sixty
2.0 draws its map from and other addons can too. It holds no code, only the
pictures and their table, built on Jordan's PC and never committed.
`apps/smooth-map/` is Smooth Map, a map addon of its own on the same
pictures: moving water, mist, and the server's day and night. Not released.
`apps/web/` is the website (Astro, static, served by nginx on our server
behind Cloudflare): the download for the visitor's computer, the
unsigned-app steps, Privacy and Terms.

`apps/testbed/` runs our addons out of the game, in a simulated Forever
client (wow-ui-sim, a program of its own that it fetches), with the rules
of the real one added, scripted input and a picture at the end. It finds
errors and broken layouts early; it proves nothing about speed, and what
only the game can show still waits for Jordan.

Each app and package has an `AGENTS.md` with its layout, commands and the
rules that bite there (its `CLAUDE.md` just imports it). Keep it current in
the same commit as the change it describes, and give a new app or package
one when it is created.

Saved variables: `RoadToSixtyDB` (account) and `RoadToSixtyCharDB`
(per character). Its `version` is `DATA_VERSION` in Core.lua: bump it at
every change to what is saved or what it means, list the change there, and
bring older files up in `Upgrade`. A new event kind needs no bump (see
apps/addon/AGENTS.md). `addon` holds the addon version that last loaded
the file. `RoadToSixtyCache` (account) holds only what can be worked out
again, the map's merged path lines, and has no version (AGENTS.md).

## Commands

```powershell
# From the repo root
bun install                         # once, for turbo
bun run test                        # every test: the addon's under LuaJIT and Lua 5.1 if installed, the server's (needs Docker, see below)
bun run check                       # check.ps1 through turbo (needs PowerShell)
bun run typecheck                   # TypeScript in the server and packages
bun run sync                        # copies packages/painted-map/lua into both addons, after a change there

# From apps/addon
./check.ps1                         # LuaJIT syntax check, LuaLS diagnostics, offline tests (tests/*_test.lua)
./scripts/package.ps1               # release build to build/ and dist/, plus a load test in toc order
./scripts/sync-version.ps1          # set the toc Interface from the installed client after a patch
python scripts/zone-overlays.py <build>   # regenerate ZoneOverlays.lua and ZoneMasks/ (needs Pillow)
python scripts/zone-overlays.py <Era build> --era   # regenerate ZoneOverlaysEra.lua after an Era patch
python scripts/zone-overlays.py <Anniversary build> --anniversary   # regenerate ZoneOverlaysAnniversary.lua and masks for zones without one
python scripts/minimap-tiles.py <build> <Name> <flag> <folder:Key>...   # a client's terrain tiles as MinimapTiles<Name>.lua (usage in its header)
python scripts/feather-mask.py            # redraw Gaps/feather.tga and rim.tga (needs Pillow)
python scripts/gap-textures.py [build]    # redraw the gap tiles, then: python scripts/gap-masks.py [build] [preview] [cache]
                                          # (Pillow, numpy; a 1.15 build writes Gaps/Era/, a 2.5 one Gaps/Anniversary/; check the preview by eye)
python scripts/seed-gear.py [build]       # regenerate SeedGear.lua, the stress seed's gear, from the client's item tables
python scripts/gear-bar-textures.py       # redraw Gear/, the gear screen's bar art (needs Pillow)
luajit scripts/sync-folder.lua <saved file> <sync folder> <Name-Realm> [replace]   # a sync folder by hand, to try the login merge
luajit scripts/whatsnew-data.lua ../../CHANGELOG.md RoadToSixty/WhatsNewData.lua   # the in-game changelog's notes, to try the window in a dev install (/rts changes test)

# From apps/server (Docker running)
docker compose up -d                # Postgres and an S3 store, for the tests and a local server
bun test                            # server tests; LUA51 names Lua 5.1 if lua5.1 isn't on the path
bun run dev                         # the server on port 3000, with .env (copied from .env.example)
bun scripts/link-pc.ts <server> [name]   # link this machine as the app will: approve the code on <server>/link
bun scripts/try-upload.ts <server> <token>   # upload a made-up journey as that PC and wait for the merge

# From apps/desktop (Rust from rustup; rust-toolchain.toml picks the version)
bun run build && bun run test       # the window, then every Rust test (one needs luajit) and the script tests
cargo run --bin rts-sync -- status  # installs and characters found; also link, once, run, unlink
bunx tauri dev                      # the app with its window, using this PC's real link and data

# From apps/testbed (Windows, with the game installed)
bun testbed.ts setup                # once, and after a game patch
bun testbed.ts checks               # the simulated client against what the real one was seen to do
bun testbed.ts run map              # a scenario to its end, with a picture; --addon <folder> for other addons
```

Run the addon commands from `apps/addon/`. `check.ps1` currently reports
old LuaLS warnings in Parse.lua (69, 115), Probe.lua (52, 830), Sync.lua
(205), Friends.lua (1011), Map.lua (1890, 3547) and tests/tally_test.lua;
anything new is ours to fix.

## Release

1. Add the version's section to CHANGELOG.md as features land: `## X.Y.Z`
   with `### New` and `### Fixed`, non-technical, written for players.
   `bash apps/addon/scripts/changelog.sh X.Y.Z` prints what the release will use.
   The same section is the in-game changelog (WhatsNew.lua, #132): players
   see it in a window when they first run a newer X.Y (a patch release of
   an X.Y already seen opens nothing, its notes wait), and in `/rts
   changes`, so every release needs one, and each note must read well on
   its own. Nothing else is updated by
   hand: the release build writes `RoadToSixty/WhatsNewData.lua` from
   CHANGELOG.md (`scripts/whatsnew-data.lua`, run by `package.ps1`), and
   that file is not committed.
2. Run `check.ps1` and `scripts/package.ps1 -Version X.Y.Z` in `apps/addon/`,
   commit, and push `main`. `package.ps1` prints "WhatsNewData.lua: N
   versions, newest X.Y.Z": the newest must be this version, and the build
   fails if CHANGELOG.md has no section for it.
3. Push an annotated tag: `git tag -a vX.Y.Z -m "Road to Sixty X.Y.Z"`, then
   `git push origin vX.Y.Z`. The version comes from the tag; tags containing
   `beta` or `alpha` become pre-releases.
4. The Release workflow fails at once if the changelog section is missing,
   then checks, builds (with the in-game changelog's notes), makes the GitHub release with the zip and the notes,
   puts the zip in the downloads bucket for the app (`apps/addon/scripts/publish.sh`; a full release moves `addon/latest.json`), and uploads to CurseForge: two files of the one project, for Forever (which brings Smooth Map Assets with it) and for Classic Era and Anniversary (which doesn't, as they can't use it). Watch it to the end (`gh run watch <id>
   --exit-status`): the GitHub release can succeed while the upload fails.
5. If only the CurseForge upload failed, fix the cause on `main`, then run
   `gh workflow run curseforge-check.yml -f tag=vX.Y.Z`. It uploads the
   existing GitHub release's zip with its notes; add `-f part=forever` or
   `-f part=classic` if the other file is up already. Never move or re-push a
   tag. Without a tag, that workflow only checks the token and game version.
6. If only the bucket step failed, run `gh workflow run addon-publish.yml -f tag=vX.Y.Z`;
   it signs and publishes that GitHub release's zip.
7. Sweep the issues (see below).

The CurseForge descriptions and screenshots are not synced; they are
edited on CurseForge by hand. Their texts are `branding/curseforge.md` (Road to
Sixty), `curseforge-smooth-map.md` and `curseforge-smooth-map-assets.md`,
whose moving pictures are on the branch `page-assets` (never rename or delete
one in use). Write them in plain words, as a player would.

## Dependencies

Dependabot (`.github/dependabot.yml`, its rules in its header) opens grouped
minor and patch updates weekly against `main` for the Bun workspace, the
desktop's Cargo workspace, workflow actions and the server's and website's
images; a major comes on its own. Security updates are on in the repo's
settings. The Dependabot sweep (the global `/dependabot-sweep` skill)
batches, verifies and merges them; this repo's profile for it, with its hold
list and notes, is `.claude/box-sweep.json`. Tauri's crates and its
`@tauri-apps` packages are pinned to matching versions: their two "tauri"
pull requests merge together, and majors are done by hand, as are Bun's
version (`packageManager`, CI, the server's and website's Dockerfiles),
nginx's stable line and the Rust toolchain (`rust-toolchain.toml`).

## Work tracking: GitHub issues

Features, bugs and their context live in GitHub issues on this repo (`gh`).
Treat them as the shared memory of what is planned, decided and done.

- Before starting a feature or fix, look for its issue (`gh issue list`,
  `gh issue view <n>`) and read it with its comments. If there is none and
  the work is more than a quick fix, open one.
- While working, comment on the issue when something worth keeping happens:
  a decision and why, an API verified or found blocked on Forever, a design
  change, what Jordan picked from a screenshot, what is left.
- Keep the issue body's plan current if the design changes; the body is the
  summary, the comments are the history.
- Reference the issue in commits (`Guilds: record joining (#5)`). Close it
  with a short summary comment of what shipped and in which version once
  the work is released (tagged and published), not when it is committed.
  Open follow-up issues for anything deferred.
- After each release, sweep: `git log vPREV..vX.Y.Z --oneline` lists the
  issues with work in it. Read each one with its comments. Close the
  finished ones with a summary. Move anything left over, or marked "left
  out", into a follow-up issue, and link it from the closing comment.
  Issues without commits in the release stay open.
- Anything that can only be checked once Forever is live goes on the
  launch day checklist, issue #23, with a link to its own issue.
- Issues are public: no secrets, personal paths or email addresses.

## Conventions

- Developer-only code sits between `#@debug@` / `#@end-debug@` in the toc and
  `--@debug@` / `--@end-debug@` in Lua; release builds strip it and drop
  files the toc no longer lists.
- Map.lua is near Lua's limit of 200 locals in one chunk (about 15 left
  after Style.lua took the look out). New map features go in their own file
  (as ZoneArt.lua did) or into a table, not new top-level locals in Map.lua.
- Comments are plain sentences that explain why; match the density of the
  surrounding code. British spelling (colour, centre).
- Commit subjects: `Area: what changed` (e.g. "Kills: record each one and pop
  them up during the replay"), with a body for anything non-trivial.
- Wrap handlers in `ns.SafeCall` (via `ns.On`) so one error cannot stop the
  recorder.

## Forever client facts

Verified in game; trust these over web guides, and re-check after patches.

- Combat log is blocked for addons; kills come from `CHAT_MSG_COMBAT_XP_GAIN`.
  Even registering `COMBAT_LOG_EVENT_UNFILTERED` raises
  `ADDON_ACTION_FORBIDDEN` (`UNKNOWN()`) and the game's "blocked from an
  action" box, so never register it unasked.
- Mobs are secret values (`issecretvalue`) **inside instances only**, in or
  out of combat: their name (every way: `UnitName`, `UnitNameUnmodified`,
  `GetUnitName`, tooltip, target frame text) and GUID. In the open world
  (Zephras Isle included) both are readable, even in combat. A mob's health
  (`UnitHealth`, `UnitHealthMax`) is secret everywhere; its classification,
  level and `UnitIsDead` are readable everywhere. Loot source GUIDs
  (`GetLootSourceInfo`) are readable even inside instances, and hold the
  NPC ID and the zone part that tells one copy of a dungeon from another.
  `GetInstanceInfo` gives only the map ID and 5-man dungeons have no saved
  lockout, so runs are joined by time and group instead (Journal.lua).
  Other players' GUIDs, names and guilds are readable. The XP kill message
  names the mob in plain text; it comes while the dying target still shows
  alive, and the target is cleared at the same moment (no `UNIT_HEALTH`
  death is seen first).
- Since client 1.60.1.71037 (2026-11-21), `GetRealmName()` and
  `GetNormalizedRealmName()` return `""` (seen in game), `GetRealmID()`
  returns 0, and `UnitFullName("player")` gives the first name and surname,
  no realm, so nothing in the client names the realm. Never save or key
  anything by them directly: `ns.RealmName()` (Roster.lua) treats an empty
  realm as unknown and falls back to the realm saved for the character, then
  one of the account's characters on the same server (the GUID's server ID),
  then the realm's ruleset. A realm taken from the sync folder (the server's
  name for the character, Sync.lua) or a ruleset is kept from then on. Two
  PCs that named one character two ways (two rows on the server) both take
  the same name from the sync folder: a realm's own name before a ruleset's. `C_GameRules.IsGameRuleActive` works, with
  `Enum.GameRule.PvPRuleset` 213, `RPRuleset` 214 and `HardcoreRuleset` 10.
- `GetServerTime()` exists and returns Unix seconds (1 second from `time()`
  on a PC with a correct clock). Every saved time uses it through `ns.Now()`,
  so journeys from PCs with different clocks line up; use `ns.Now()`, never
  `time()`, outside developer tools. The one exception is `ns.PCTime()`, the
  PC's clock, only to compare with times the client gives by it (the death
  recap's timestamps), never saved.
- The addon list takes its headings from the toc's `## Category` (ours is
  "Map", in every language as other map addons spell it) and shows an addon
  under another by `## Group`, the parent's folder name; without one the game
  guesses by names and dependencies (Blizzard's AddonList.lua, `forever`).
- SavedVariables are written only on logout, quit, disconnect or `/reload`.
  `ReloadUI()` needs a hardware event (a click or key), never a timer.
- Some UI values are retail-style "secret values"; reading their rects or
  comparing them errors, so wrap such reads in `pcall`.
- Textures by path from game data often fail; use file IDs (from the wowdev
  listfile or wago.tools). `SetTexture` returns true even for missing files,
  so only a screenshot proves a texture works. Addon TGA files load, even
  ones added while the game runs.
- Compressed BLP files (DXT1, with or without mipmaps) and uncompressed ones
  load from an addon's own folder, drawn the same as a TGA; a missing file
  draws black. Seen in game 2026-12-23 (`/rts reliefprobe`, #283).
  `apps/smooth-map-assets/scripts/blp.py` writes them.
- Zone map art has fog of war; full overlay data comes from wago.tools
  (`https://wago.tools/db2/<Table>/csv?build=<build>`; beta builds were
  listed under `wow_classic_beta`, check where launch builds land). Raw files: `https://wago.tools/api/casc/<fileID>?version=<build>`.
- Zone highlight textures hold their shape in colour only, so they cannot be
  used as masks; ZoneMasks/ are alpha masks made from them. A texture can
  take several mask textures and they multiply. Cities have no highlight.
- Professions and recipes use the modern APIs: `GetProfessions` /
  `GetProfessionInfo` (secondary skills included) and `C_TradeSkillUI`
  (window open). Classic `GetSkillLineInfo` and `GetTradeSkillInfo` do not exist.
- Reputation uses the modern `C_Reputation` (`GetNumFactions`,
  `GetFactionDataByIndex`, `GetFactionDataByID`, expand and collapse);
  classic `GetFactionInfo` and friends do not exist.
- Riding is modern: the trainer teaches Apprentice Riding (33388, level 40)
  and Journeyman Riding (33391, level 60), skill line "Riding". Mounts are
  learned into a collection (`C_MountJournal`, listing the classic mounts;
  Brown Horse is mount 6). Mount vendors will not open without riding, so
  buying one was not seen on the beta.
- Continents: Eastern Kingdoms is continent 0 / uiMap 1415, Kalimdor is 1 / 1414.
- Characters have surnames, and full names are unique across the region
  (`RegionalUniqueNamesEnabled()` is true). `UnitName` returns the first
  name and the surname (not a realm) as its two values. An addon whisper
  takes the target as "First Last" or "First-Last", and `CHAT_MSG_ADDON`
  names the sender "First Last", with no realm. Seen 2026-11-05 by
  whispering oneself (`/rts friendprobe`, #105).
- Models of other characters: `DressUpModel:SetCustomRace` does not exist.
  `SetDisplayInfo` with a saved `C_PlayerInfo.GetDisplayID()` gives the right
  race shape but an untextured white body (weapons still show; armour shows
  as white shapes only, also on a `ModelScene` actor with
  `SetModelByCreatureDisplayID`), so only the logged-in character can be
  shown properly. `SetPlayerModelFromGlues` draws nothing in game.
- Textures zoomed far in draw as hard blocks because of pixel snapping, not
  filtering: `SetSnapToPixelGrid(false)` and `SetTexelSnappingBias(0)` make
  them smooth (the filter argument of `SetTexture` alone does nothing).
- `ModelScene` actors draw black until the scene's fog is cleared
  (`scene:ClearFog()`); light type 1 keeps them black.

## Testing in game

The dev install is a junction from the client's `Interface/AddOns/RoadToSixty`
to this repo's `apps/addon/RoadToSixty/` (the CurseForge app may replace it with a
release; check it is still a link before testing). `/reload` picks up
changes. Developer tools: `/rts probe`, `/rts zoneprobe`, `/rts terrain`,
`/rts swatch`, `/rts icons`, `/rts seed`, `/rts perf`, `/rts perflog`, `/rts tiles`, `/rts lineprobe`,
`/rts goto`, `/rts tripseed`.

Jordan tests in game and sends screenshots. For visual choices (icons, line
styles, effects), build candidates into `/rts swatch` or a probe window
first and let Jordan pick from a screenshot before integrating.
