# Changelog

Player-facing notes for each release. The release workflow copies the
section for the tag's version to GitHub and CurseForge, and stops if there
is none. Write for players: what they can now do or see, and what was
broken and now works. Leave out internal changes. Sections are
`### New` and `### Fixed`; skip one that would be empty.

## 2.0.0

### New
- Your journey on a painted map. On WoW Forever, the map under your road is
  now a painting of the whole world, with its mountains, forests, towns and
  ruins, from both continents and Zephras Isle down to single houses. Your
  road climbs its hills and your flights pass over its peaks.
- The pictures come from an addon of their own, Smooth Map Assets. On WoW
  Forever, the CurseForge app installs it with this one; it is a big
  download, about 770 MB. Without it, and on Classic Era and the
  Anniversary realms, the map is the one you know, and your journey is
  recorded either way.
- With the painted map, the Terrain button goes between it and the
  parchment one, as you like, even in the middle of a replay.
- On the painted map, cities open as you point at them or as your replay
  passes through: roofs come off, and the Undercity and Ironforge show
  their streets.
- Its water moves: waves on the sea, surf along the shores and lava in the
  Burning Steppes. You can keep it still in the options.
- The dotted lines of boat and zeppelin trips are now off, so the sea stays
  clear. Turn on Show boat and zeppelin routes in the options to see them
  again; on the painted map they follow the course the ships really take,
  round the coasts.
- In the game's addon list, Road to Sixty is now under the heading Map.

## 1.24.2

### Fixed
- The Stats screen's comparison with your other characters now draws its
  lines whole, instead of in broken dashes.
- Endgame now starts at the moment you reached level 60, the same as
  Level 60 in the Levels menus. Before, it could start a little later.

## 1.24.1

### Fixed
- The map's Levels menus no longer show an empty level when a level up
  was missed, for example on another PC.
- Built by chazragg on GitHub. Thank you!

## 1.24.0

### New
- Hover over a player you have grouped with to see, on their tooltip, how
  many times you grouped, how long you spent together and the dungeons and
  raids you ran. It works alongside tooltip addons such as TacoTip, and can
  be turned off in the settings.

## 1.23.2

### Fixed
- The map, the settings and What's new now say who made Road to Sixty,
  with a link to support it on Patreon: click it to copy the address.

## 1.23.1

### Fixed
- Boat trips on the map now leave and arrive along the line the boat
  actually sailed, instead of setting off at an angle or turning back.
  They turn wide, as a ship would, and boats going the same way share
  one line rather than crossing or running side by side.
- Built by chazragg on GitHub. Thank you!

## 1.23.0

### New
- A new Social screen beside Map, Gear and Stats shows the people of your
  journey. It follows the range under the map, so it changes as you play.
- Lately lists what you did with other players, newest first: dungeon runs
  with your party and the blues that dropped, higher-level players who
  grouped with you, the quests and rares you did together, players you
  met again, gifts, and players who killed you. Anything new since you
  last looked is marked.
- Instances lists every dungeon, raid and battleground you have run, with
  your party and your loot.
- Click any face on the Social screen to see everything your journey
  remembers about that player: where you met, the time, kills and level
  ups you shared, and every group you were in together.

### Fixed
- Markers on the map no longer cover a hearthstone or teleport portal: they
  step aside so both can be seen and hovered.
- Clicking a level up or death inside a dungeon in History moves the map
  to the dungeon's door, even when it was saved without a place.
- Both fixes were made by chazragg on GitHub. Thank you!

## 1.22.0

### New
- Show any stretch of your journey: the range button under the map now
  picks Sessions, Levels or Dates, with From and To buttons to choose where
  it starts and ends. Today, Yesterday and the last 7 and 30 days are gone:
  pick any days you played from Dates instead.
- A /reload, or logging back in within 5 minutes, keeps the same session.
  Change the minutes in the settings, under Sessions.
- Sessions, Levels and Dates were built by chazragg on GitHub. Thank you!

### Fixed
- Clicking a level up or death inside a dungeon in History now takes the
  map to the dungeon's door, also on older journeys that saved no place
  for it.

