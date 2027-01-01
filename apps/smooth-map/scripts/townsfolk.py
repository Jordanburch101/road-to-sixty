"""Where the townsfolk stand, for Smooth Map's Townsfolk.lua where there is no Questie to ask:

  python scripts/townsfolk.py <folder with questie.txt, classic.sql, UiMapAssignment.csv, UiMap.csv and FactionTemplate.csv>

The people are Questie's (QuestieDB 1.1.16, github.com/Questie/QuestieDB), by Jordan's decision of 2027-01-01. Its team lets others
copy from it under the GNU GPL, version 3, so what this writes, SmoothMap/TownsfolkPlaces.lua, is under that licence, not the MIT the
rest is under: it says so at its top, and TownsfolkPlaces-LICENSE.txt goes with it. Keep both.
questie.txt is what the test bed's scenario `questiedump` prints, its lines from "F|" and "Q|" on: make it again after a larger update
of Questie's.

The mailboxes are not Questie's, which has half as many: the old world's are from classic.sql, CMaNGOS's full database for 1.12
(github.com/cmangos/classic-db, Full_DB, unpacked; GPL 3 too), and Forever's from townsfolk-forever.csv beside this. That also has a few
people Questie lacks. It is kept by hand, from two sources: "own" is what Jordan's characters met, "tylesser" is Tylesser - Data
(github.com/Tylesser/TylesserData, MIT), whose notice goes into the file written.
The tables are the client's, from wago.tools (https://wago.tools/db2/<Table>/csv?build=<build>).
"""
import csv
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

FLAGS = {"vendor": "VENDOR", "repair": "REPAIR", "innkeeper": "INNKEEPER", "banker": "BANKER", "auctioneer": "AUCTIONEER", "stable": "STABLEMASTER"}
SKILLS = {129: "firstaid", 164: "blacksmithing", 165: "leatherworking", 171: "alchemy", 182: "herbalism", 185: "cooking", 186: "mining",
          197: "tailoring", 202: "engineering", 333: "enchanting", 356: "fishing", 393: "skinning"}       # Townsfolk.lua's
FOREVER = Path(__file__).with_name("townsfolk-forever.csv")
BESIDE = 30                 # yards from a mailbox of the old world's within which the nearest of Forever's is that one
NOTICE = '''-- This file is not under the MIT License the rest of Smooth Map is under, but under the GNU General Public License, version 3: see
-- TownsfolkPlaces-LICENSE.txt. The people are from Questie's database (github.com/Questie/QuestieDB, by Muehe, TheCrux (BreakBB), Logonz,
-- Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and everyone else who worked on it), version 1.1.16, taken and put into this form on
-- 2027-01-01: those with a service only, and one who walks about at one place. The mailboxes are from CMaNGOS's classic-db
-- (github.com/cmangos/classic-db) and, with a few more people, from Tylesser - Data, whose notice is in the same file.
'''
# A profession by words of a trainer's title, where Questie's lists don't say: Townsfolk.lua's WORDS
WORDS = [("alchem", "alchemy"), ("blacksmith", "blacksmithing"), ("armorsmith", "blacksmithing"), ("weaponsmith", "blacksmithing"),
         ("enchant", "enchanting"), ("engineer", "engineering"), ("herbal", "herbalism"), ("leatherwork", "leatherworking"),
         ("mining", "mining"), ("miner", "mining"), ("skinn", "skinning"), ("tailor", "tailoring"), ("cook", "cooking"), ("chef", "cooking"),
         ("fishing", "fishing"), ("fisherman", "fishing"), ("first aid", "firstaid"), ("physician", "firstaid")]
WORLDS = ("0", "1", "2991")          # the continents and Zephras Isle: nobody in a dungeon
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


CLASSES = ("warrior", "paladin", "hunter", "rogue", "priest", "shaman", "mage", "warlock", "druid")


def teaches(title, skill, token):
    """What a trainer teaches, as Townsfolk.lua's Teaches has it: by Questie's lists first, then by the title"""
    title = title.lower()
    if skill and int(skill) in SKILLS:
        return SKILLS[int(skill)]
    if "pet trainer" in title:
        return "petTrainer"
    token = token or next((c.upper() for c in CLASSES if c in title), None)
    return f"classTrainer:{token}" if token else next((prof for word, prof in WORDS if word in title), "otherTrainer")


