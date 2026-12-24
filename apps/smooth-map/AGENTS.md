# Smooth Map (apps/smooth-map)

A map addon of its own: the painted relief map in a window (`/sm`), with
moving water, mist, the Maelstrom, and day and night by the server's clock.
Forever only, not released yet. Its pictures are Smooth Map Assets'
(`apps/smooth-map-assets`), loaded when the map is first opened.

## Layout (SmoothMap/, in toc order)

| File | Role |
|---|---|
| Core.lua | `SmoothMapDB` (its header has the form), `/sm`, the key binding |
| Relief.lua | where a world position lands on the picture, which textures a view needs. Road to Sixty's file, letter for letter: change both, the test holds them alike |
| Sky.lua | the light by the hour (the website's `night.ts`), and the two sizes a repeating pattern is drawn at (no game calls) |
| Ground.lua | the land's textures, its lights by night, the open city |
| Whirl.lua | the Maelstrom |
| Flames.lua | close by: flickering flames, chimney smoke |
| Living.lua | the clock, the water, lava and fel, mist and clouds, and each frame's work |
| Map.lua | the window, panning and zooming, names, the character |
| Settings.lua | the settings panel |

## Rules that bite

- An addon has no shaders. What moves is a baked picture slid, turned or
  swapped under a mask (`living.py` in the assets makes them). Not possible:
  the low sun or the moon lighting slopes from one side, waves that bend
  what is under them.
- Set nothing every frame that hasn't changed: water changes its picture
  some 16 times a second, and its place only when the view moves.
- Everything lies on one frame in picture units; a pan or zoom moves and
  scales only that.
- Patterns keep their size on the screen (`Sky.Octaves`), or they shimmer
  from far off and show as squares close by.
- Jordan's taste (from the website's map): mist pale and thin, clouds very
  light, no rain or snow, changes of light always gradual.

## Trying it

```
luajit tests/sky_test.lua               # from here
bun testbed.ts run smooth --addon <SmoothMap folder> --addon <SmoothMapAssets folder>     # from apps/testbed
```

Seen only in the test bed so far. To check in game: repeating textures under
a mask (DXT5), eight-corner texture coordinates on a masked texture (the
Maelstrom), and speed.