## 1.21.0

### New
- Players of the other faction you kill in the open world are now recorded,
  with their name, rank, honor, and their level, race, class and guild if
  you saw them. They show on the map, in History and on the Stats screen.
- Deaths to other players have their own marker and a "Killed by players"
  filter, and keep your killer's class, level and race if you saw them.
- Battles: four or more kills and deaths in one place become one marker on
  the map, showing the score. Hover over it for a battle report: who won,
  who killed you most, and how the fight went.
- Places you fight over again, such as Tarren Mill, keep one marker that
  grows with each battle there, and a war record listing every battle.
- The replay pauses at each battle to play it out kill by kill. You can
  turn this off in the settings.
- The map no longer draws a line from where you died to the graveyard.

### Fixed
- Dying to your own backfiring explosive, such as Ez-Thro Dynamite, no
  longer says you killed yourself.
- Gear made several times in a row, such as cloth pieces from Create All,
  is now recorded one piece at a time, not as one craft of five.

## 1.20.13

### New
- The What's new window now opens only for bigger updates: the first time
  you play a 1.21 version, say, not for 1.20.13. It shows the notes of
  every version since you last saw it. Type /rts changes to see what's new
  at any time.

### Fixed
- Restoring an older version of a character in the Road to Sixty app could
  throw away play that was never backed up, such as what you played after
  the Forever client update of 21 November before updating Road to Sixty,
  or play on a second PC that had saved the character under another realm
  name. That play is now kept: such a restore is held back once, and the
  game tells you in chat when it happens. Quit the game so the app backs
  that play up, then pick the version again in the app to restore it.

## 1.20.12

### New
- The journey map shows your path in full detail when you zoom in on
  places you went through again and again, such as your starting town and
  the roads out of it. Loops you walked there were cut short before.

### Fixed
- Since the Forever client update of 21 November, the game no longer
  gives add-ons the realm's name, so the Road to Sixty app stopped backing
  up your characters and journeys from your other PCs stopped coming in.
  Both work again: log in and out once with this version, and a character
  saved without its realm since the update gets it back.
- Zooming the journey map in and out is smoother, and the map catches up
  faster after each zoom, most of all where many deaths, boat trips and
  dungeon trips cross the view.
- A few deaths showed on the journey map as a teleport, or as logging in
  when you reloaded or relogged right after dying. They now show as deaths,
  past ones too.
- A trip's tooltip on the journey map, and History, sometimes named the
  zone you left as where you landed, such as "Redridge Mountains to
  Redridge Mountains" for a trip that ended in Stormwind.
- A /reload or a quick relog no longer leaves a small dotted line on your
  path. And when the game or your PC crashed, which loses what you did since
  you last logged out, the map no longer draws a dotted line from where it
  last saved you to where you came back: the path just stops and starts
  again.

## 1.20.11

### Fixed
- Paths on the journey map follow where you walked more closely in places
  you have been through many times, such as the capitals. Where a newer
  walk runs along an older one, the map draws the newest on top and uses
  the room for finer detail. The first time you open the map after
  updating, this takes a few seconds to show.
- After zooming the journey map, the newest part of your path no longer
  goes missing until the replay moves.
- A rare killed in a dungeon while someone else had it targeted, such as
  your group's tank, now keeps its name in your History when you click
  its corpse afterwards, instead of showing as "a rare elite".

## 1.20.10

### Fixed
- No more error every few seconds while you play. It came from checking
  your Battle.net friends list, and that check now works too: a friend you
  share journeys with shows as online when Battle.net says they're
  playing that character.

## 1.20.9

### New
- The journey map now pans smoothly with your character during a replay,
  instead of jumping each time you reach the edge of the view. It does the
  same when you drag along the replay bar, and when the map follows you live.

## 1.20.8

### Fixed
- Paths on the journey map follow where you walked much more closely,
  especially in towns you pass through often: the lines keep to the
  streets and go round the corners instead of curving across them.

## 1.20.7