def main():
    folder = Path(sys.argv[1])
    sql = tables(folder / "classic.sql", ["gameobject", "gameobject_template", "game_event_gameobject", "creature", "game_event_creature"])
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

    lines, many, left = [], Counter(), []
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

    people = [line.rstrip("\n").split("|") for line in open(folder / "questie.txt", encoding="utf-8")]
    bits = dict(f.split("=") for f in next(p for p in people if p[0] == "F")[1:])
    names = set()
    # (who only comes for a feast or with the Darkmoon Faire is left out: nobody would be there on most days)
    guests = {r["guid"] for r in sql["game_event_creature"] if r["event"] > 0}
    guests = {r["id"] for r in sql["creature"] if r["guid"] in guests} - {r["id"] for r in sql["creature"] if r["guid"] not in guests}
    for p in sorted((p for p in people if p[0] == "Q"), key=lambda p: int(p[1])):
        _, i, name, title, low, high, who, flags, skill, token, ammo, places = p
        where = defaultdict(list)           # (two of Questie's areas may be on one map)
        for ui, spots in (m.split(":") for m in places.split("/")):
            where[int(ui)] += [tuple(map(float, s.split(","))) for s in spots.split(" ")]
        where = {ui: list(dict.fromkeys(spots)) for ui, spots in where.items() if ui in lands and lands[ui][0] in WORLDS}
        if int(i) == SPIRIT_HEALER:
            write("AH", name, None, 0, 0, ["spirit"], where, False)
            continue
        kinds = [k for k, flag in FLAGS.items() if int(flags) & int(bits[flag])] + (["ammo"] if ammo else [])
        if int(flags) & int(bits["TRAINER"]):
            kinds.append(teaches(title, skill, token))
        if who and kinds and where:
            names.add(name)
            if int(i) in guests:
                left.append(name)
                continue
            write(who, name, title, low, high, kinds, where)

    feasts = {r["guid"] for r in sql["game_event_gameobject"] if r["event"] > 0}
    boxes = {r["entry"]: r for r in sql["gameobject_template"] if r["type"] == MAILBOX}
    for r in sql["gameobject"]:
        if r["id"] in boxes and r["guid"] not in feasts:
            put(side.get(boxes[r["id"]]["faction"], "") or "AH", r)
    old = [world(ui, *p) for where in spawns.values() for ui, places in where.items() for p in places]
    boxes = []
    for r in csv.DictReader(open(FOREVER, encoding="utf-8")):
        at = int(r["map"]), (float(r["x"]), float(r["y"]))
        if r["kinds"] == "mailbox":
            boxes.append((r["side"], *at, world(at[0], *at[1])))
        elif r["name"] not in names:
            write(r["id"] + r["side"], r["name"], r["title"], r["low"], r["high"], r["kinds"].split(), {at[0]: [at[1]]})
    # (each of the old world's is one of Forever's at most, the nearest: two of those may stand close together)
    far = lambda a, b: ((a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) ** .5 if a[0] == b[0] else 1e9
    same = {min(range(len(boxes)), key=lambda k: far(boxes[k][3], o)) for o in old if min(far(b[3], o) for b in boxes) <= BESIDE}
    for k, (who, ui, spot, _) in enumerate(boxes):
        if k not in same:
            spawns[who][ui].append(spot)
    for who, where in sorted(spawns.items()):
        write(who, "Mailbox", None, 0, 0, ["mailbox"], where, False)

    out = Path(__file__).parent.parent / "SmoothMap" / "TownsfolkPlaces.lua"
    out.write_text(
        "local _, ns = ...\n\n"
        "-- Generated by scripts/townsfolk.py, do not edit by hand: where the townsfolk stand, for who has no Questie (Townsfolk.lua). A line\n"
        "-- for each: whose side deals with them (A, H or AH), after their id where Questie lacks them; name; title; levels; the kinds they are of (a class trainer's with the class); and\n"
        "-- each of the game's maps with the places on it, in hundredths. One text, read only once a kind is switched on.\n"
        + NOTICE +
        "ns.TownsfolkPlaces = [[\n" + "\n".join(lines) + "\n]]\n", encoding="utf-8", newline="\n")
    print(len(lines), "lines,", out.stat().st_size // 1024, "KB;", dict(many))
    print("feasts only:", ", ".join(left))
    print("on no map:", sum(lost.values()), lost.most_common(5))


if __name__ == "__main__":
    main()
