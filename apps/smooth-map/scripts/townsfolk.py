"""Where the townsfolk stand, for Smooth Map's Townsfolk.lua where there is no Questie to ask:

  python scripts/townsfolk.py <folder with classic.sql, UiMapAssignment.csv, UiMap.csv and FactionTemplate.csv>

classic.sql is the full database of CMaNGOS for 1.12 (github.com/cmangos/classic-db, Full_DB, unpacked): of it only what the
game itself shows is taken, which NPC of what name stands where and what it is for. The tables are the client's, from wago.tools
(https://wago.tools/db2/<Table>/csv?build=<build>). Writes SmoothMap/TownsfolkPlaces.lua, whose form is in its header.

That is the world as it was in Classic. Whom Forever adds is in townsfolk-forever.csv beside this, kept by hand: who, what for (a kind,
or several) and where, from two sources. "own" is what Jordan's characters met, standing beside it (within some 3 yards); "tylesser" is
Tylesser - Data (github.com/Tylesser/TylesserData, MIT, what its players met, within some 8 yards), whose notice goes into the file
written. Never add to it from Questie's database: its licence doesn't allow that. Still missing are many in Dalaran, the Riverglades
and Shen'dralas. Where it and Questie have the same NPC they agree to a yard (compared 2027-01-01). With Questie installed Townsfolk.lua takes Questie's, which has those too.
"""
import csv
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

VENDOR, TRAINER, SPIRIT, INN, BANK, AUCTION, STABLE, REPAIR = 4, 16, 32, 128, 256, 4096, 8192, 16384       # NpcFlags, 1.12's
FLAGS = {"vendor": VENDOR, "repair": REPAIR, "innkeeper": INN, "banker": BANK, "auctioneer": AUCTION, "stable": STABLE}
AMMO = {2512, 2515, 3030, 11285, 19316, 2516, 2519, 3033, 11284, 19317}       # Townsfolk.lua's
CLASSES = {1: "WARRIOR", 2: "PALADIN", 3: "HUNTER", 4: "ROGUE", 5: "PRIEST", 7: "SHAMAN", 8: "MAGE", 9: "WARLOCK", 11: "DRUID"}
FOREVER = Path(__file__).with_name("townsfolk-forever.csv")
BESIDE = 30                 # yards from a mailbox of the old world's within which one of Forever's is that one
NOTICE = '''-- Those Forever adds are in part from Tylesser - Data, which is under the MIT License:
-- Copyright (c) 2026 Tylesser
-- Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the
-- "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish,
-- distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to
-- the following conditions: The above copyright notice and this permission notice shall be included in all copies or substantial portions
-- of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
-- WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS
-- BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
-- CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
'''
# A profession by words of a trainer's title: Townsfolk.lua's WORDS, and two more that Questie's own lists know
WORDS = [("alchem", "alchemy"), ("blacksmith", "blacksmithing"), ("armorsmith", "blacksmithing"), ("weaponsmith", "blacksmithing"),
         ("enchant", "enchanting"), ("engineer", "engineering"), ("herbal", "herbalism"), ("leatherwork", "leatherworking"),
         ("mining", "mining"), ("miner", "mining"), ("skinn", "skinning"), ("tailor", "tailoring"), ("cook", "cooking"), ("chef", "cooking"),
         ("fishing", "fishing"), ("fisherman", "fishing"), ("first aid", "firstaid"), ("physician", "firstaid"),
         ("weapon crafter", "blacksmithing"), ("trauma", "firstaid")]
CITIES = {1453, 1454, 1455, 1456, 1457, 1458}
UNDERCITY = 1458
SPIRIT_HEALER = 6491
MAILBOX = 19                # a game object's type
WANDER = 6                  # one with more places in a zone than this walks about: one place, as Townsfolk.lua does it


def tuples(text):
    """The rows of an INSERT's VALUES: quotes, escapes and NULL as MySQL writes them"""
    row, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == "(":
            row = []; i += 1
        elif c == "'":
            j, out = i + 1, []
            while text[j] != "'" or text[j + 1] == "'":
                if text[j] == "\\" or text[j] == "'":
                    j += 1
                out.append(text[j]); j += 1
            row.append("".join(out)); i = j + 1
        elif c == ")":
            yield row
            i += 1
        elif c in ", ;\n\r":
            i += 1
        else:
            j = i
            while text[j] not in ",)":
                j += 1
            word = text[i:j]; i = j
            row.append(None if word == "NULL" else float(word) if "." in word or "e" in word else int(word))