### New
- Hide characters you don't want on the map: right-click one in the
  Characters list. Hidden ones leave the list, the map and the Stats
  screen, and the list's filter has a Hidden group to bring them back.
  A character you've deleted in game can be deleted from the list too,
  once you type its name.

## 1.20.6

### Fixed
- Characters on one account that share a first name are kept apart by the
  Road to Sixty app and sync: each is backed up as itself and reaches your
  other PCs. Before, only the newest of them did. Each one is sorted out
  the next time you play it.

## 1.20.5

### New
- After each update, a window shows what's new, once per account, with
  the notes of every version you haven't seen yet. Type `/rts changes`
  to open it again.
- Loot, recipes, professions, mounts, enchants and other entries with an
  item or spell icon in the History list sit in an item button frame, as
  in your bags and on the map. Uncommon and better loot keeps its quality
  colour around it.
- The map follows you live while it's open on your own journey: the arrow
  moves with you and the line grows as you go, so you can watch a flight
  across the map. Zoomed in, the map moves along with you, unless you've
  moved it away to look elsewhere.
- On the gear screen's Kept gear, weapons you swap back and forth (a sword
  and shield and a two-hander, say) show as the one you held most at each
  level, with a swap badge where you start swapping or switch which one
  you favour. Hover a bar for how long each was in hand. The off hand
  stays one bar instead of emptying every time the two-hander goes on.

### Fixed
- The map opens faster on long journeys with many groups, and opening it
  again on Today, Last 7 days or Last 30 days is quick when nothing new
  was recorded.
- The Stats screen no longer stutters every few seconds while you play
  with a replay running or a bar hovered, and the bar you hover stays
  picked.
- Clicking a zone on the Stats screen that you entered before the date
  range takes the replay to the range's start instead of the start of
  the journey.
- The gear screen's character and the gear card show both weapons when
  you hold two one-handers. The off hand weapon was missing.

## 1.20.4

### New
- The Friends tab offers Sync only to friends who are online. A friend
  who is offline shows "Offline" in its place, and Sync comes back when
  they log in. Friends on your WoW or Battle.net friends list show as soon
  as the game knows; others are checked when you log in and when you
  open the tab. Hovering a friend says whether they are online.
- Automatic sync passes over friends it knows are offline.
- Map markers drawn from game icons (professions, recipes, reputation,
  riding and mounts) sit in the same item button frame as gathering nodes
  and duels, so they stand out from the map. Duels' icons are now the
  same size as the rest.
- Groups on the map show as one party or raid icon instead of a row of
  portraits. Hover it to see who was in the group.

### Fixed
- Syncing with a friend who is offline says so at once, instead of
  waiting on "Asking..." and printing "No player named" in chat.

## 1.20.3

### Fixed
- On Forever, your own characters show by first and last name in the
  journey map's Characters list, on the map and on the Stats screen, as
  friends already do, so characters that share a first name can be told
  apart. Each character's surname shows once it has logged in with this
  version.

## 1.20.2

### Fixed
- A character whose saved journey is missing at login, as after a rename,
  gets it back from the copy the journey map keeps on this PC, instead of
  starting a new one. Chat says when this happens.
- A friend whose name starts with an accented letter, such as "Âura",
  lost that letter when added and could not be synced. Their name is now
  kept whole.

## 1.20.1

### Fixed
- When the game won't let a sync start from inside a dungeon, raid or
  battleground, Road to Sixty now says that is why, instead of asking if
  your friend is online. When a friend doesn't answer, the message says
  they may be inside one.
- A friend's journey that was missing details the map needs, or held
  numbers that can't be real, could break the map, History or the Stats
  screen. It is now refused.
- After a friend played on a second PC, the next sync could put part of
  their journey in the wrong place. It now fetches that part again.
- An automatic sync hides more of the "No player named" lines for friends
  who are offline.

## 1.20.0

### Fixed
- The last few steps before logging out, a hearthstone, a loading screen
  or a dungeon door are now kept on the map. Before, the path could stop
  up to 30 seconds short of where you were.
- Dying, or taking a flight, a little after a hearthstone that moved you
  nowhere is no longer drawn as a hearthstone. Walking out of a dungeon
  you logged in inside is drawn as leaving it, not as a login.
