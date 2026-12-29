# Smooth Map for addon authors

Smooth Map lays its painted map over the game's world map. What your addon has on the map's canvas is moved to its place on the painted
one by itself: pins placed with `SetPosition`, HereBeDragons' pins, frames, textures and lines tied to the canvas or to a layer on it.
There is nothing you need to do.

What it can't do for you is the pointer: `WorldMapFrame:GetNormalizedCursorPosition()` answers for the flat map underneath, which lies
elsewhere. For that there is `SmoothMapAPI`:

```lua
-- Where the pointer is, for a tooltip or a click.
local mapID, x, y = WorldMapFrame:GetMapID(), WorldMapFrame:GetNormalizedCursorPosition()
if SmoothMapAPI and SmoothMapAPI.IsPainted() then
    mapID, x, y = SmoothMapAPI.PlaceAtPointer()
end
```

- `SmoothMapAPI.version`: 1. It goes up only if something here changes its meaning.
- `SmoothMapAPI.IsPainted()`: whether the painted map is showing now. Before the map was first opened, false.
- `SmoothMapAPI.PlaceAtPointer([mapID])`: the zone under the pointer and the place in it, `mapID, x, y` with x and y from 0 to 1; or, with a
  map given, the place on that one. Nothing if the pointer isn't on the painted map, or not on that map.

Canvas click handlers (`AddCanvasClickHandler`) are called for clicks with Ctrl, Alt or Shift held, with the right place, and while they
run `GetNormalizedCursorPosition` is right too. Other clicks drag and zoom the painted map.
