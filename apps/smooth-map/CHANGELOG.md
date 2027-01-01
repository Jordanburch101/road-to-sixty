# Smooth Map

What changed in each version, written for players: the release workflow puts a version's section on CurseForge and in the GitHub
release (AGENTS.md, Release).

## 1.3.1

### New

- Townsfolk no longer need Questie. Vendors, trainers, mailboxes, innkeepers and the rest show on the map with Smooth Map alone. Some of
  those that are new in Forever, mostly in Dalaran and the Riverglades, still show only if you have Questie. Switch them on under
  "Townsfolk" and "Trainers" in the settings.
- Many more mailboxes, such as all those in Stormwind and Dalaran.

## 1.3.0

### New

- Townsfolk on the map, as OpenMap shows them: vendors, ammunition, repair, innkeepers, bankers, mailboxes, auctioneers, stable
  masters, your class trainers, pet trainers, a trainer for each profession, other trainers and spirit healers. Each has
  its own tick under "Townsfolk" and "Trainers" in the settings, and all start off. Point at one for its name. They come from
  Questie's list of NPCs, so they need Questie.
- Townsfolk never cover a dungeon, a flight master, a stop or each other: one that would waits until you zoom in. You can turn that
  off.
- Point at a dungeon's or raid's icon to see the levels it is for, in the colours quests have for you.
- Choose how large the icons are, how large your arrow is, and from how far out the icons begin to show, on the new "Icons" page
  of the settings.
- Fog of war: the land you haven't explored yet lies under an old sepia map of itself, which burns away as you explore. It goes by
  what the game itself counts as explored, so it matches the game's own map. Turn it off under "What it shows" in the settings.
- Point at a place you have found, such as Goldshire, and the bar under the map names it along with its zone.

## 1.2.0

### New