- A rare looted after a sync between two PCs no longer shows twice in
  History. Rares already shown twice are put back to one.
- Inside a dungeon, a rare killed just after one of its adds is no longer
  saved under the add's name.
- Deaths name the killer even when your computer's clock is off.
- Gear in your bags that loads late at login keeps where it came from
  when you put it on, instead of showing as unknown.
- Gear bought by dragging it from a merchant into your bags now shows
  the merchant it came from.
- On the Stats screen, Slowest level and Best XP per hour now say they
  count from level 10, instead of "Nothing in this range yet", until
  your character has finished level 10.
- If a character's saved journey belonged to another character of the
  same name (one deleted, or moved from another realm), it is now kept in
  the journey map's Characters list instead of being cleared, and chat
  says so.

## 1.19.5

### Fixed
- On Forever, characters from the beta and the stress test no longer
  show in the journey map's Characters list. Their realms are gone, so
  they could never be logged in again. Their journeys stay saved.
- A short hearthstone, such as one inside Northshire, now shows on the map
  as a hearthstone. Before, a trip of under 300 yards with no loading
  screen was drawn as a walk.

## 1.19.4

### Fixed
- Friends on Forever can be added by their full name, first and last
  (`/rts friend Ann Lee`, or Ann-Lee). Before, a name with a space was
  refused, so a Forever friend could not be added at all.

## 1.19.3

### Fixed
- Battlegrounds on Forever record the result, your score and the map's
  own numbers (flags, towers). Forever keeps the score hidden until the
  match ends, so a battleground left before the end has no score.
- Poisons, oils and sharpening stones are never recorded as enchants on
  Forever.
- Delete everything in the app now asks you to confirm in your browser,
  signed in with Battle.net, so a PC linked by someone else can't delete
  your account. This needs app 0.1.13.
- Linking a PC that is refused (20 PCs already, or 10 linked today) no
  longer uses up the code: once you unlink a PC, the same code works.

## 1.19.2

### Fixed
- Cooking, Fishing and First Aid are recorded on Forever. Before, a
  character without both main professions (or without First Aid) had its
  later professions and their skill points left out. Ones already known
  show as known from the start of the journey.
- Gear is read with the game's current functions on Forever, so it is
  still recorded if the game's fallback for older addons is turned off.
- A slow login no longer forgets the gear you wear, which made every item
  look newly put on once it loaded.
- No errors or missed records from system messages inside dungeons, raids
  and battlegrounds on Forever, where the game hides them from addons.
- A dungeon left, then finished later, no longer comes back after a sync
  as a second run, counted twice.

## 1.19.0

### New
- Sync journeys with friends in game. Add each other in the journey map's
  new Friends tab, then choose Sync, or have it happen every 5, 15
  or 30 minutes. Click a friend to replay their journey. Your friends
  list is shared by every character on your account, so a friend can
  sync any of them, and they see your BattleTag.
- Replay several characters at once, yours and your friends'. Tick them
  in the Characters tab, pick a mode from the menu at the top right of
  the map, then press play. Real Time plays by the real date and time,
  and Play Time starts everyone together and leaves out time logged off.
  Speeds run from 2 minutes to a day a second, and ticked characters'
  paths curve when zoomed in, like your own.
- The Characters tab can show everyone, just your characters or one
  friend, and tags friends with their BattleTag.

## 1.18.0

### New
- The replay bar under the journey map marks each week after you reach
  the level cap, with a label every fifth week, and hovering it there
  says which week at the cap that moment was.
- Duels are now recorded: who you fought, whether you won, lost or one
  of you fled, who challenged whom, and where. Duels to the death on
  Hardcore realms are marked as such. History lists them under a Duels
  filter in Social, the map marks where each was fought, and the Stats
  screen's Life pane counts your wins and losses and who you dueled most.

## 1.17.0

