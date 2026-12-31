# Website (apps/web)

The public site (#1): what the addon and the app do, the app's download
for the visitor's computer (Mac, Windows, or Linux for the Steam Deck in
Desktop Mode, early, #47) with the first-run steps, Privacy and Terms.
Static pages built by Astro, served by nginx from a Docker image
(`Dockerfile`, `nginx.conf`) on the server that runs the sync server,
behind Cloudflare (#173). The design is
`docs/superpowers/specs/2026-10-15-website-design.md`; the mockups are the
"Website" row of the mockups canvas.

## Layout

- `src/pages/` are the pages: home, `download/` (one per platform),
  `privacy`, `terms`, `404`.
- `src/components/` are the home page's sections and the header, footer
  and download button. `src/layouts/Layout.astro` wraps every page.
- `src/download.ts` picks the download for the visitor's computer, and
  `src/countdown.ts` runs the flip board counting down to launch. The site
  sends those two, the app demo's island and the two short scripts in
  `Layout.astro` for the load-in animation (`src/styles/reveal.css`), and
  nothing else. `src/config.ts` reads the build settings.
- `src/demo.ts` is the app demo's story: what is on screen at each moment
  of the loop, as a plain function of time (tested in `src/demo.test.ts`).
  `AppDemo.tsx` plays it and is the one island. `DemoSetup.tsx` and
  `DemoCharacters.tsx` draw the app's two screens, and `DemoMotion.tsx`
  holds the moving pieces they share: crossfades, rolling numbers and
  folding steps. The keyframes are in `src/styles/site.css`. The cursor art
  is in `src/assets/demo/`.
- `src/map/` is what the map's pages add to the map, which is
  `packages/map` (its AGENTS.md has how it works): `timeline.ts`,
  `page.ts` and `home.ts` run the pages, `files.ts` says where the map's
  files are (the package knows no build settings), and `loader.ts` (with
  `MapLoader.astro`) is the timeline's loading screen. `MapControls.astro`
  (zoom and the Map options panel, a switch for each key of the package's
  `LightSwitches`) with `MapMenu.astro`, `controls.ts` and
  `styles/map.css` are the controls both pages have. The pages are in
  `src/views/` as `astro.config.mjs` decides whether a build has them.
  `timeline.astro` is the one it is for: every saved character from launch
  day on, without names, only in a build with `PUBLIC_TIMELINE` set.
  `map.astro` is one character's journey, only under `bun run dev`.
  `home.ts` plays a small copy of the timeline on the home page
  (`World.astro`). `SmoothMap.astro` is the timeline's card about the addon
  with this map; hiding it is kept in `localStorage`, as Privacy says.
  The dev server doesn't watch `public/map/` (tens of thousands of files):
  restart it after adding files there.
- `scripts/` makes the map's files into `public/map/`, which git ignores:
  `relief/` the ground and all on it, `map-game.py` the game's level-up light
  and loading bar, `map-tiles.py` downloads the game's files and says where the
  continents lie for both, `map-journey.lua` makes one character's journey
  without other players' names, and `map-roster.lua` then `map-crowd.ts`
  the timeline's trial data: this PC's own characters and simulated ones,
  which the page says, written by `timeline-folder.ts` as a night of the
  server's. The real data, every player's without names, is made each night
  by `apps/server/src/timeline.ts`. Usage is in each one's header.
- `scripts/relief/` is our own renderer for the map's ground:
  the game's heights, water and minimap art, unplayable land (outside
  every zone) filled with our own grown terrain, rendered in Blender on
  the GPU. Its README has the files and usage.
- `src/roads.ts` holds the fog's roads. The fog itself, the theme, the
  setup header's road and the class names and colours come from
  `packages/ui`.
- `src/assets/journey/` holds the in-game screenshots of the journey map,
  at 2000 px. The build makes AVIF, WebP and JPEG copies at 1040 and 2000
  px with sharp (Astro's `<Picture>`), so keep only the full-size originals.

## Commands (from apps/web)

```
bun test
bun run typecheck   # tsc over src/**/*.ts(x): astro check refuses TypeScript 7; src/map has its own tsconfig.map.json
bun run dev         # with .env copied from .env.example
bun run build
```

## Rules that bite

- The addon's address (CurseForge, also the Privacy and Terms pages'
  contact) and the site's address are build settings (`.env.example`),
  never in the public repo.
  A missing one stops the build, and so does an address without https://.
- The app demo (`AppDemo`, `client:visible`) is the one island that sends
  React to the browser. Everything else renders at build time, and its
  animation is CSS, still under reduced motion.
- The demo copies the app's `FirstRun.tsx` and `Characters.tsx` by hand.
  When the look of either screen changes, make the same change in
  `DemoSetup.tsx` and `DemoCharacters.tsx`. One difference is on purpose:
  where the app uses `text-faint` for text meant to be read (the line
  under a character, a folder's path, notes), the site uses `text-muted`,
  which is easier to read on the page. Dimmed parts such as waiting step
  numbers stay `text-faint`.
- The home page's timeline section, the hero's link to it and the links in
  the header and footer are all behind `TIMELINE` (`src/config.ts`), so a
  build without it is the site as it was. Its script and files load only
  once the section is near the screen, and it stops drawing off it
  (`stage.resting`).
- The fogs move a thousand dots each, which slowed the whole page even from
  off the screen: keep `content-visibility: auto` on what holds one.
- Content rises into place as it reaches the screen: each child of a
  `[data-reveal]` element that isn't `[data-reveal]` itself. `<body>` has
  it, so a new section rises as one block; give it `data-reveal` to bring
  in its pieces one by one, or `data-grow` to grow in like the map. A
  `display: contents` wrapper needs `data-reveal` too (Launch's), or it is
  a part that can't fade. A part's own `transition` is set aside only
  while it rises.
- The screenshots show only Jordan's own characters. Blur any other
  player's name before adding one.
- The map's ground is rendered from Blizzard's files, and its journeys are
  real players': none of `public/map/` is ever committed. A live site loads the art from
  `PUBLIC_MAP_ART`, a folder of the timeline's public bucket that
  `scripts/map-upload.ts` fills by hand. It sends only the art it names:
  never add a folder with journeys to it. (`relief-live/explore/`, the fog of
  war's files, is one journey's: `PRIVATE` there keeps it out.) No other addon's art or code goes
  in the map.
- Only our own pages may load that art and the timeline's data. Two settings
  in Cloudflare hold this, neither in the repo: the bucket's CORS list, and
  the zone's custom rule "Map art: block other websites", which answers 403
  on `map.roadtosixty.online` when the browser says the request is
  `Sec-Fetch-Site: cross-site`:

  ```
  (http.host eq "map.roadtosixty.online"
   and any(http.request.headers["sec-fetch-site"][*] eq "cross-site")
   and not starts_with(http.referer, "http://localhost:"))
  ```

  The site and pull request previews are on `roadtosixty.online`, so they
  pass; locally use `localhost`, not `127.0.0.1`. A page on another domain,
  or the desktop app's window, needs adding to both before it can show the
  map. It stops other websites, not downloads: a request from outside a
  browser has no such header and still gets the file.
- The Privacy page describes the world timeline and the app's switch to
  stay out of it (and `Facts.astro` says "nothing public") by the same
  `PUBLIC_TIMELINE`. Set it only once the app with the switch is released,
  and before the server's `TIMELINE` is on: the page must never be behind
  what is shown.
- No cookies, no analytics, and no fonts or scripts from other sites. The
  Privacy page says the site counts no visits; change it in the same
  commit if that ever changes.
- `nginx.conf` serves pages without a trailing-slash redirect, the 404 page
  for unknown paths, and caches `/_astro/` (hashed names) for a year. A
  new kind of route (a redirect, a header) goes there, not in Astro.