def tables(path, wanted):
    """Each wanted table's rows, by the names of their columns"""
    found, columns, current = {t: [] for t in wanted}, {}, None
    for line in open(path, encoding="utf-8", errors="replace"):
        if line.startswith("CREATE TABLE"):
            current = re.match(r"CREATE TABLE `(\w+)`", line)[1]; columns[current] = []
        elif current and line.startswith("  `"):
            columns[current].append(re.match(r"  `([^`]+)`", line)[1])
        elif line.startswith("INSERT INTO"):
            head = re.match(r"INSERT INTO `(\w+)` VALUES ", line)
            if head and head[1] in found:
                found[head[1]] += [dict(zip(columns[head[1]], r)) for r in tuples(line[head.end():])]
    return found


def rows(folder, name):
    return list(csv.DictReader(open(folder / f"{name}.csv", encoding="utf-8-sig")))


def sides(folder):
    """Whom a faction's NPCs deal with: "A", "H" or "AH", by what the client has as their enemies (players are 1, the Alliance 2, the Horde 4)"""
    found = {}
    for r in rows(folder, "FactionTemplate"):
        enemies, friends = int(r["EnemyGroup"]), int(r["FriendGroup"])
        found[int(r["ID"])] = "".join(s for s, bit in (("A", 2), ("H", 4)) if not enemies & (bit | 1) or (friends & bit and not enemies & bit))
    return found


def teaches(npc):
    title = (npc["SubName"] or "").lower()
    if npc["TrainerType"] == 3 or "pet trainer" in title:
        return "petTrainer"
    if npc["TrainerType"] == 0 and npc["TrainerClass"] in CLASSES:
        return "classTrainer:" + CLASSES[npc["TrainerClass"]]
    return next((prof for word, prof in WORDS if word in title), "otherTrainer")