### New
- A Stats screen beside Map and Gear at the top of the journey map, in
  place of the old Stats tab. It shows your time played, distance
  travelled, kills, quests, deaths, gold and dungeons, and a bar for each
  level: time, kills, deaths, gold or XP an hour. Hover a bar to see that
  level, or click it to replay from its level up. The numbers follow the
  date range you pick and grow as the replay plays.
- Records on the Stats screen: your slowest level, best XP an hour,
  deadliest level, nemesis, most killed mob, longest worn item, most gold
  held, longest without dying, favourite dungeon and most gathered. Click
  one to see where it happened.
- Compare your time to each level with your other characters, with a
  larger window to choose which ones to show and to compare kills,
  deaths, quests or gold too.
- Zones by time, coloured by the levels you spent there, and your
  professions, reputation and guild at any point of the journey.
- A new switch at the bottom right of the journey map shows the whole journey,
  only the levelling, or only the endgame after reaching the level cap.
  It works on the map, the gear screen and the Stats screen. With the
  endgame picked, the Stats screen counts weeks at the cap: raids,
  dungeons and a bar for each week.
- Every profession skill point is now recorded, with where and when you
  earned it.
- What you craft is now recorded: the item, how many, its profession and
  where you made it.
- Your gold is now recorded at each login and logout.

### Fixed
- The gear screen no longer floods errors on characters whose items the
  game has not loaded.

## 1.16.0

### New
- Mining, herbalism and fishing are recorded. Each mining and herb node
  you gather shows on the journey map with its ore or herb icon, and a
  count when you came back to the same spot. Hover it to see when, and
  everything it gave you.
- Places you fished show as fishing spots on the map, with how many times
  you fished there. Hover one to see each trip and everything you caught.
- History lists every gather and fishing trip with what it gave. Show or
  hide them with Mining, Herbalism and Fishing under the Learned filter.
- Dragging along the replay timeline while zoomed in moves the map with
  your character, as the replay does.
- The journey map opens where you left it, at the same zoom, until you
  reload or log out.
- Battlegrounds are recorded with their result: won or lost, how long,
  your killing blows, honorable kills, deaths, honor, damage and healing,
  the map's own score (towers, flags, bases) and the reputation you
  gained. History shows them with their own Battlegrounds filter, under
  Dungeons.
- Deaths say what killed you, from the game's death recap: "Killed by
  Gorehowl (Mortal Strike)", or "Died: Falling".
- History folds what happened inside a dungeon, raid or battleground
  (deaths, loot, level ups) under its row, and the green and better items
  a node gave (silver ore, gems) under the gather. Click the row to open it.

### Fixed
- Deaths and other moments inside a battleground no longer show on the
  map at the last dungeon you visited, or where you queued; History lists
  them under the battleground.
- History names the dungeon or battleground for deaths and other moments
  inside it, instead of the zone outside.
- Moments inside a dungeon or battleground after a reload there are placed
  at its entrance too.
- Battlegrounds no longer count everyone in them as your group.
- Group members no longer seem to leave and rejoin after a loading screen.
- A dungeon you logged out in ends when you logged out, instead of
  lasting until your next login.
- Your gear no longer seems to come off and go back on at login when it
  loads slowly, and gear worn all along is not noted as just looted.
- Professions you already had are no longer listed as learned on your
  first login with Road to Sixty.
- Rare mobs first killed in a dungeon are not counted again elsewhere.
- Mage teleports to Exodar, Silvermoon and Shattrath show as teleports.
- Characters viewed from another one no longer show a group or dungeon
  that had already ended.

## 1.15.0

### New
- A screenshot is taken each time you level up, saved in the game's
  Screenshots folder. Each level up on the journey map and in History says
  whether one was taken. Turn it off in the options.

## 1.14.0

### New
- Road to Sixty now runs on the Anniversary realms (The Burning Crusade).
- Zoomed all the way out, the journey map shows the Cosmic map: Azeroth
  bottom right and Outland top left. Zoom into either to go there, and
  your journey through the Dark Portal follows you.
- Outland's zones, Shattrath's city map, and the Blood Elf and Draenei
  lands all have full map art, with terrain when you turn it on.
- The gear screen's Endgame starts at the realm's level cap: 70 on the
  Anniversary realms.