- Point at a zone and it lights up like golden torchlight, spreading over the land from your pointer. It fades as you move on.
- The levels a zone is for show under its name while you point at it, and beside its name on the bar under the map. (Moonglade has
  none, nor has Shen'dralas yet: nobody agrees on them.)
- Choose where the map opens: on you (and how close), on you at the zoom you last had, on your whole zone, or where you left it.
- The map can follow you while it is open: all the time, or only once you leave it alone. You choose how soon it comes back to
  you, how far you can walk before it moves, how quickly it moves, whether it shows more of what lies ahead, and whether it zooms
  out as you mount up or fly.
- The mouse wheel can zoom on what you point at, on you, or on the middle of the map. How far each turn goes, how long the map
  glides after a drag, and how close Find me takes you are yours to set too.
- The map works with a controller, with the game's Gamepad UI on. The left stick moves the cursor and pushes the map along at its
  edges, the right stick zooms, A goes to a zone or presses what you point at, X goes back out, and pressing the left stick sets
  or removes your map pin. A mouse still works alongside. If you would rather have the game's own map with a controller, untick it
  under "Opening the map" in the settings.
- The settings are a window of their own now, sorted into pages, and pointing at one says what it does.
- After a bigger update a window tells you what is new, once. The settings and `/sm changes` open it again.
- Blackrock Mountain opens with every room outside its dungeons, twice as sharp as before. It needs Smooth Map Assets 1.2.0.
- Smooth Map and OpenMap work together. A button on the bar under the map brings up OpenMap, and one in the upper right corner of
  OpenMap's map (or its menu) brings Smooth Map back, at the same place and just as close. With both on you
  start with Smooth Map; after that, whichever you had last is kept, and the
  window keeps the size and place OpenMap gives it. You can't change over in the middle of a fight.

### Changed

- The map opens on you now, close enough to see your zone. Before, it opened where you left it if you had only just closed it. To
  have that back, choose "Where I left it, then on me" under "Opening the map" in the settings.
- An open map stays where you put it. Before, it went back to you after half a minute untouched. To have that back, choose "When I
  leave it alone" under "Following me" in the settings.
- New players start with the game's arrow on the map. To see your own character there, running, riding and fighting as you do, tick
  "My character, not an arrow" in the settings. If you had the addon before, it stays as you have it.

### Fixed

- Sometimes you were not on the map at all, or there was a light with nobody in it. The arrow is there now when the
  game shows no character, and a fault in one part of the map no longer stops the rest.
- The wake behind a boat bends with the way it came, and the foam stays where it was made as the boat sails on. Before, it was one
  stiff picture that swung round with the boat.
- On a flight over mountains, what you ride no longer tips up and down under you while you sit upright.
- The map no longer zooms a little as you let go of the window's edge after resizing it.
- A click on a zone from far off takes you to it, as on the game's own map. Before, it did nothing.
- The strip with the hours takes quick clicks, and ends where you let go of it.

## 1.1.3

### Fixed

- Map pins land where you click, with Ctrl held or after the pin button. Before, they went to the wrong place and the button did
  nothing. You can also place one straight onto a zone from a continent's map.
- On docks and high bridges you now stand on them. Before, the map had you at the foot of Zephras Isle's cliffs, or on the floor of
  Thousand Needles' canyon. Your group, map pins and other marks there are right too.
- Shortest Path Forever: its route, stops, docks and flight masters are in the right place and stay there as you walk, and
  Shift-click sets your goal where you clicked. It draws its route only as far as the zone's map reaches, so go out to the
  continent to see all of it.
- Polestar: the way to your target, its marks, quest areas, rares and dungeons are in the right place and move with the map.
- Adventure Guide Forever: its numbered stops are in the right place.
- EllesmereUI: its map markers (dungeons, raids, boats, flight points) are in the right place.
- Marks, routes and lines from many other addons should be right too, gathering routes among them. Marks that were hidden under the
  land now show on top of it.
- The tooltips of the game's own quest areas come up over those areas.
- A note or pin made with a key held near a zone's border is no longer lost.
- `/sm report` also names what other addons have on the map that isn't followed yet.
- What an addon shows only as you point at the bare map can still be off, unless its author uses the new way to ask Smooth Map
  (API.md in the source).

## 1.1.2

### Fixed

- The marks, areas and paths of OneMoreQuest lie where they belong on the painted map. They were far off, and more so the closer you
  zoomed in. Its objectives no longer pop up in the wrong places as you point at the map; its own tooltips over areas and small
  icons show only on the game's flat map (`/sm off`).
- Where the game can't show your character on the map, the arrow is there instead. There could be a patch of golden light with nobody
  in it.
- `/sm report` prints a few lines about both, to send along if something still doesn't show.

## 1.1.1

### Fixed

- Left alone for half a minute the map goes back to you from any zoom. Zoomed far out it stayed where it was; now it comes in to your
  zone. A small stir of the mouse no longer counts as using the map.
- Closed for half a minute or longer, the map opens on you, at the zoom you had. Closed for less, it opens where you left it.
- After logging in or a `/reload` the map opens on your character, not where you left it the last time.
- Sent to a place near its edge, such as by Find me, the map no longer goes on working in the background after it has arrived.

## 1.1.0

Update Smooth Map Assets to 1.1.0 too: most of what is new needs its pictures. The CurseForge app does it for you.

### New

- Stormwind is finished: the keep and the Cathedral with their roofs and towers, closed roofs all over the city, walls that join, and
  trees and lawns round it. It opens a quarter at a time, the one you point at or stand in, with every shop, inn and hall in view.
- Caves and cities open more smoothly: the light runs through them evenly, and its edge is finer.
- The lifts of Thunder Bluff, Freewind Post and the Great Lift go up and down.
- Nefarian circles Blackrock Mountain, and goes out of sight behind it.
- A new bar under the map, part of the window's frame, in place of the buttons that lay over it. It shows where you are, what is under
  your pointer and the hour, with buttons for Find me and the settings. Click the hour to drag the day to any time.
- The names are lettered like those on the painted maps: lands and seas from far off, then zones, then towns, and small places from
  close up. They keep clear of icons and of each other. In languages other than English they are plain text.
- Leave the open map alone for half a minute and it glides back to you, at the zoom you had, and goes along with you until you use it
  again.
- The map opens where you left it, at the same zoom, also after logging out. If your character was in view when you closed it and
  has moved on since, it opens on them at that zoom.
- Everything that flies on the map moves smoothly now: the gryphons, wyverns, hippogryphs and bats, the one you or your group ride,
  Onyxia and Nefarian are the game's own models, in place of pictures. The devilsaws of Un'Goro are gone from the map.
- You are on the map yourself: your own character, in the gear you wear and with a soft light at your feet, in place of the arrow. On a
  mount you ride it there too, and in a fight you swing your weapon and the light beats red. If you like the arrow better, untick
  "Your character, not an arrow" in the settings.
- On a flight you see your own character on the creature you ride, in the gear you wear. Those in your group ride theirs too, while
  they are near you.
- Gulls fly over Stormwind's harbour, and a flock of them goes round the city. You can switch them off, with the gryphons and dragons, by
  "Creatures and birds" in the settings.
- With the addon DockWatch installed, boats and zeppelins keep to its times. Point at one to see
  how far along it is and when it leaves or arrives, or at a dock to see when each boat goes from there. "About" means DockWatch is
  only estimating, and may be well off. Near land they go at their real speed, and they fade out and in where the real ones skip the
  open sea.
- DockWatch's own icons and lines are hidden on the painted map, as they are placed for the flat one. Its list of times stays.
  Without DockWatch, nothing changes.
- The map is lighter on your computer. Water, mist, lava and lamplight are drawn only where there are any, it opens faster and takes
  less memory, and looks the same as before.
- Flight masters are on the map: gold where you have learned the flight path, grey where you haven't. Speak to a flight master once
  on each continent and the map knows all you have learned there. They can be switched off in the settings.
- In the game's addon list, Smooth Map is under the heading Map, with Smooth Map Assets folded in under it.

### Fixed

- On Zephras Isle, icons from Questie and other addons no longer vanish after a couple of seconds.
- Towns with several piers, Menethil Harbor and Auberdine, now have an icon at each one that says where its boat goes. Before,
  only one of the piers had an icon.

## 1.0.0

The first version. The world map shows the land itself, from the whole world down to a single house: moving water, mist, the
server's day and night, boats and flights on their routes, and cities, mines and caves that open.