def main():
    folder = Path(sys.argv[1])
    sql = tables(folder / "classic.sql", ["creature", "creature_template", "creature_spawn_entry", "npc_vendor", "npc_vendor_template",
                                          "gameobject", "gameobject_template", "game_event_creature", "game_event_gameobject"])
    side = sides(folder)
    zones = {int(r["ID"]) for r in rows(folder, "UiMap") if r["Type"] == "3"}
    maps, lands = defaultdict(list), {}
    for r in rows(folder, "UiMapAssignment"):
        lands.setdefault(int(r["UiMapID"]), (r["MapID"], *(float(r[f"Region_{i}"]) for i in (0, 1, 3, 4))))
        if int(r["UiMapID"]) in zones and r["MapID"] in ("0", "1"):
            x1, y1, _, x2, y2, _ = (float(r[f"Region_{i}"]) for i in range(6))
            maps[int(r["MapID"])].append((int(r["UiMapID"]), x1, y1, x2, y2))

    def world(ui, u, v):
        land, x1, y1, x2, y2 = lands[ui]
        return land, x2 - (x2 - x1) * v / 100, y2 - (y2 - y1) * u / 100

    def place(land, x, y, z):
        """The game's map a place is on and where on it, in hundredths: a city's own before the zone it lies in, or the zone it is most in the middle of"""
        best = None
        for ui, x1, y1, x2, y2 in maps[land]:
            if x1 < x < x2 and y1 < y < y2 and (ui != UNDERCITY or z < 0):
                u, v = (y2 - y) / (y2 - y1), (x2 - x) / (x2 - x1)
                rank = (ui not in CITIES, max(abs(u - .5), abs(v - .5)))
                if not best or rank < best[0]:
                    best = (rank, ui, round(u * 100, 2), round(v * 100, 2))
        return best and best[1:]

    # (what stands there only for a feast or the Faire is left out)
    feasts = {r["guid"] for r in sql["game_event_creature"] if r["event"] > 0}
    entry = {}
    for r in sql["creature_spawn_entry"]:
        entry.setdefault(r["guid"], r["entry"])
    spawns = defaultdict(lambda: defaultdict(list))
    lost = Counter()

    def put(key, r):
        if r["map"] not in (0, 1):
            return
        at = place(r["map"], r["position_x"], r["position_y"], r["position_z"])
        if at:
            if at[1:] not in spawns[key][at[0]]:
                spawns[key][at[0]].append(at[1:])
        else:
            lost[key] += 1

    for r in sql["creature"]:
        if r["guid"] not in feasts:
            put(r["id"] or entry.get(r["guid"]), r)
    ammo = {r["entry"] for r in sql["npc_vendor"] if r["item"] in AMMO}
    stocks = {r["entry"] for r in sql["npc_vendor_template"] if r["item"] in AMMO}
    lines, many = [], Counter()
    clean = lambda s: (s or "").replace(";", ",").replace("]", ")").strip()

    def write(who, name, title, low, high, kinds, where, wander=True):
        text = []
        for ui in sorted(where):
            spots = where[ui]
            if wander and len(spots) > WANDER:
                mx, my = (sum(p[i] for p in spots) / len(spots) for i in (0, 1))
                spots = [min(spots, key=lambda p: (p[0] - mx) ** 2 + (p[1] - my) ** 2)]
            text.append(f"{ui}:" + " ".join(f"{u:g},{v:g}" for u, v in sorted(spots)))
            for k in kinds:
                many[k.split(":")[0]] += len(spots)
        if text:
            lines.append(";".join([who, clean(name), clean(title), f"{low}-{high}" if low else "", " ".join(kinds), "/".join(text)]))

    for npc in sorted(sql["creature_template"], key=lambda r: r["Entry"]):
        i, flags = npc["Entry"], npc["NpcFlags"]
        if i not in spawns:
            continue
        if i == SPIRIT_HEALER:
            write("AH", npc["Name"], None, 0, 0, ["spirit"], spawns[i], False)
            continue
        who = side.get(npc["Faction"], "")
        kinds = [k for k, bit in FLAGS.items() if flags & bit]
        # (the database gives a few who sell mounts an innkeeper's flag, and a smith an auctioneer's: their titles tell)
        words = f"{npc['Name']} {npc['SubName'] or ''}".lower()
        kinds = [k for k in kinds if k not in ("innkeeper", "auctioneer") or k in words]
        if flags & VENDOR and (i in ammo or npc["VendorTemplateId"] in stocks):
            kinds.append("ammo")
        if flags & TRAINER:
            kinds.append(teaches(npc))
        if who and kinds:
            write(who, npc["Name"], npc["SubName"], npc["MinLevel"], npc["MaxLevel"], kinds, spawns[i])

    feasts = {r["guid"] for r in sql["game_event_gameobject"] if r["event"] > 0}
    boxes = {r["entry"]: r for r in sql["gameobject_template"] if r["type"] == MAILBOX}
    spawns.clear()
    for r in sql["gameobject"]:
        if r["id"] in boxes and r["guid"] not in feasts:
            put(side.get(boxes[r["id"]]["faction"], "") or "AH", r)
    boxed = [world(ui, *p) for where in spawns.values() for ui, places in where.items() for p in places]
    for r in csv.DictReader(open(FOREVER, encoding="utf-8")):
        at = int(r["map"]), (float(r["x"]), float(r["y"]))
        if r["kinds"] != "mailbox":
            write(r["side"], r["name"], r["title"], r["low"], r["high"], r["kinds"].split(), {at[0]: [at[1]]})
            continue
        land, x, y = world(at[0], *at[1])
        if all(b[0] != land or (b[1] - x) ** 2 + (b[2] - y) ** 2 > BESIDE ** 2 for b in boxed):
            boxed.append((land, x, y))
            spawns[r["side"]][at[0]].append(at[1])
    for who, where in sorted(spawns.items()):
        write(who, "Mailbox", None, 0, 0, ["mailbox"], where, False)

    out = Path(__file__).parent.parent / "SmoothMap" / "TownsfolkPlaces.lua"
    out.write_text(
        "local _, ns = ...\n\n"
        "-- Generated by scripts/townsfolk.py, do not edit by hand: where the townsfolk stand, for who has no Questie (Townsfolk.lua). A line\n"
        "-- for each: whose side deals with them (A, H or AH); name; title; levels; the kinds they are of (a class trainer's with the class); and\n"
        "-- each of the game's maps with the places on it, in hundredths. One text, read only once a kind is switched on.\n"
        "-- The old world's are from CMaNGOS's classic-db.\n" + NOTICE +
        "ns.TownsfolkPlaces = [[\n" + "\n".join(lines) + "\n]]\n", encoding="utf-8", newline="\n")
    print(len(lines), "lines,", out.stat().st_size // 1024, "KB;", dict(many))
    print("on no map:", sum(lost.values()), lost.most_common(5))


if __name__ == "__main__":
    main()