- The replay is smoother: the arrow glides along your path and turns
  through bends instead of hopping from point to point.
- In the replay, long teleports and long boat trips now happen at once;
  only short ones are travelled.

### Fixed
- On Classic Era, quests in History show their names instead of a number.
- On Classic Era, the zone, level and boat icons show in History and its
  filter.
- On Classic Era, terrain no longer shows missing or wrong squares.
- Trips through the Dark Portal and city portals are drawn as teleports,
  not boat trips.
- A /reload during a flight no longer breaks the flight into a teleport.

## 1.13.0

### New
- Road to Sixty now runs on Classic Era as well as WoW Forever, and
  records your professions and recipes there too.
- A better looking journey map: land and sea between zones are painted
  like the zone maps around them (parchment, mountains, coast and sea),
  instead of a blurry close-up of the continent.
- Continents fade softly into the world map instead of ending in a
  straight line, and the map no longer changes as you pan across it.

### Fixed
- Redridge Mountains shows its own outline on the map again, instead of
  its whole map with a burnt edge.
- The gear screen no longer shows a line from the map's frame across the
  timeline.

## 1.12.0

### New
- A Gear screen: switch the journey map to Gear to see every piece of gear
  you wore, slot by slot, from your first level to 60 and your weeks of
  raiding after. Hover an item for its tooltip, where it came from, who
  enchanted it and how long you wore it. Move along the timeline and your
  character is shown in the gear of that moment. The mouse wheel zooms,
  dragging moves along, and the replay carries the view with it.
- Under the gear, your average item level over the journey, with a mark
  wherever a blue or epic went on.
- A date range for the journey map: see just today, yesterday, the last
  7 or 30 days, or all time. The path, the replay, the markers, the
  pop-ups and History all follow it.
- The Terrain and Gear card buttons now sit on the map itself, in its
  bottom left corner, as they only change the map. The Fit button is
  gone: the map fits your journey each time it opens.

### Fixed
- The replay played too fast to follow; it now plays at half the speed.
- Once a character had an enchant recorded, the journey map's History,
  Stats and Characters tabs could stay empty. They now fill in, and
  enchants show in History with their own icon.
- In the options, the Erase section no longer runs into the line below
  it on smaller windows; the options scroll instead.

## 1.11.0

### New
- Enchants on your gear are now part of your journey. History lists each
  one with the enchant, where it happened and who did it: you, or the
  enchanter you traded with.
- Gear you changed while the addon was turned off, or on a PC without it,
  now shows in your journey from your next login.

### Fixed
- The gear card for the level you start recording at (level 1 for a new
  character) now shows the gear you were wearing, instead of an empty
  card. Journeys recorded before show the gear from later in that level,
  marked as such.

## 1.10.2

### New
- Your path now keeps its real shape: circling a tree, turning a fence
  corner or doubling back shows on the map as you walked it, instead of
  being cut short with a straight line. Other characters' journeys on the
  map keep that detail too, from their next login.

## 1.10.1

### Fixed
- Two characters with the same name now each show in the map's character
  list, with their own journey, instead of only the one you logged in to
  last. A character that was missing shows again once you next log in to
  it.

## 1.10.0

### New
- Deleted a character and made a new one with the same name? The new
  character now starts a journey of its own, instead of carrying on the
  old one's.

### Fixed
- Erasing a character's journey now sticks with the Road to Sixty app:
  before, the app brought the old journey back at the next login. The
  backup keeps the old journey as an earlier one, which you can remove in
  the app.

## 1.9.0

### New
- Play one character on more than one computer? The free Road to Sixty
  app (Mac and Windows, from roadtosixty.online) now backs your journeys
  up and joins them together. When you log in, the addon brings in the
  journey the app put together from your other PCs, so each one shows the
  whole road. Without the app, nothing changes: the addon keeps working
  on its own.
- `/rts check` shows whether the journey from the app came in at login,
  and if it couldn't, why.

### Fixed
- Times are now taken from the realm's clock instead of your computer's,
  so a PC whose clock is off no longer puts your sessions out of order.
