# Desktop app (apps/desktop)

The Road to Sixty app (#1): it finds WoW, uploads each character's saved
journey after play, and brings the merged journey back through the
`RoadToSixty_Sync` addon folder. It never writes the game's SavedVariables.
The design is the spec's "The desktop app" section
(`docs/superpowers/specs/2026-10-12-sync-and-backup-design.md`); the app
shell plan is `docs/superpowers/plans/2026-10-14-app-shell.md`.

## Layout

- `engine/` is the sync engine, a Rust library with no window (package
  `rts-sync`):
  - `installs.rs` finds WoW installs, game folders and saved journeys. On
    Linux the installs come from `wine.rs`: every Wine prefix under the
    home folder (Proton's in each Steam library from `libraryfolders.vdf` and
    `~/.steam/steam`,
    SD cards included, Lutris's `~/Games`, Bottles, `~/.wine`), Battle.net's
    list in each with drive letters turned into paths through `dosdevices`,
    and the default folder. `wine.rs` is unix-only: a path joined with `c:`
    on Windows replaces the whole path.
  - `addon.rs` is the addon release the app installs: `latest.json` from
    the downloads bucket, its signature (the updater's key), versions,
    which client a release fits, and putting it into a game by unpacking
    beside `RoadToSixty` and swapping by renaming. `installs::game_dirs`
    gives each game folder's client version from the game's `.flavor.info`
    and `.build.info`; a folder's name doesn't say which client it is.
  - `inbox.rs` writes the `RoadToSixty_Sync` folder. A restore reaches the
    addon as `restore = <id>`, never as a yes or no: the addon replaces only
    a copy older than that restore (`Sync.lua`).
  - `api.rs` is the server client; `link.rs` links a PC. The PC's name goes
    with the code request, in `scope`, so the link page can show it.
  - `state.rs` is what the app remembers. The PC token is in `token`
    beside `state.json`, readable only by the player, and never in
    `state.json` itself, so that can be shared when asking for help.
    Not the Keychain: an unsigned Mac app gets asked for it after every
    update, which players wouldn't understand.
    `state.json` also remembers refused files (`refused`), so a refusal
    stays shown, without sending the file again, until the file changes.
  - `sync.rs` is one sync pass; `watch.rs` decides when to upload. It
    looks for game folders and changed files again whenever a game or
    install folder changes and every five minutes, so WoW making its WTF
    folder after the app started is noticed. It also looks for a game starting
    every five seconds and syncs at once when one does (under Wine, by the
    game's Windows path in the process's command line, since the program
    file is Wine's own), so other PCs' play
    is in the sync folder before the player logs in, and it sets `busy`
    while a pass runs. A
    pass's `problems` name the character (`who`) and say what's wrong in
    words a player can read, with no codes or file paths.
  - `src/bin/rts-sync.rs` runs the engine from a terminal.
- `src-tauri/` is the app around the engine (package `road-to-sixty-app`):
  `tauri.conf.json` sets the window, bundles and icons (made from
  `packages/ui/compass.png` by `bunx tauri icon`), `capabilities/` says what
  the window may call. `src/runner.rs` runs the engine on a thread of its
  own; linking, pausing, unlinking and adding a folder stop it, change the
  saved state and start it again, and every change to the status goes
  through its `Notifier`. While nothing syncs (not linked, no WoW yet, the
  thread stopped) the 30-second ticker calls `rescan`, which starts it
  again; a damaged `state.json` (not JSON: `State::load`'s `InvalidData`) is moved aside to `state.json.damaged` and
  the app starts over unlinked, saying so, so the player can link again.
  One that can't be read just now (an antivirus or backup program holding
  it) changes nothing: the app says so and the ticker tries again (#102). Problems that name a character show on its row and
  count in the tray line ("2 characters not backed up"). `src/status.rs` words the tray line and each
  character's note from the engine's reports, as plain tested functions.
  `src/tray.rs` is the menu bar or tray icon (a left click opens the window, a right click the menu), `src/window.rs` opens the window under it with tauri-plugin-positioner and hides it when it loses focus, except while one of our dialogs is open or a link waits on the browser (so dialogs run from Rust, through `window::holding`, and confirmations are inline in the window), `src/commands.rs` is what the
  window can ask (anything that restarts the sync thread runs on a thread
  of its own), `src/account.rs` holds the account screens' calls
  (characters, history, restore, remove a character, PCs, the world
  timeline's switch, export; delete
  everything only opens the server's `/delete` page in the browser, since
  it takes a fresh Battle.net sign-in, #99): the
  window asks the app, which calls the server with the PC token, so the
  window never holds it. Answers pass through as JSON and the window reads
  them with `@road-to-sixty/api`'s types. Unlinking this PC revokes it on
  the server first, and still unlinks here when offline; and `src/main.rs` puts them together: closing the window
  only hides it, and only Quit in the menu ends the app.
  `src/appimage.rs` is what running as a Linux AppImage changes: the browser
  is started without the AppImage's library folders (they break the host's
  programs), and the autostart entry's Exec line is written again quoted,
  since the plugin leaves a path with spaces unquoted. While linking, the
  window also shows the link page's address. `src/addons.rs` checks for an addon release with the app's own check (at start and every six hours, on a thread of its own), and on the 30-second ticker lists every game folder with its addon state and puts waiting updates into games that aren't running; it remembers the switch and each folder's last install in `addon/addon.json`, never `state.json`, and writes only `RoadToSixty`. `src/update.rs` checks the downloads bucket's `latest.json` at start and
  every six hours (never in debug builds), downloads a newer version at
  once, and restarts into it only while the window is hidden and the sync
  thread isn't busy, or when the player asks (the tray item or Restart
  now). Installing waits for the restart, because on Windows it ends the
  app. A `version` file in the data folder tells a start after an update,
  which stays hidden and says "Updated to X" for an hour. Start at login is tauri-plugin-autostart (a LaunchAgent on the Mac,
  the per-user Run key on Windows, `~/.config/autostart` on Linux pointing
  at the AppImage file itself, so moving the file breaks it), started with `--hidden`.
- `src/` is the app's window, Vite and React styled from `packages/ui`.
  The Characters list shows the last played first (`byPlayed` in
  `format.ts`, by the server's `lastPlayedAt`), with characters the server
  doesn't have yet on top. It puts test characters in a group of their own,
  hidden until Show is pressed, with one button to remove them all
  (`isTest` in `format.ts`): the server's `game` is `_classic_beta_`, or
  it is `_forever_` and the character was last played before Forever's
  launch. The beta's characters came along into `_forever_` and the
  stress test was played there, so neither the folder nor the realm's
  name tells them apart. The engine doesn't upload such a file
  (`test_journey` in `sync.rs`, by the times in the file, as the server's
  row isn't there to ask), and lists it only while the server has it
  (`local_characters` in `runner.rs`), so one taken out of the backup doesn't
  come back from another PC (#108); a later login sends it like any other.
  The launch time is in `format.ts`, `sync.rs`, the addon's `Roster.lua` and
  `tests/roster_test.lua`: change them together. Any other character the
  server doesn't have stays in the
  main list, since the app's own list doesn't know a file's game. Forever's
  realms show as their type (Normal, PvP, RP, RP-PvP), not their server
  names (`realmName`). History lists a name's
  earlier journeys (`earlier` from the server), each removable, and
  removes the character itself from the backup.
  `api.ts` is the only file that talks to the app (its commands and the
  `status` event); `FirstRun.tsx` (with the PC's name), `Characters.tsx`,
  `History.tsx` and `Account.tsx` are the screens, after the mockups'
  A-Characters-2, A-History and A-Account (#39). `format.ts` works out
  every word and number they show and is tested (`bun test src`).
  `Portrait.tsx` is a character's class icon with its level on it, on the
  list and History alike, so the name has its line to itself: Forever's
  names carry a surname, and the class shows in the icon and the name's
  colour. The
  class icons are in `packages/ui` (`@road-to-sixty/ui/classes`), cut
  from the game's art by `scripts/class-icons.py`. The class names and
  colours (`classColours`, which `format.ts` passes on as `CLASSES`) and
  the first run's fog road (`roads`) are there too, shared with the
  website's demo. `packages/ui/theme.css` gives every scrolling list a
  thin dark scroll bar (#41).
- `scripts/latest-json.ts` writes the updater's `latest.json` in the
  release workflow (`.github/workflows/desktop-release.yml`, on `app-v*`
  tags), which uploads the builds (the Mac app, the Windows installer and, from
  Ubuntu 22.04, the Linux AppImage once `linux-smoke.sh` passes) to the public R2 bucket
  `road-to-sixty-downloads` at `https://dl.roadtosixty.online/app/`. The
  old `dl.rts.everhold.online` address is gone, so an app older than 0.1.3
  can no longer update itself; reinstall it from the website.
- `scripts/linux-smoke.sh` starts the AppImage in a bare Arch Linux
  container (no WebKitGTK, GTK or tray library, as SteamOS may lack them)
  and saves a screenshot; `scripts/wine-check.sh` starts a stand-in
  `WowClassic.exe` through Wine and checks `rts-sync status` sees it
  running. Desktop CI's `desktop-app` job runs both on its Ubuntu 22.04 leg (#47). Tauri's AppImage packs the tray
  library itself; adding it again in `tauri.conf.json` breaks builds on
  Arch (#47).
- `Cargo.toml` is the Rust workspace; `rust-toolchain.toml` pins Rust.

## Commands (from apps/desktop)

```
bun run test                        # every Rust test (one needs luajit; build the window first) and the script tests
cargo run --bin rts-sync -- status  # what the engine finds on this PC; also link, once, run, unlink
bunx tauri dev                      # the app, using this PC's real link and WoW
bun run build                       # the window into dist/
bunx tauri build --bundles appimage # the Linux AppImage (on Linux, with the libraries in desktop-ci.yml)
bun run typecheck
```

If `cargo` isn't found, run `. ~/.cargo/env` first.

## Rules that bite

- The server limits how often a PC and an account may call it (429, see
  `apps/server/AGENTS.md`). `api.rs` turns a 429 into `ApiError::Busy`; a
  busy upload is skipped and the pass carries on, so journeys are still
  delivered. The pass lists it in `Report::busy` and the watcher sends it
  again `BUSY_RETRY` (15 minutes) later, since its next change may be days
  away. Never treat Busy as offline or a refusal.
- A character is named by the `rosterKey` in its saved file, never by the
  game's folder names, which don't give the realm the addon uses.
- `installs::find_installs` scans this machine's real WoW installs. Tests
  hand the engine made-up game folders instead (`watch::run` takes a
  `find` that returns them), so they never touch a real install or a real
  character.
- Tests that need a server use `api::fake`, which the `fake` feature lends
  to other crates' tests. The runner's tests pass a made-up `find` and a
  temporary data folder, so they never touch a real install or link.
- The engine's request and response shapes mirror `packages/api` by hand;
  the window imports `@road-to-sixty/api` itself. Change them together
  with the server.
- Updates are signed: the private key is only in GitHub secrets
  (`TAURI_SIGNING_PRIVATE_KEY` and its password) and in Jordan's
  `~/.config/road-to-sixty/`; the public key is in `tauri.conf.json`.
  Losing the private key means every installed copy has to be reinstalled
  by hand, so never regenerate it.
- Tray menu calls (`set_text` and friends) from any thread but the main
  one wait for the main thread. Never make them while holding a lock the
  main thread also takes: `Notifier::update` lets go of the status before
  it tells the tray, because the `status` command and the tray's own
  handlers read it on the main thread.
- Commands that aren't `async` run on the main thread. Anything slow
  (linking, stopping the sync thread) goes to a thread of its own.
- Files the game reads are written to a temporary file and renamed over the
  old one, so the game never reads half a file.
- A release needs `version` raised in both `src-tauri/tauri.conf.json` and
  `src-tauri/Cargo.toml`, and a tag `app-v<that version>`; the workflow
  refuses a tag that doesn't match. It also checks every `.sig` against the
  updater key in `tauri.conf.json` before uploading anything.
