# Painted map (packages/painted-map)

What Road to Sixty and Smooth Map have in common to draw the painted map with,
in Lua. The website's is `packages/map`, in TypeScript.

- `lua/`: the source. `Relief.lua` where a world position lands on the picture,
  how high the ground is, which textures a view needs (its header has the form
  of Smooth Map Assets' table); `Layers.lua` small helpers; `Lies.lua` where
  there is anything on a see-through picture; `Water.lua` the waves, surf, lava
  and fel; `Whirl.lua` the Maelstrom; `Sky.lua` the light by the hour (the
  website's `night.ts`: change both); `Ground.lua` the land's textures, the low
  sun and moon on its slopes and its lights by night.
- `sync.ts`: copies `lua/` into `PaintedMap/` of both addons.
- `tests/`: Relief.lua, Sky.lua and the waves' sizes. What each addon does with them is
  tested in the addon.

## Rules that bite

- Change `lua/`, never a copy, then run `bun run sync` from the repo root and
  commit both. `bun run test` fails while they differ.
- A new file also needs its line in both tocs (`PaintedMap/Name.lua`), before
  the files that use it.
- Files share the addon's own table `ns`, so nothing here may know which addon
  it is in. What it needs from one is said in its header: `ns.db.water` and
  `ns.db.whirl`, 0 to 1.
- Both addons ship on their own: a change here reaches players with the next
  release of each.