- Teleports the addon couldn't name, such as one from a quest or an NPC,
  are now drawn as portals and listed under Teleports, instead of a plain
  dotted line.
- The map opens faster when nothing new has been recorded, terrain comes
  in without a pause, starting from the middle, and long journeys with
  many kills replay more smoothly.

This version moves your saved journey to a new layout the first time you
log in. Going back to 1.8.0 afterwards isn't supported.

## 1.8.0

### New
- Rare mobs: the first time you kill each rare (the silver dragons), it is
  recorded where it fell, even a rare too low to give you experience, as
  long as you loot it or click its corpse. It shows in History and on the
  map with a silver dragon; hover it for a card with the rare's portrait,
  its level, where and when you killed it, your level then, and how often
  you have killed it. Stats counts your rares, and the History filter has
  a Rare mobs button. Inside dungeons, a rare that gives no experience is
  recorded as "a rare" or "a rare elite", as the game hides its name there.

### Fixed
- Your path and kills are now stored every minute while you play, not
  only when you log out, so a logout that goes wrong no longer loses the
  session or puts the wrong times on later kills.
- The journey map's replay and zooming run more smoothly on long
  journeys.
- Gaining weapon skill points and crafting no longer make the addon redo
  work it had already done.

## 1.7.0

### New
- Reputation: each time you reach a new standing with a faction (Friendly,
  Honored, Revered, Exalted, or a drop), it is recorded where you were. It
  shows in History in the standing's colour, as a marker on the map, and
  in Stats, where hovering Reputation lists every faction and when you
  reached its standing. Turn it on or off under Learned in the History
  filter.
- Riding and mounts: learning to ride and each new mount are recorded
  where they happened. They show in History, on the map (even zoomed
  out, like dungeons), and in Stats, where Riding tells the level you
  learned it at. Turn them on or off under Learned in the History filter.
- The History filter's Crafting button is now called Learned: it holds
  professions and recipes as before, and now reputation and riding too.
- Hovering the replay bar under the map now also shows your time played
  at that point of the journey, in total and in that level.
- Each level up now prints a short summary in chat: where you reached
  it, how long the last level took compared with the one before, and its
  kills, quests, deaths, distance walked and money. Click Open map in it
  to see the moment on the journey map. It can be turned off in the
  options.
- The game's "Total time played" lines no longer appear in chat at every
  level up; the summary above tells the time instead. Typing /played
  still shows them.

### Fixed
- The gear card's model now holds your main hand weapon. It showed the
  ranged weapon in hand instead, whatever your class; hunters still hold
  their bow.

## 1.6.1

### Fixed
- German clients no longer get a Lua error with every kill. Kills, loot,
  recipes and guild changes are now recorded there too, and on other
  clients whose messages number their parts.

## 1.6.0

### New
- Hearthstones and teleports are now portals on the map: a swirling
  portal where you left and a bright one where you arrived, green for
  hearthstones and blue for teleports. In the replay you dive into the
  first, a comet flies across, and you spin out of the second. Hover a
  portal to see a comet fly to where it leads. Portals show once you zoom
  in a little.
- Leaving a group inside a dungeon, which sends you to a graveyard, shows
  as a grey portal instead of a walk out of the dungeon.
- Dying inside a dungeon now shows as a ghostly line to the graveyard,
  like your corpse run back.
- Markers that would sit on top of each other, such as several groups
  formed at a dungeon's door or a guild joined and left by the bank, now
  show as one with a count. Hover it and they fan out so you can see each
  one. Markers of different kinds move apart a little so all stay
  readable.
- The replay celebrates each level you reach: your level badge pops up
  and flips to the new level with a golden flash.
- Your path is drawn in smooth curves when you zoom in.

### Fixed
- Levels reached and deaths inside a dungeon now show on the map, at the
  dungeon's entrance.
- Tooltips and History named "Eastern Kingdoms" instead of the zone in a
  few spots, such as the Deadmines' mine. Those are corrected, and the
  continent no longer counts as a discovered zone.
- A death could be counted twice. Deaths counted twice before are
  corrected.

