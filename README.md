<p align="center"><img src="branding/curseforge-header-classes.gif" alt="Road to Sixty: every class, every road, from level 1 to 60. Roads in the class colours light up through a dotted fog of war"></p>

<p align="center">
  <a href="https://www.curseforge.com/wow/addons/road-to-sixty">Get the addon</a> ·
  <a href="https://roadtosixty.online">Get the app</a> ·
  <a href="https://discord.gg/nTXV8yA3cK">Join the Discord</a> ·
  <a href="CHANGELOG.md">What's new</a>
</p>

Two World of Warcraft addons for **WoW Forever** live here, with the app and
the website that go with them:

- **[Road to Sixty](#road-to-sixty)** records where your character goes from
  level 1 to 60 and plays it back on the map.
- **[Smooth Map](#smooth-map)** replaces the art of the game's world map with
  the land itself, seen from above at an angle. It is being tested and isn't
  out yet.

They share one repo because they share the map: its pictures, the code that
places things on it, and the tests.

# Road to Sixty

Records each character's road from level 1 to 60, then replays it on a
zoomable world map, in the spirit of Zelda's Hero's Path. It can only record
from the moment it is installed, so the earlier you add it the better.

![The journey map: a road across Kalimdor and the Eastern Kingdoms from level 1 to 30, with the day-by-day history beside it](apps/web/src/assets/journey/map-1.jpg)

## What it records

- **Every step:** where you walked, rode, flew and sailed, coloured by level.
  Boats and zeppelins, hearthstones and teleports each have their own look.
- **Every moment:** quests, kills, deaths, levels, dungeon and raid runs,
  groups and the people in them, guilds, reputation, professions and recipes,
  riding and mounts, rare mobs, and the gear you wore at each level.
- **The replay:** press Play and watch the whole road unfold, with kills,
  quest turn-ins and level-ups popping up along the way.
- **History and Stats:** a day-by-day list you can filter, and your totals.

Open the map with `/rts` (or `/roadtosixty`) or the minimap button.

## World PvP: battles and wars

Every player of the other faction you kill in the open world, and every
time one kills you, goes on your road: their name, class, level, race and
guild when you saw them, and the honor it gave.

- **Battles:** four or more kills and deaths close together become a battle
  on the map, your crest against theirs with the score beneath. Hover over
  one for its battle report: you against the player who killed you most,
  who won, the casualties on each side, and how it went kill by kill.
- **Played out in the replay:** when the replay reaches a battle it pauses
  while the fight plays out, the score counting up kill by kill before the
  verdict, at the same pace whatever the replay's speed.

![A journey's road through Hillsbrad Foothills: at each fight a battle marker springs up and its report plays the fight out kill by kill](branding/world-pvp-battles.gif)

- **Wars:** places you fight over again and again, such as Tarren Mill,
  keep one marker that grows with the fighting: your crests, then war
  banners from the third battle, gilded banners from the tenth. Hover over
  it for the war record: who holds the place, how each battle went, your
  nemesis there, and every battle in order (The Battle of Tarren Mill XII),
  each opening its own report.

![Tarren Mill fought over for two weeks: its marker grows from crests to war banners to gilded banners, then the war record opens and its battles' reports show beside it](branding/world-pvp-wars.gif)

## The app: one road on every PC

The addon works on its own and keeps everything in your WoW folder. If you
play one character on more than one computer, the free Road to Sixty app
(Mac, Windows, and Linux for the Steam Deck in Desktop Mode, from
[roadtosixty.online](https://roadtosixty.online))
backs your journeys up and merges them, so each PC shows the whole road:

- It sends the journey up when you log out, and brings the newest one back
  when the game starts.
- Sessions from different PCs are joined into one journey, not overwritten.
- Earlier versions are kept, so you can go back to one and switch back again.
- You sign in with Battle.net. Download your journeys or delete everything
  from the app at any time. See the [Privacy](https://roadtosixty.online/privacy)
  page for what is kept.

# Smooth Map

![Smooth Map: day and night go over Stormwind on the map](https://raw.githubusercontent.com/Jordanburch101/road-to-sixty/refs/heads/page-assets/smooth-map/banner.webp)

Press M and the flat map is gone: you see the mountains, towns, roads and
rivers of the game, and can scroll from the whole world down to one house.
It is still the game's own map, so quests and other addons' pins stay on it.

- **Cities and caves open up.** Point at Ironforge or a mine, or walk in, and
  the ground comes off so you can see where you are.
- **Day and night** follow the server's clock, with lamps and fires after dark.
- **Things move:** the sea, mist, lava, boats, zeppelins, and the animals on
  the flight paths. When you take a flight, you see yourself on yours.
- **Dungeon and raid entrances** are marked, and so are your faction's docks.
- **Questie, HandyNotes and Leatrix Maps** work with it.

![The mountain over Ironforge opens](https://raw.githubusercontent.com/Jordanburch101/road-to-sixty/refs/heads/page-assets/smooth-map/ironforge-opens.webp)

Its pictures are a second addon, **Smooth Map Assets** (about 740 MB). Road to
Sixty will use the same ones from version 2.0. Open the map with M or `/sm`,
and go back to the game's own with `/sm off`.

## Licence

MIT; see [LICENSE](LICENSE), but for one file: `apps/smooth-map/SmoothMap/TownsfolkPlaces.lua`, made from
Questie's database, is under [GPL 3](apps/smooth-map/SmoothMap/TownsfolkPlaces-LICENSE.txt). Pull requests are welcome: see
[CONTRIBUTING.md](CONTRIBUTING.md). The licence covers our own code. The map's
pictures are made from the game's art, which belongs to Blizzard
Entertainment, so they are not in this repo. These are fan projects, not
affiliated with or endorsed by Blizzard.

---

## Development

The repo is a Bun and Turborepo workspace. Each app and package has an
`AGENTS.md` with its own layout, commands and rules.

| Folder | What it is |
|---|---|
| `apps/addon/` | Road to Sixty (`RoadToSixty/`), its tests and release scripts |
| `apps/smooth-map/` | Smooth Map (`SmoothMap/`) and its tests |
| `apps/smooth-map-assets/` | Smooth Map Assets: the scripts that make the map's pictures. The pictures themselves aren't in the repo |
| `apps/testbed/` | Runs the addons without the game, in a simulated client (Windows, with the game installed) |
| `apps/server/` | The sync server: Elysia on Bun, Postgres, R2, Battle.net sign-in (`api.roadtosixty.online`) |
| `apps/desktop/` | The app: a Rust sync engine and a Tauri window |
| `apps/web/` | The website (Astro, served by nginx on our server): [roadtosixty.online](https://roadtosixty.online) |
| `packages/api/` | Request and response types shared by the server, app and website |
| `packages/map/` | The map on the website: how it is drawn, and the world timeline |
| `packages/ui/` | The look the app and website share: theme, fog of war, class icons |
| `branding/` | The animated CurseForge headers (`curseforge-header.ts` draws them), the world PvP GIFs, the settings cog, the CurseForge screenshots, and the text of each addon's CurseForge page (`curseforge*.md`, pasted there by hand). Smooth Map's moving pictures are on the branch `page-assets` |

```sh
bun install          # once
bun run test         # every test in the repo
bun run typecheck    # TypeScript in the server, website and packages
```

You need [LuaJIT](https://luajit.org/) on the path for the addons, standard
Lua 5.1 and Docker for the server's tests (`docker compose up -d` in
`apps/server/`), and Rust from rustup for the app.
[Lua Language Server](https://luals.github.io/) is optional; when installed,
`apps/addon/check.ps1` also reports its diagnostics.

### Road to Sixty

```powershell
cd apps/addon
./check.ps1               # syntax check, diagnostics, offline tests
./scripts/package.ps1     # release build to build/ and dist/, plus a load test in toc order
```

To try the source in game, link or copy `apps/addon/RoadToSixty/` into
`World of Warcraft/_forever_/Interface/AddOns/`. The source includes the
developer tools (`/rts seed`, `/rts swatch`, `/rts icons`, `/rts probe`,
`/rts terrain`, `/rts zoneprobe`, `/rts levelart`, `/rts tiles`, `/rts perf`). Release builds
leave out anything between `#@debug@` / `#@end-debug@` in the toc and
`--@debug@` / `--@end-debug@` in Lua, and drop files the toc no longer lists.

Zone map data (`ZoneOverlays.lua`, `ZoneMasks/`) is generated from the
client's tables on wago.tools. After a patch that changes map art, rerun
`python apps/addon/scripts/zone-overlays.py <build>` (needs Pillow). After any
patch, `apps/addon/scripts/sync-version.ps1` sets the toc's interface number
from the installed client.

### Smooth Map

```sh
cd apps/smooth-map
bun run test              # the light by the hour, and which cave one is in
bun run bench             # what each frame costs, on a stand-in for the game; needs Smooth Map Assets
```

To try it in game, link or copy `apps/smooth-map/SmoothMap/` into `AddOns/`.
It needs Smooth Map Assets there too, and the folder in this repo is no use
for that, as it has no pictures. For `bench`, set `SMOOTH_MAP_ASSETS` to the
folder of the installed one. Until Smooth Map Assets is out, only `test`
works for anyone but the maintainer.

### Releases

- **Road to Sixty:** add the version's section to `CHANGELOG.md`, then push an
  annotated tag such as `v1.9.0`. The Release workflow checks, builds, makes
  the GitHub release and uploads to CurseForge (tags containing `alpha` or
  `beta` are pre-releases). Watch it to the end: the GitHub release can
  succeed while the CurseForge upload fails, and `curseforge-check.yml`
  re-uploads an existing release.
- **Smooth Map:** add the version's section to `apps/smooth-map/CHANGELOG.md`,
  then push a tag such as `smooth-map-v1.0.1`. Its workflow does the same, and
  uploads an existing release again when run by hand with its tag.
- **Smooth Map Assets:** `python apps/smooth-map-assets/scripts/package.py
  <version>` makes the zip, on the PC that has the pictures, and it is uploaded
  to CurseForge by hand.
- **App:** set the version in `apps/desktop/src-tauri/tauri.conf.json` and
  `Cargo.toml`, then push a tag such as `app-v0.1.3`. The workflow builds the
  Mac, Windows and Linux apps, signs the updates and uploads them to
  `dl.roadtosixty.online`, where installed apps pick them up.
- **Server and website:** Dokploy deploys them from `main` on every push.
  Pull requests go to `main`, and merging one is what puts it live. Every pull
  request gets a preview of the website, shown as a GitHub deployment
  (`.github/workflows/preview-deployments.yml`).

CI (`.github/workflows/ci.yml`) runs every check on pull requests and on
pushes to `main`.