## 1.5.0

### New
- Guilds: your journey records when you join or leave a guild and when
  your rank changes. They show in History and on the map with your
  guild's own banner, in its colours and with its emblem, and the replay
  celebrates joining a guild: the banner drops in to a burst of confetti,
  then stays on the map where it landed. A guild without a tabard gets a
  grey banner, filled in with its colours once it has one while you are
  still a member. Stats lists each guild you have been in and for how
  long, and the Characters tab shows each character's guild.
- Groups: your journey records every party and raid you join and who was
  in it. On the map, the members' portraits sit where the group formed
  and spread out when you hover them, with a card of who they were, how
  often you have grouped with each, when they came and went, and what
  you did together. Raids sum up their classes and pick out the players
  you know. Stats shows how many players you have met and who you group
  with most, and the History filter has a Social button for groups and
  guilds.
- Hovering a dungeon or raid run in History shows a card with everyone
  who was in it with you, what you did there and the loot.
- The minimap button has a new icon.
- Zephras Isle shows its terrain when you zoom in with terrain on, like
  the rest of the world.
- The replay no longer travels along the line between where you logged
  out and where you logged in next; it goes straight on from there.

### Fixed
- Dying in a dungeon and running back in no longer splits the run in
  two. Runs split this way before are joined.

## 1.4.0

### New
- Characters: click one of your characters on the Characters tab to see
  their whole journey on the map, with their history, stats, gear and
  replay. A label in the map's corner shows whose journey it is; click its
  X to go back to your own. Each character needs to log in once with this
  version to share their journey.
- Other characters' paths now keep their real shape and show their
  flights and travel, instead of rough straight lines.
- Boat and zeppelin trips are drawn like an adventure map: a dotted red
  line from a target ring where you set sail to an X where you landed.
  Boats sail round the coasts instead of over land, and a route you took
  more than once shows once, with the number of trips and the first and
  last in its tooltip. Forever's new boats and zeppelins are named, such
  as Powderfuse Port, Southshore and Valanaar.
- Hearthstones and teleports have their own look: a green ribbon of
  twining vines for hearthstones and a blue ribbon of arcane light for
  teleports. Between Kalimdor and the Eastern Kingdoms they gather into
  one lane each across the sea, so the middle of the map stays tidy.
- The replay follows you along boat trips, hearthstones and teleports,
  taking longer for longer journeys, instead of jumping straight to where
  you arrived.
- Capital cities: zooming in close with terrain off shows each city's own
  street plan, set into the land around it. Can be turned off in the
  options.

### Fixed
- Land that no zone map covers, such as the mountains around Stormwind,
  no longer turns into large blocks when zoomed in. It now looks like the
  parchment of the zone maps around it.
- The map around Stormwind no longer shows hard edges and burnt map
  borders.
- Zephras Isle now shows on the map, out at sea north of the Maelstrom,
  with your path, events and zeppelin trips there. Before, nothing you
  did on the island appeared. Zoomed out it looks like an unexplored map;
  zoom in to see it in full.

## 1.3.0

### New
- Professions: learning a profession or training to a new rank now shows
  up in your History and on the map, with a professions row in Stats.
- Recipes: every recipe you learn is recorded, from a trainer or a
  recipe item, and can be shown in History and on the map (hidden by
  default).
- Kill marks: a faint red stain on the map where you fought, building up
  in the areas you grinded. Can be turned off in the options.
- History filters are now grouped under eight icons. Left-click a group to
  toggle it, right-click to pick what it shows.

## 1.2.1

### New
- With terrain turned off, zooming in now fades into the game's own zone
  maps, fully revealed, for every zone at once.

## 1.2.0

### New
- Every kill is recorded. During the replay, kills pop up on the map with
  the creature's name and the experience gained, counting up for kills in
  a row. Can be turned off in the options.

## 1.1.0

### New
- Quest turn-ins pop up during the replay with the quest's name and
  experience. Can be turned off in the options.
- A "Quests turned in" filter in History, with map markers at each quest
  giver you visited.

## 1.0.0

### New
- First full release.
