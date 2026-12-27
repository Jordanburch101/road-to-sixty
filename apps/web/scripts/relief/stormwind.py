"""Stormwind finished: its keep, and the roofs of its houses.

The keep. Forever's keep has its rooms and no outside: the game shows a rough shell over them, a placeholder since
classic, as nobody can go there. Mists' keep is finished, but its rooms lie elsewhere (its throne room a hundred yards further back and
higher, its garden and library each by another way), so it can't just be put in its place. Here it is taken apart, and its towers, houses,
roofs and walls are stood over Forever's own rooms, which stay as they are: PIECES says which piece, from where, to where. The rough shell
gave the plan: its twin round towers, the great one by the throne.

Mists built only what is seen from its streets. Pieces are cut along planes, never by whole faces (which leaves splinters); one with a
good half is that half twice; and behind arches, under roofs and between the pieces stand plain walls of our own in Mists' stone (BODIES,
RAMPART), so that nothing is open from any side. To look at it from all round, with what is open in red, turn the model about in Blender
with backfaces shown.

The houses. The game's streets show a house's front, and its back slope, its chimney's top or the inside of a gatehouse was left open. Mists
made the city whole, to be flown over, and most of its houses stand where Forever's do, to the yard: its districts' outsides are laid over
Forever's (DISTRICTS, less what Mists changed: the canals' banks, the burnt park), a little nearer the map's eye, which moves
nothing in the picture but settles which of two like roofs is seen. Forever's own houses, streets and rooms stay under them.
The Park is burnt in Mists, so Forever's houses there are finished from themselves (park): their fronts and slopes are stood behind them once
more, turned about their ridges; a hipped roof's missing side is hung between the edges that wait for it; and the rooms that stick out behind
get a low roof each.

It is all written into the city's own model, the keep in the shell's place, as groups named castle_... and roofs_...: so whatever draws
Stormwind draws it, and opened.py lifts the castle off the rooms ("lifts") and opens the roofs as it does the houses' own ("shells"). The model as the game has it is kept beside it (.own.obj, .own.mtl) and read each time.

Usage: blender -b -P stormwind.py -- <the city's OBJ> <Mists' sw_keep OBJ>     (both from wow.export; Mists' districts beside its keep, in an
export folder of its own, as the two games' files share names). Everything is in the models' own yards: x and y on the plan, z up."""
import json, math, os, re, shutil, sys
import bmesh, bpy
import numpy as np
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sections

SHELL = r"^mountains"
# Forever's garden has walls and a roof of its own over the arches, unfinished from outside: gone above this height, over the opened rooms' cut
GARDEN, GARDEN_TOP = r"^cloisterinner", 34.0
G = -34.0                                      # from Mists' floors to Forever's
FOOT = 6.0                                     # how far down walls go: well under the ground, which lies at 18
ROOF, BLOCKS, WALK = "mat_mm_strmwnd_roof_02", "mat_mm_strmwnd_wall_05", "mat_mm_strmwnd_int_floor_02"
GRAIN = {BLOCKS: (.0603, .0792), WALK: (.08, .08), "mat_21138_8180093": (.0837, .0837)}      # how often each stone repeats, along a wall and up it, as on Mists' own


def box(x0, x1, y0, y1):
    return [(-1, 0, -x0), (1, 0, x1), (0, -1, -y0), (0, 1, y1)]


def round_(x, y, r, n=16):
    """Planes round a tower: what stands on its wall goes."""
    return [(math.cos(a), math.sin(a), math.cos(a) * x + math.sin(a) * y + r) for a in np.arange(n) * 2 * math.pi / n]


# A piece: name, groups, the planes it is cut by (x, y, how far: what lies past one goes), the point it is held by, where that goes, and
#   turn (degrees), scale, mirror (east for west), double (its half, and that mirrored: it is held on the line between), only / but (words in
#   its materials' names), top (its highest point's height), over (cut off below)
TOWER = [(1, 0, -322)] + round_(-322, 486, 29)                               # Mists' great round tower, 52 yards across, as Forever's west and east room are
HOUSE = box(-197.6, -165, 540, 612)                                            # and its timbered house, 41 yards deep as the other rooms
SMALL = [(1, 0, -233)] + round_(-233, 331.5, 15)                                           # a tower of its gate
PIECES = [
    # the garden's roof, twice, as Mists' own lacks the corner where its throne stands; and the arcade round it: two sides, turned for the other two
    ("garden", ["cloisterinner"], box(-366.5, -291.5, 532, 621), (-322.5, 576.5, 0), (-368, 385, G + 1), dict(only=["roof"])),
    ("garden", ["cloisterinner"], box(-366.5, -291.5, 532, 621), (-322.5, 576.5, 0), (-368, 385, G + .95), dict(only=["roof"], turn=180)),
    ("arcade", ["westwall"], box(-377, -322.5, 527, 620.5), (-322.5, 576.5, 0), (-368, 385, G + 1), dict(over=8)),
    ("arcade", ["westwall"], box(-377, -322.5, 527, 620.5), (-322.5, 576.5, 0), (-368, 385, G + 1), dict(turn=180, over=8)),
    # the library: a tower with a cone beside it, two small ones at its back
    ("library", ["fronttower"], None, (-162, 327, 78), (-400, 462, 10), {}),
    ("library", ["frontwalls"], SMALL, (-233, 331.5, 0), (-389, 493, 0), dict(top=60, scale=.85, double=True)),
    ("library", ["frontwalls"], SMALL, (-233, 331.5, 0), (-347, 493, 0), dict(top=60, scale=.85, double=True)),
    # the great tower, over the throne: its half without the turret that hung over Mists' roofs
    ("great", ["bigtower"], [(-1, 0, 253)], (-253, 580, 0), (-257, 472, G), dict(double=True)),
    # the hall's walls, with their walk, east and west; and its front, the lion between two turrets
    ("hall", ["castle", "backofkeep"], box(-236, -221, 489, 543), (-254, 487, 0), (-255, 333, G), dict(but=["roof"])),
    ("hall", ["castle", "backofkeep"], box(-236, -221, 489, 543), (-254, 487, 0), (-255, 387, G), dict(but=["roof"])),
    ("hall", ["castle", "backofkeep"], box(-236, -221, 489, 543), (-262, 487, 0), (-263, 333, G), dict(but=["roof"], mirror=True)),
    ("hall", ["castle", "backofkeep"], box(-236, -221, 489, 543), (-262, 487, 0), (-263, 387, G), dict(but=["roof"], mirror=True)),
    ("front", ["castle"], box(-291, -254.8, 458, 489), (-254.8, 487, 0), (-255.8, 332, G), dict(over=44, double=True, but=["roof_02"])),
    ("front", ["castle"], round_(-278.5, 470.5, 11), (-254.8, 487, 0), (-255.8, 332, G), dict(double=True, only=["roof_02"])),      # (the turrets' cones, without the edge of Mists' hall roof)
    # two round towers, over the west and the east room
    ("west", ["castle"], TOWER, (-322, 486, 0), (-313, 422, G - 3), dict(but=["roof"], double=True)),
    ("east", ["castle"], TOWER, (-322, 486, 0), (-201, 422, G - 3), dict(but=["roof"], double=True)),
    # the square keep, over the petitioners
    ("square", ["sidekeep", "fronttower"], None, (-162, 325, 0), (-190, 368, -20), {}),
    # timbered houses, over the war room and the gallery
    ("war", ["castle", "backofkeep"], HOUSE, (-197.6, 575.5, 0), (-255, 536, G + 2), dict(double=True)),
    ("gallery", ["castle", "backofkeep"], HOUSE, (-197.6, 575.5, 0), (-455, 385, G + 3), dict(double=True, turn=90)),
]
# The city wall's towers, open rings or bare stumps in the game, as they are seen from one side only: a finished one round each (near where, and
# how high over the ring's own top, and its size)
RINGS = [(-479, 334, 5, .84), (-404, 334, 5, .84), (-541, 330, 5, .84), (-216, 315, 3, .9), (-302, 315, 3, .9),
         (-538, 225, 4, .84), (55, 328, 4, .84), (52, 201, 4, .84)]
BARE = [(-43, 192)]                            # and one that a tower of Mists' takes the place of
TOPS = [(-34, 39, 21), (-34, -38, 21)]        # and the two at the front gate, whose floors stand up through Mists' (near where, how wide)
RING_WIDE = 26.0
# Mists' districts, and which of their groups' names to leave out: the streets and the canals' banks, which are Forever's own; what Mists built or
# changed; what we have finished in our own way (the keep's side of the Dwarven District); and a tower by the Park where Forever has its own
STREET = r"canal(again|west|bridge|corner|straight|wall|$)|sidewalk|docks|solocanal|shortcanals|magiccanal|bridge$|crates|flotsom|^stairs|square|floatingbug"
DISTRICTS = dict(tradedistrict=STREET + r"|city_outside|frontentrance|griffon|newtunnel|ahexterior", oldtown=STREET + r"|sewer|unfinished",
                 dwarvendistrict=STREET + r"|longwall|keepwalls|^bank$|^straight|gnome|subway|vault", magicdistrict=STREET + r"|jail|crypt|throne|nwtowersection",
                 cathedraldistrict=STREET + r"|crypt|stepsto|stragglers", harbordistrict=r"^(?!lightbuildings|buildingsgroup|keep|talltower|wall)", worgendistrict=r"^(?!gatehouse)")
TILT, TURNED, NEARER = 35.0, 128.5, 1.2         # the map's eye: how far from straight down, how the city is turned under it; and how far towards it the roofs are moved
CAPS = [(-548, -243, 76), (-384, -171, 33), (-470.2, -46.4, 33.6)]      # roofs with a square hole at the top that Mists has nothing for
# Troughs between a roof's slopes and the ridge that stands in them, open in both games: a lid of the roof's tiles (x, x, y, y, how high, which)
LIDS = [(-74, -61, 198.5, 203.2, 30.1, "wroof"), (-390.6, -374, 219.5, 228.6, 28.2, "droof"), (-384.3, -375.3, 202.6, 219.6, 30.4, "droof")]
# The Park, which Mists burnt: Forever's houses there have a front and one slope. Hipped roofs with a side missing, by the two corners of its eaves:
HIPS = [((-378.9, -192.7), (-378.9, -210.2)), ((-372.7, -206.4), (-368.7, -226)), ((-419.5, -171.1), (-441.1, -178)), ((-380.1, -204.5), (-376.3, -219.4)),
        ((-436.7, -184.1), (-456.1, -184.1)), ((-424, -313), (-417, -329)), ((-483, -231), (-474, -220.5)), ((-535, -392), (-522, -398))]
# and its rings of houses, whose fronts are stood behind them once more, turned about their ridges: group, the ring's middle, from which angle to which, whether the ridge is
# the ring's outer line (1) or its inner (-1), and about how far out it lies, and how deep the houses are; only those with their backs to the map's eye
ARCS = [("nightelf02", (-490, -335), -145, 47, 1, 72, 20), ("nightelf01", (-393, -317), 76, 143, -1, 60, 11.5)]
FRONTS = r"8180(077|078|093|094|104|116|117|118|119|120)$|mwindows"
# the rooms that stick out behind them, open boxes from outside, each to have a low roof of its own: group, what of it is under the roof (above this),
# and the tiles
PURPLE, RED, BROWN = "mat_21138_8180093", "mat_mm_strmwnd_wroof_01", "mat_mm_strmwnd_droof_01"
ROOMS = [("shopd26", 0, PURPLE), ("shopd27", -9, PURPLE), ("shopc52", 0, PURPLE), ("commonroom07", 2, PURPLE), ("commonroom05", 13, PURPLE), ("netavern01", 3, PURPLE),
         ("commonroom03", 5, RED), ("commonroom06", 4, BROWN)]
# plain stone where those houses and the Park's south gate have nothing: middle, half its size, from how low to how high
FILL = [((-381, -207, 10, 17), -8, 26), ((-371, -196, 9, 8), -8, 17), ((-429, -184, 9, 6), -8, 27), ((-386, -257, 5, 7), -8, 27), ((-446.5, -173, 8.5, 10), -8, 19.5), ((-381.5, -238, 11, 12.4), 17, 21.4)]
# the fort's gate towers, half ones and torn at the top as seen from their yards only: whole ones round them (middle, how wide, how high)
TURRETS = [(-59.5, 243.5), (-35.5, 222), (-35, 247), (-31, 267.5), (-14.5, 248), (-14.5, 219)]
TURRET, TURRET_HIGH = 5.2, 15.5
# a row by the Stockade with two loose strips of roof: one ridged roof over both (as BODIES)
ROW = ((-490.5, -159.5), (-463.6, -166.8), 7.4, 12.5, 20.5)
# (not the Dwarven bank, under the keep's lawn: it would be a hole in the grass. The inns half in the hill have pits of their own, taverns.py's)
# For the opened city: the rooms whose houses are sliced, the pieces that hold the houses' walls and roofs, and the keep's rooms and how high it is cut
# (all as opened.py had them)
OPENED = r"^(shopa0[45]|shopb(01|18|2[4679]|3[234])|shopc(2[4-9]|3[0124679]|4[06-9]|5[12])|shopd(01|1[6-9]|2[2-7])|shopdhalf14|shope01|wineshop01|orphanage|interior(01)?|banklobby|bigjailroom01|mageinterior04|auctionhouse|wartavern|commonroom0[36]|netavern01|pvp)$"
SHELLS = r"^(alwaysdrawcanal|room0[12]|warrior_yard|magetowerfacade|outside\w*|canals|canals_cs1|bazaar01|warrior01|city_outside|dwarf01|dwarfroof|holy01|nightelf0\d|magic\d+|garrisonyard|thief01|treefacades\d+|shopb(room|stairs|upstairs|half)\d+|bnkentrance\d+|taventrance\d+)$"
# Two more Cathedrals that stand over the real one's front and its fountain: the game shows them only from other quarters, from far off
DECOYS = ("bazaarfacade03", "cathy_facade01")
MINSTER = ((-540, -386), (-38, 46), 5.7)          # and the real one, whose back was never finished: Mists' stands there, over the game's own rooms, floors and steps (from, to; above)
FELLED = [(-475.9, -353.7)]          # a tree of the game's over the Park's moonwell, left out so that the pool is seen (Jordan's note: only this one)
TILED = ("garrisonyard", "mat_farm_8180080")          # a blue roof among Old Town's, on the back of its fort: in its red tiles (Jordan's note)
CATHEDRAL = {"cathnave": r"^cathstart", "cathporch": r"^cath0[1-7]", "cathwings": r"^cath(side0[12]|p|stairs)"}          # its nave and its wings, each a box of its own (sections.py's LEVEL)
KEEP_ROOMS, KEEP_CUT, KEEP_FRONT, FRONT, YARD_OPEN = r"(^|_)(keep|smallhall|bighall|throneroom|outercloister|cloisterinner)", 28.0, 20.0, (-329.5, 300, -150, 393.5), (-388.4, 364.6, -347.6, 405.4)
HARBOUR = [(-778, -714, -14, 36, -60), (-830, -784, 17, 190, -60), (-712, -680, -48, -17, 6)]        # (from, to, x and y; above)
# Walls the game has a foot or two thick, or none of, between towers: the harbour's from Mists laid there, a wide one with a walk of boards
# (from, to, how high the boards lie). Round the Park, and at the Dwarven District's back
WALKS = [((-581.5, -219), (-581.5, -269), 28.5), ((-581.5, -287), (-581.5, -319), 28.5), ((-588, -360), (-566, -396), 28.5), ((-555, -411), (-541, -432), 28.5), ((-503, -443), (-428, -436.5), 28.5),
         ((-536.7, 276), (-536.7, 297), 14), ((-524, 331), (-494, 334), 14), ((-462, 334), (-421, 334), 14),
         ((-386, 336), (-354.5, 329), 14), ((-329.5, 323.5), (-318, 321), 14)]          # (the last two under the keep, up to the inn on both its sides: Jordan's note)
WALK_FROM, WALK_LONG, WALK_WIDE = "harbordistrict", (-45.0, 45.0), .8            # the straight part of it, and how much narrower
THROUGH = [(-170, -141, 316, 336, 20.8, 4.5), (-359, -326, 316, 340, 17.5, 3)]          # a wall that ran on through a house and out of its roof (Jordan's note): the house, how low the wall ends in it, and how far in
CUT_STONE = "dungeons/textures/walls/mm_strmwnd_wall_05.png"          # what the cuts are filled with
# The fort over the Stockade, whose middle neither game closed, and its twin with the clock, which Mists finished: the twin's middle stands on both.
# (the twin's middle, how far from it the Stockade's is, how far out it reaches, along and across together, and from how high)
TWIN = ((-261.53, 123.42), (-42.06, -258.95), 24.8, 19.7)
BARREL, BOARDS = r"mat_mm_cask_side_01_storm", "mat_mm_strmwnd_int_floor_01"
GAPS = [(-318, 340, -289, 376), (-238, 376, -221, 396), (-238, 336, -221, 362)]          # between the keep's front halls
CORNER = ((-438, -280, 4, 4), 10, 33.5)        # the dark corner between the two rings' roofs, in their tiles
TEETH = [(-250.3, -246.5), (-242, -238), (-233.5, -229.4)]      # (and its battlements, a side of each missing: from where to where)
# Roofs of our own in Mists' tiles, on walls of our own in its stone: name, from, to, how far the roof reaches either way, how high its eaves and its
# ridge lie, how far the walls stand back under it, how high its edge is, how often its tiles repeat along it, and how many there are up it
BODIES = [
    ("hall", (-264, 336.5), (-264, 452), 28.9, 59.4, 72.4, 2.5, 2.6, .0453, 2.0),
    ("library", (-368, 446), (-368, 496), 24.0, 45.0, 58.5, 2.5, 2.0, .0570, 1.7),
    ("way", (-368, 418), (-368, 450), 12.0, 37.0, 43.8, 2.0, 1.2, .0787, 1.04),       # garden to library
    ("way", (-334, 385), (-288, 385), 11.0, 36.5, 43.2, 2.0, 1.2, .0787, 1.04),       # garden to hall
    ("way", (-436, 385), (-398, 385), 11.0, 37.0, 43.6, 2.0, 1.2, .0787, 1.04),       # gallery to garden
    ("way", (-240, 369), (-205, 369), 10.0, 31.5, 37.5, 2.0, 1.2, .0787, 1.04),       # hall to petitioners
]
# Plain walls behind the pieces' arches, and under what Mists stood on its rock: a plan (its corners), from how low to how high, the stone
RECT = lambda x, y, w, d: [(x - w, y - d), (x + w, y - d), (x + w, y + d), (x - w, y + d)]
DRUM = lambda x, y, r, n=24: [(x + r * math.cos(a), y + r * math.sin(a)) for a in (np.arange(n) + .5) * 2 * math.pi / n]
# Elsewhere, plain stone with a floor on top (a plan, from how low to how high): the hollow towers of the Stockade and the harbour's wall; the
# rooms by the Cathedral's choir, as chapels; and the gate rooms of Old Town's fort, whose yards lie open
TOPS_OF = [*[(RECT(x, y, 4.8, 4.8), 15, 21.9) for x in (-388.5, -347.5) for y in (364, 405.5)], (RECT(-330, 385, 1.8, 8), 14, 19.8), (RECT(-368, 346, 22, 1.2), 14, 19.8),         # (holes in the keep's floors: its garden's corners, and by two of its doors)
           (RECT(-548, -104.5, 6, 6), 30, 48), (RECT(-548, -155.7, 6, 6), 30, 48), (RECT(-495, -104.7, 6, 6), 30, 48), (RECT(-494.7, -155.5, 6, 6), 30, 48),
           (DRUM(-541, -213, 11.5), 5, 27.3), (DRUM(-577, -209, 11.5), -14, 33), (DRUM(-575, -278, 12.5), -14, 38), (DRUM(-555, -399.5, 12.5), -14, 38),        # (the two turrets round the Park hung in the air)
           (RECT(-490, -33, 14.5, 20.5), -6, 15.8), (RECT(-490, 49, 14.5, 20.5), -6, 15.8), (RECT(-508.5, -22.5, 5, 10), -6, 17.4), (RECT(-508.5, 38.5, 5, 10), -6, 17.4),
           (RECT(-517, -20.5, 4.6, 8), -6, 10.4), (RECT(-517, 36.5, 4.6, 8), -6, 10.4), (RECT(-46, 255.5, 12.6, 7), 0, 6.6), (RECT(-25.5, 234, 8, 12.6), 0, 6.6),]
# and the backs of the fort's two buildings: along these, their outsides to the right, from how low to how high
BACKS = [([(19.1, 203.3), (40, 219), (47.2, 228)], -10, 26), ([(47.2, 228), (48.6, 231), (48.4, 236.4), (39.2, 249.4), (25.5, 262)], -10, 22), ([(-25.8, 262), (-23.6, 326.7), (-35.4, 346.6)], -12, 9.9)]
CORES = [
    ("garden", RECT(-368, 385, 40.5, 40.5), FOOT, 36.0, BLOCKS), ("war", RECT(-255, 536, 20.7, 27.4), FOOT, 33.0, BLOCKS), ("gallery", RECT(-455, 385, 27.4, 20.7), FOOT, 34.0, BLOCKS),
    ("great", DRUM(-257, 472, 34.8), FOOT, 36.0, BLOCKS), ("great", DRUM(-257, 472, 36.8), FOOT, 24.0, BLOCKS), ("great", DRUM(-257, 472, 33.4), 34.0, 72.0, BLOCKS),
    ("hall", RECT(-284, 443, 12, 13), FOOT, 43.0, BLOCKS), ("hall", RECT(-229, 443, 12, 13), FOOT, 43.0, BLOCKS),       # the passages by the throne
    ("west", RECT(-302, 422, 27.5, 27.5), FOOT, 41.0, BLOCKS), ("east", RECT(-208.5, 422, 27.5, 27.5), FOOT, 41.0, BLOCKS),       # the round towers' square feet
    ("front", RECT(-255.5, 332.5, 38, 3), FOOT, 67.0, BLOCKS),
]
INNER = RECT(-368, 385, 20.4, 20.4)            # the wall over the garden's arches, seen from within
# The city's back wall, where the lawn behind it (unfinished.py's) ends: along these, thick, from how low to how high
RAMPART, THICK, DEEP, HIGH = [[(-198, 321), (-150, 326), (-98, 338), (-74, 352)], [(-54, 196.5), (36, 199)], [(56.5, 221), (56.5, 308)]], 5.0, -48.0, 23.0


def load(path):
    """An OBJ's pieces, a mesh to each group and material, in the models' own yards."""
    had = set(bpy.data.objects)
    # (with forward slashes Blender loses a texture's path that climbs out of the folder)
    bpy.ops.wm.obj_import(filepath=path.replace("/", os.sep), forward_axis="NEGATIVE_Z", up_axis="Y", use_split_groups=True, use_split_objects=False)
    new = [o for o in bpy.data.objects if o not in had]
    for o in new:
        o.data.transform(o.matrix_world); o.matrix_world = Matrix()
    return new


def piece(kit, name, groups, planes, held, to, turn=0, scale=1.0, mirror=False, double=False, only=(), but=(), top=None, over=None):
    """A piece cut out and moved to where it goes: a mesh for each of its materials."""
    made = []
    for flip in ((False, True) if double else (mirror,)):
        M = (Matrix.Translation(Vector(to)) @ Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Diagonal((-scale if flip else scale, scale, scale, 1))
             @ Matrix.Translation(-Vector(held)))
        for o in kit:
            if not any(re.match(re.escape(g) + r"\d*(\.\d+)?$", o.name.lower()) for g in groups):
                continue
            mat = o.active_material.name.lower()
            if only and not any(w in mat for w in only) or any(w in mat for w in but):
                continue
            bm = bmesh.new(); bm.from_mesh(o.data)
            for a, b, c in planes or []:
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(a * c, b * c, 0), plane_no=(a, b, 0), clear_outer=True)
            if over is not None:
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, over), plane_no=(0, 0, 1), clear_inner=True)
            if not bm.faces:
                bm.free(); continue
            bm.transform(M)
            if flip:
                bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
            me = bpy.data.meshes.new("castle_" + name); bm.to_mesh(me); bm.free()
            me.materials.append(o.active_material); made.append(me)
    if top is not None and made:
        up = top - max(v.co.z for me in made for v in me.vertices)
        for me in made: me.transform(Matrix.Translation((0, 0, up)))
    return made


def mesh(name, faces, mat):
    """Faces, each its corners and their places in the picture."""
    me = bpy.data.meshes.new("castle_" + name); v = [p for f, _ in faces for p in f]; k = 0; idx = []
    for f, _ in faces: idx.append(list(range(k, k + len(f)))); k += len(f)
    me.from_pydata(v, [], idx); me.uv_layers.new().data.foreach_set("uv", np.array([t for _, uv in faces for t in uv], np.float32).reshape(-1))
    me.materials.append(bpy.data.materials[mat])
    return me


def upright(a, b, low, high, mat, start=0.0):
    """A wall's face from a to b, looking to its right, in squares of a dozen yards; high may differ at the ends."""
    u, w = GRAIN[mat]; (h0, h1) = high if isinstance(high, tuple) else (high, high); long = math.dist(a, b); n = max(1, round(long / 12)); out = []
    for i in range(n):
        s, t = i / n, (i + 1) / n; p, q = ((a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k) for k in (s, t)); zp, zq = h0 + (h1 - h0) * s, h0 + (h1 - h0) * t
        out.append(([(*p, low), (*q, low), (*q, zq), (*p, zp)], [((start + long * s) * u, low * w), ((start + long * t) * u, low * w), ((start + long * t) * u, zq * w), ((start + long * s) * u, zp * w)]))
    return out


def core(name, plan, low, high, mat, inside=False, lid=True):
    """Plain walls round a plan, their faces out (or in), and a floor on top of those that are solid."""
    faces, along = [], 0.0; ring = plan[::-1] if inside else plan
    for a, b in zip(ring, ring[1:] + ring[:1]): faces += upright(a, b, low, high, mat, along); along += math.dist(a, b)
    if lid and not inside: u = GRAIN[mat][0]; faces.append(([(x, y, high) for x, y in plan], [(x * u, y * u) for x, y in plan]))
    return [mesh(name, faces, mat)]


def body(name, a, b, half, eave, ridge, back, edge, along, up, tile=None, footing=True):
    """A ridged roof from a to b, its tiles laid as Mists lays them, on walls with a gable at each end."""
    a, b = Vector(a), Vector(b); d = (b - a).normalized(); s = Vector((d.y, -d.x)); long = (b - a).length; n = max(1, round(long / 12))
    row = [(-half, eave - edge, -.145 * edge * along / .0453 / 1.3), (-half, eave, 0.0), (0, ridge, up), (half, eave, 0.0), (half, eave - edge, -.145 * edge * along / .0453 / 1.3)]
    tiles = []
    for i in range(n):
        l0, l1 = long * i / n, long * (i + 1) / n; p, q = a + d * l0, a + d * l1
        for (x0, z0, v0), (x1, z1, v1) in zip(row, row[1:]):
            tiles.append(([(*(p + s * x1), z1), (*(q + s * x1), z1), (*(q + s * x0), z0), (*(p + s * x0), z0)], [(l0 * along, v1), (l1 * along, v1), (l1 * along, v0), (l0 * along, v0)]))
    # (the walls stop a little under the tiles; the gables follow them)
    w = half - back; h = lambda x: eave + (ridge - eave) * (1 - abs(x) / half) - .4; p, q = a + d * min(1.2, long / 9), b - d * min(1.2, long / 9)
    at = lambda e, x: tuple(e + s * x); walls = upright(at(p, w), at(q, w), FOOT, h(w), BLOCKS) + upright(at(q, -w), at(p, -w), FOOT, h(w), BLOCKS)
    for e, k in ((p, 1), (q, -1)):
        for x0, x1 in ((-w * k, 0), (0, w * k)): walls += upright(at(e, x0), at(e, x1), FOOT, (h(x0), h(x1)), BLOCKS, x0)
    # a footing of big blocks, standing out a little
    f = w + 1.0; foot = [at(a, f), at(b, f), at(b, -f), at(a, -f)]
    return [mesh(name, tiles, tile or ROOF), mesh(name, walls, BLOCKS)] + (core(name, foot, FOOT, 23.5, BLOCKS) if footing else [])


def turret(x, y):
    """A small eight-sided tower with battlements."""
    out = core("wall", DRUM(x, y, TURRET, 8), -8, TURRET_HIGH, BLOCKS, lid=False) + core("wall", DRUM(x, y, TURRET + .7, 8), TURRET_HIGH - 2.2, TURRET_HIGH, BLOCKS)
    for a in np.arange(8) * math.pi / 4:
        c, t = Vector((x + math.cos(a) * (TURRET - .1), y + math.sin(a) * (TURRET - .1))), Vector((-math.sin(a), math.cos(a))); o = Vector((math.cos(a), math.sin(a)))
        out += core("wall", [tuple(c + o * i * .6 + t * j * 1.0) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))], TURRET_HIGH - .3, TURRET_HIGH + 2.2, BLOCKS)
    return out


def rampart(line):
    """The city's back wall along a line: thick, a walk of stone on top, battlements on both sides."""
    P = [Vector(p) for p in line]; side = []
    for i, p in enumerate(P):
        d = ((P[i] - P[i - 1]).normalized() if i else Vector((0, 0))) + ((P[i + 1] - P[i]).normalized() if i + 1 < len(P) else Vector((0, 0))); d.normalize(); side.append(Vector((d.y, -d.x)))
    right, left = [tuple(p + s * THICK / 2) for p, s in zip(P, side)], [tuple(p - s * THICK / 2) for p, s in zip(P, side)]; faces, walk, teeth = [], [], []; u = GRAIN[WALK][0]
    for i in range(len(P) - 1):
        faces += upright(right[i], right[i + 1], DEEP, HIGH, BLOCKS) + upright(left[i + 1], left[i], DEEP, HIGH, BLOCKS)
        q = [right[i], right[i + 1], left[i + 1], left[i]]; walk.append(([(*c, HIGH) for c in q], [(c[0] * u, c[1] * u) for c in q]))
        d = P[i + 1] - P[i]; long = d.length; d.normalize(); s = Vector((d.y, -d.x)); n = int(long // 4.6)
        for e in (1, -1):
            for k in range(n):
                m = P[i] + d * ((k + .5) * long / n) + s * e * (THICK / 2 - .3); c = [tuple(m + d * x + s * y) for x, y in ((-1.45, -.75), (1.45, -.75), (1.45, .75), (-1.45, .75))]
                teeth += core("wall", c if (Vector(c[1]) - Vector(c[0])).cross(Vector(c[2]) - Vector(c[1])) > 0 else c[::-1], HIGH - .6, HIGH + 3.0, BLOCKS)
    return [mesh("wall", faces, BLOCKS), mesh("wall", walk, WALK)] + teeth


def ring(city, x, y):
    """One of the city wall's own towers: its middle, by the stones of its crown, and how high it stands."""
    at = [v.co for o in city if re.match(r"dwarf|warrior|canals", o.name.lower()) for v in o.data.vertices if math.hypot(v.co.x - x, v.co.y - y) < RING_WIDE and v.co.z > 18]
    top = max(p.z for p in at); c = np.array([(p.x, p.y) for p in at if p.z > top - 7])
    (a, b, _), *_ = np.linalg.lstsq(np.c_[2 * c, np.ones(len(c))], (c ** 2).sum(1), rcond=None)
    return float(a), float(b), top


PAVED = r"side?walk|sidwalk|street|cobble|stonestairs"          # what Mists' streets are laid with
LOW = 2.6                   # how far over a street what stands on it reaches: kerbs, steps, crates


def ways(obj):
    """Where a player can walk in the game's own city (walkable.py's walk): each half yard's floors."""
    path = obj[:-4] + ".walked.npy"; at = {}
    if not os.path.exists(path): print("finished: no walk of the city yet: run walkable.py, then this again"); return at
    for x, y, z in np.load(path)[:, :3].tolist(): at.setdefault((math.floor(x * 2), math.floor(y * 2)), []).append(z)
    return at


def cleared(me, floors):
    """A piece of Mists' without its streets, and without its floors, and what stands low on them, where one walks: those are the game's own there, and
    Mists' lay a yard over them."""
    paved = re.search(PAVED, me.materials[0].name if me.materials else "", re.I); bm = bmesh.new(); bm.from_mesh(me); off = []
    for f in bm.faces:
        if paved: off.append(f); continue
        c = f.calc_center_median(); top = max(v.co.z for v in f.verts); flat = f.normal.z > .64
        for p in [c, *(c.lerp(v.co, .6) for v in f.verts)]:
            if any(-.2 < p.z - z and (top - z < LOW or flat and p.z - z < LOW) for z in floors.get((math.floor(p.x * 2), math.floor(p.y * 2)), ())): off.append(f); break
    bmesh.ops.delete(bm, geom=off, context="FACES"); bm.to_mesh(me); bm.free(); return len(off)


def atop(points, twin=False, more=0):
    """Whether all of a face is in the middle of the Stockade's fort (or of its twin's), over the walk round it."""
    (x, y), (dx, dy), far, high = TWIN; x, y = (x, y) if twin else (x + dx, y + dy)
    return max(p[2] for p in points) > high + .3 and all(abs(p[0] - x) + abs(p[1] - y) < far + more for p in points)


def twinned(meshes):
    """The Stockade's fort given its twin's finished middle, in place of its own."""
    out = []; n = 0
    for me in meshes:
        for twin in (True, False):
            in_ = [atop([me.vertices[i].co for i in p.vertices], twin, 4) for p in me.polygons]
            if not any(in_): continue
            bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[bm.faces[i] for i, q in enumerate(in_) if q != twin], context="FACES")
            if twin: new = bpy.data.meshes.new("roofs_twin"); [new.materials.append(m) for m in me.materials]; bm.to_mesh(new); new.transform(Matrix.Translation((*TWIN[1], 0))); out.append(new); n += len(new.polygons)
            else: bm.to_mesh(me)
            bm.free()
    print("finished: the Stockade's fort, with", n, "faces of its twin's"); return [m for m in meshes if len(m.polygons)] + out


def houses(folder, floors):
    """The outsides of Mists' districts, all but what is left out, in place."""
    out = []; t, a = math.radians(TILT), math.radians(180 - TURNED); eye = Matrix.Rotation(a, 3, "Z") @ Vector((0, -math.sin(t), math.cos(t))); off = 0
    for d, leave in DISTRICTS.items():
        path = os.path.join(folder, f"sw_{d}_set0"); gs = json.load(open(path + ".json", encoding="utf-8"))["groups"]
        within = {g["groupName"].lower() for g in gs if g["flags"] & 0x2000}; names = sorted({g["groupName"].lower() for g in gs}, key=len, reverse=True)
        for o in load(path + ".obj"):
            g = next((n for n in names if o.name.lower().startswith(n)), o.name.lower())
            if g in within or re.search(leave, g) or not len(o.data.polygons): continue
            me = o.data; me.transform(Matrix.Translation(eye * NEARER)); me.name = "roofs_" + ("cathedral" if g.startswith("cathedralproper") else d); off += cleared(me, floors)
            if len(me.polygons): out.append(me)
    print("finished: Mists' streets left out,", off, "faces"); return twinned(out)


def cap(city, x, y, z):
    """A roof's square hole closed with a low hipped top, of the roof's own tiles."""
    for o in city:
        if not any((v.co - Vector((x, y, z))).length < 14 for v in o.data.vertices): continue
        bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.02); edge = [e for e in bm.edges if len(e.link_faces) == 1 and all((v.co - Vector((x, y, z))).length < 14 and abs(v.co.z - z) < 1.5 for v in e.verts)]
        P = list({tuple(v.co) for e in edge for v in e.verts}); mat = o.active_material; bm.free()
        if len(P) < 4: continue
        P = [max(P, key=lambda p: p[0] * i + p[1] * j) for i, j in ((1, 1), (-1, 1), (-1, -1), (1, -1))]      # (its corners: some have a point on a side)
        if len(set(P)) != 4: continue
        c = sum((Vector(p) for p in P), Vector()) / 4; P = [Vector(p) for p in sorted(P, key=lambda p: math.atan2(p[1] - c.y, p[0] - c.x))]
        if (P[1] - P[0]).length < (P[2] - P[1]).length: P = P[1:] + P[:1]                # (its first side a long one)
        long, short = (P[1] - P[0]).length, (P[2] - P[1]).length; d = (P[1] - P[0]).normalized() * (long - short) / 2; up = Vector((0, 0, short * .32)); a, b = c - d + up, c + d + up; u = .0837
        faces = [[P[0], P[1], b, a], [P[1], P[2], b], [P[2], P[3], a, b], [P[3], P[0], a]]
        def flat(f):
            s_ = (f[1] - f[0]).normalized(); n = s_.cross(f[-1] - f[0]).normalized(); w = n.cross(s_); return [((p - f[0]).dot(s_) * u, (p - f[0]).dot(w) * u) for p in f]
        me = mesh("wall", [([tuple(p) for p in f], flat(f)) for f in faces], mat.name); print("a roof closed at", x, y); return [me]
    print("no hole found at", x, y); return []


def hip(city, a, b):
    """A hipped roof's missing side, hung between the two edges that wait for it, in the roof's own tiles."""
    for o in city:
        if not re.search(r"81800(92|94)$", o.active_material.name): continue
        bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.03); on = {}
        for e in bm.edges:
            if len(e.link_faces) == 1:
                for v in e.verts: on.setdefault(v, []).append(e.other_vert(v))
        near = lambda p: min(on, key=lambda v: math.hypot(v.co.x - p[0], v.co.y - p[1]), default=None); A, B = near(a), near(b); ways = []
        if A and all(math.hypot(v.co.x - p[0], v.co.y - p[1]) < 2.5 for v, p in ((A, a), (B, b))):
            for first in on[A]:                    # (round the roof's edge both ways: the one over the top is wanted)
                way = [A, first]
                while way[-1] is not B:
                    n = next((v for v in on[way[-1]] if v not in way), None)
                    if n is None: break
                    way.append(n)
                if way[-1] is B: ways.append([v.co.copy() for v in way])
        bm.free()
        if not ways: continue
        way = max(ways, key=lambda w: sum(p.z for p in w) / len(w)); k = max(range(1, len(way)), key=lambda i: way[i].z + way[i - 1].z)
        def even(P, n=9):
            t = np.r_[0, np.cumsum([(q - p).length for p, q in zip(P, P[1:])])]; return [Vector([np.interp(s, t, [p[i] for p in P]) for i in range(3)]) for s in np.linspace(0, t[-1], n)], t[-1]
        (L, long), (R, _) = even(way[:k]), even(way[k:][::-1]); u = .0837; faces = []; m = (L[0] + R[0]) / 2; d = (R[0] - L[0]).normalized()
        for i in range(8):
            q = [L[i], R[i], R[i + 1], L[i + 1]]; v0, v1 = long * i / 8 * u, long * (i + 1) / 8 * u; w = [((p - m).dot(d) * u, v) for p, v in zip(q, (v0, v0, v1, v1))]
            faces.append(([tuple(p) for p in q], w) if (q[1] - q[0]).cross(q[3] - q[0]).z > 0 else ([tuple(p) for p in q[::-1]], w[::-1]))
        print("a roof's side hung at", *a, "in", len(way), "steps"); return [mesh("wall", faces, o.active_material.name)]
    print("no roof's edge found at", *a); return []


def backs(city, hung, group, mid, low, high, side, about, deep):
    """A ring of houses' fronts and slopes stood behind them once more, turned about the line of their ridges."""
    ring = [(o.data, o.active_material) for o in city if o.name.lower().startswith(group)]; to = lambda p: (math.hypot(p.x - mid[0], p.y - mid[1]), (math.degrees(math.atan2(p.y - mid[1], p.x - mid[0])) - low) % 360)
    tops = {}
    for me, mat in ring:
        if not mat.name.endswith("8180093"): continue
        for v in me.vertices:
            r, t = to(v.co)
            if t <= high - low and abs(r - about) < 9 and v.co.z > tops.get(int(t / 5), (0, 0, 0))[0]: tops[int(t / 5)] = (v.co.z, r, t)
    top = sorted((t, r, z) for z, r, t in tops.values()); at = [p[:2] for p in top]; T, R = [t for t, _ in at], [r for _, r in at]; out = []; print(group, "ridge", [(round(t), round(r)) for t, r in at])
    # a cap of tiles along the ridge, where the two halves meet
    where = lambda t, r, z: (mid[0] + r * math.cos(math.radians(t + low)), mid[1] + r * math.sin(math.radians(t + low)), z); faces = []; along = 0.0; u = .0837
    for (t0, r0, z0), (t1, r1, z1) in zip(top, top[1:]):
        if abs(z0 - z1) > 1.5 or t1 - t0 > 16: continue
        long = math.dist(where(t0, r0, 0), where(t1, r1, 0))
        for d0, d1, h0, h1 in ((-1.3, 0, -1.7, .35), (0, 1.3, .35, -1.7)):
            q = [where(t0, r0 + d0, z0 + h0), where(t1, r1 + d0, z1 + h0), where(t1, r1 + d1, z1 + h1), where(t0, r0 + d1, z0 + h1)]; w = [(along * u, d0 * u * 1.9), ((along + long) * u, d0 * u * 1.9), ((along + long) * u, d1 * u * 1.9), (along * u, d1 * u * 1.9)]
            faces.append((q, w) if (Vector(q[1]) - Vector(q[0])).cross(Vector(q[3]) - Vector(q[0])).z > 0 else (q[::-1], w[::-1]))
        along += long
    out.append(mesh("wall", faces, "mat_21138_8180093"))
    for me, mat in ring + [(m, m.materials[0]) for m in hung]:
        if not re.search(FRONTS, mat.name): continue
        far = 13 if mat.name.endswith("8180094") else 1.5; bm = bmesh.new(); bm.from_mesh(me); gone = []
        for f in bm.faces:
            P = [to(v.co) for v in f.verts]
            if any(t > high - low or not -deep < (r - np.interp(t, T, R)) * side < far for r, t in P): gone.append(f)
        bmesh.ops.delete(bm, geom=gone, context="FACES")
        for v in bm.verts:
            r, t = to(v.co); k = (2 * (np.interp(t, T, R) + .1 * side) - r) / r; v.co.x = mid[0] + (v.co.x - mid[0]) * k; v.co.y = mid[1] + (v.co.y - mid[1]) * k
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        if bm.faces:
            me = bpy.data.meshes.new("roofs_park"); bm.normal_update(); bm.to_mesh(me); me.materials.append(mat); out.append(me)
        bm.free()
    return out


def annex(city, group, above, tiles):
    """A low hipped roof on plain walls over a room that sticks out behind the houses, laid along the room."""
    P = np.array([v.co for o in city if o.name.lower().startswith(group) for v in o.data.vertices if v.co.z > above]); best = None
    for a in np.radians(np.arange(0, 90, 2.5)):
        q = P[:, :2] @ np.array([[math.cos(a), -math.sin(a)], [math.sin(a), math.cos(a)]]); lo, hi = q.min(0) - .5, q.max(0) + .5
        if best is None or np.prod(hi - lo) < best[0]: best = (np.prod(hi - lo), a, lo, hi)
    _, a, lo, hi = best; back = lambda x, y: (x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)); top = P[:, 2].max() + .4; u = .0837; print("a roof over", group, "from", back(*lo), "to", back(*hi), "at", round(top))
    c, w = (lo + hi) / 2, (hi - lo) / 2; e = w + .8; h = min(e); k = e - h; rise = h * .55; C = [(c[0] + i * e[0], c[1] + j * e[1], top) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))]; A, B = (c[0] - k[0], c[1] - k[1], top + rise), (c[0] + k[0], c[1] + k[1], top + rise)
    faces = []
    for f in ([C[0], C[1], B, A], [C[1], C[2], B, B], [C[2], C[3], A, B], [C[3], C[0], A, A]) if k[0] >= k[1] else ([C[0], C[1], A, A], [C[1], C[2], B, A], [C[2], C[3], B, B], [C[3], C[0], A, B]):
        d = (Vector(f[1]) - Vector(f[0])).normalized(); f = [Vector(p) for i, p in enumerate(f) if p not in f[:i]]
        faces.append(([(*back(p.x, p.y), p.z) for p in f], [((p - f[0]).dot(d) * u, math.sqrt(max(0, (p - f[0]).length_squared - (p - f[0]).dot(d) ** 2)) * u) for p in f]))
    return [mesh("wall", faces, tiles)] + core("wall", [back(*p) for p in ((lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1]))], -14, top, BLOCKS, lid=False)


def park(city):
    hung = [m for a, b in HIPS for m in hip(city, a, b)]; out = list(hung)
    for a, b in TEETH: out += core("wall", RECT(-386.6, (a + b) / 2, 5.9, (b - a) / 2), 21, 26.25, BLOCKS)
    for r in ROOMS: out += annex(city, *r)
    out += core("wall", RECT(*CORNER[0]), *CORNER[1:], PURPLE)
    for plan, low, high in TOPS_OF: out += core("wall", plan, low, high, BLOCKS, lid=False) + [mesh("wall", [([(x, y, high) for x, y in plan], [(x * GRAIN[WALK][0], y * GRAIN[WALK][1]) for x, y in plan])], WALK)]
    for t in TURRETS: out += turret(*t)
    a, b, half, eave, ridge = ROW; out += body("wall", a, b, half, eave, ridge, 1.5, .8, .0837, 1.0, "mat_21138_8180091", False)
    for line, low, high in BACKS: out.append(mesh("wall", [f for a, b in zip(line, line[1:]) for f in upright(a, b, low, high, BLOCKS)], BLOCKS))
    for at, low, high in FILL: out += core("wall", RECT(*at), low, high, BLOCKS)
    for a in ARCS: out += backs(city, hung, *a)
    for m in out: m.name = "roofs_park"
    return out


def walks(folder):
    """A stretch of Mists' harbour wall laid along each of WALKS, level."""
    kit = [o for o in load(os.path.join(folder, f"sw_{WALK_FROM}_set0.obj")) if re.match(r"wall\d*(\.\d+)?$", o.name.lower())]; out = []
    b = np.array([v.co for o in kit if "cask" in o.active_material.name for v in o.data.vertices]); mid = b[:, :2].mean(0); d = np.linalg.svd(b[:, :2] - mid, full_matrices=False)[2][0]; d = d if d[1] > 0 else -d
    s = (b[:, :2] - mid) @ d; fall, at = np.polyfit(s, b[:, 2], 1); print("the harbour's wall falls", round(float(fall), 3), "a yard, its boards at", round(float(at), 1))
    for p, q, top in WALKS:
        p, q = np.array(p, float), np.array(q, float); long = np.linalg.norm(q - p); e = (q - p) / long; n = max(1, math.ceil(long / (WALK_LONG[1] - WALK_LONG[0]))); part = long / n
        for k in range(n):
            for o in kit:
                bm = bmesh.new(); bm.from_mesh(o.data)
                for side, w in ((1, WALK_LONG[0] + part), (-1, WALK_LONG[0])): bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(*(mid + d * w), 0), plane_no=(*(d * side), 0), clear_outer=True)
                for v in bm.verts:
                    c = np.array(v.co[:2]) - mid; a, t = c @ d, c @ np.array([-d[1], d[0]]); r = p + e * (a - WALK_LONG[0] + k * part) + np.array([-e[1], e[0]]) * t * WALK_WIDE; v.co = (r[0], r[1], v.co.z - fall * a - at + top)
                if bm.faces:
                    me = bpy.data.meshes.new("castle_wall"); bm.normal_update(); bm.to_mesh(me); me.materials.append(o.active_material); out.append(me)
                bm.free()
    return out


def ended(me):
    """A wall that ran through a house ends in it (THROUGH)."""
    for x0, x1, y0, y1, low, deep in THROUGH:
        if not len(me.polygons): return
        co = np.array([v.co for v in me.vertices]); a, b = co.min(0), co.max(0)
        if b[0] < x0 or a[0] > x1 or b[1] < y0 or a[1] > y1: continue
        bm = bmesh.new(); bm.from_mesh(me)
        for at, no in (((x0, 0, 0), (1, 0, 0)), ((x0 + deep, 0, 0), (1, 0, 0)), ((x1 - deep, 0, 0), (1, 0, 0)), ((x1, 0, 0), (1, 0, 0)), ((0, 0, low), (0, 0, 1)), ((0, 0, low + 2.4), (0, 0, 1))): bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=at, plane_no=no)
        c = [(f, f.calc_center_median()) for f in bm.faces]; bmesh.ops.delete(bm, geom=[f for f, p in c if y0 < p.y < y1 and (x0 < p.x < x1 and p.z > low + 2.4 or x0 + deep < p.x < x1 - deep and p.z > low)], context="FACES"); bm.to_mesh(me); bm.free()


def boarded(meshes):
    """The round towers' tops, a barrel's side in Mists, in the front gate's boards instead (Jordan's note), as wide as they are there."""
    for me in meshes:
        if not re.match(BARREL, me.materials[0].name): continue
        me.materials[0] = bpy.data.materials[BOARDS]; uv = me.uv_layers[0].data
        for l in me.loops: p = me.vertices[l.vertex_index].co; uv[l.index].uv = (p.x * .0832, p.y * .0832)
    return meshes


def castle(city, kit):
    out, crowns = [], []
    for name, groups, planes, held, to, more in PIECES: out += piece(kit, name, groups, planes, held, to, **more)
    for x, y, up, size in RINGS:
        a, b, top = ring(city, x, y); crowns.append((a, b, top)); print("the wall's tower at", round(a), round(b), "stands", round(top), "high")
        out += piece(kit, "wall", ["castle"], TOWER, (-322, 486, 0), (a, b, 0), scale=size, but=["roof"], double=True, top=top + up)
    crowns += [ring(city, *p) for p in BARE]
    for c in CAPS: out += cap(city, *c)
    for x0, x1, y0, y1, z, tiles in LIDS: q = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]; out.append(mesh("wall", [([(*p, z) for p in q], [(p[0] * .0837, p[1] * .0837) for p in q])], f"mat_mm_strmwnd_{tiles}_01"))
    out += park(city)
    for r in BODIES: out += body(*r)
    for name, plan, low, high, mat in CORES: out += core(name, plan, low, high, mat, lid=name != "garden")
    out += core("garden", INNER, 29.6, 35.0, BLOCKS, inside=True)
    for line in RAMPART: out += rampart(line)
    return boarded(out), crowns


def gone(g, mat, p):
    """What of the city's own a piece of ours takes the place of: the thin walls under WALKS, the fort towers' torn crowns, the row's two strips of roof."""
    if mat.endswith(("8180079", "8180084")) and p[0][2] > 6.5 and any(all(math.hypot(q[0] - x, q[1] - y) < TURRET + 3 for q in p) for x, y in TURRETS): return True
    if g.startswith("canals") and atop(p): return True
    if g.startswith(DECOYS) or g.startswith("holy01") and max(q[2] for q in p) > MINSTER[2] and all(MINSTER[0][0] < q[0] < MINSTER[0][1] and MINSTER[1][0] < q[1] < MINSTER[1][1] for q in p): return True
    if g.startswith(("harbor", "dwarf", "canals")) and p[0][2] > -12:
        for (ax, ay), (bx, by), top in WALKS:
            long = math.dist((ax, ay), (bx, by)); ux, uy = (bx - ax) / long, (by - ay) / long
            if all(-3 < (q[0] - ax) * ux + (q[1] - ay) * uy < long + 3 and abs((q[1] - ay) * ux - (q[0] - ax) * uy) < 3.2 for q in p) and max(q[2] for q in p) > top - 14 and max(q[2] for q in p) < top + 9: return True
    if mat.endswith("8180091"):
        (ax, ay), (bx, by) = ROW[:2]; long = math.dist(*ROW[:2]); ux, uy = (bx - ax) / long, (by - ay) / long; cx, cy = sum(q[0] for q in p) / len(p) - ax, sum(q[1] for q in p) / len(p) - ay
        return -14 < cx * ux + cy * uy < long - 3 and abs(cy * ux - cx * uy) < 9.5
    # the harbour's wall, its towers and its keep: Mists' stand there, whole
    return g.startswith("harbor") and any(all(x0 < q[0] < x1 and y0 < q[1] < y1 and q[2] > z for q in p) for x0, x1, y0, y1, z in HARBOUR)


def write(obj, meshes, crowns, folder, cut=()):
    """The city's OBJ from its own, the shell and the wall towers' broken crowns left out, and the castle's meshes put in."""
    own = obj[:-4] + ".own.obj"; mtl = obj[:-4] + ".mtl"; mat = g = raw = ""; floors = ways(obj)          # (a tower's stubs go, but no floor one walks on)
    seen = [0, 0, 0]; at = []; lines = []; skip = garden = wall = canal = front = False
    with open(own, encoding="utf-8") as f:
        for line in f:
            if line.startswith("v "): seen[0] += 1; x, y, z = line.split()[1:4]; at.append((float(x), -float(z), float(y)))
            elif line.startswith("vt "): seen[1] += 1
            elif line.startswith("vn "): seen[2] += 1
            elif line.startswith("g "): raw = line.split()[1]; g = raw.lower(); skip, garden, wall = bool(re.match(SHELL, g)), bool(re.match(GARDEN, g)), bool(re.match("dwarf|warrior|canals", g)); front = g.startswith("city_"); canal = g.startswith("canals")
            elif skip and line[:2] in ("f ", "us", "s "): continue
            elif line.startswith("usemtl "):
                mat = line.split()[1]
                if g.startswith(TILED[0]) and mat == TILED[1]: line = f"usemtl castle_{RED}\n"
            elif raw in cut and line.startswith("f "): continue                        # (sliced for the opened city: written again below)
            elif line.startswith("f ") and gone(g, mat, [at[int(t.split("/")[0]) - 1] for t in line.split()[1:]]): continue
            elif (garden or wall or front) and line.startswith("f "):
                p = [at[int(t.split("/")[0]) - 1] for t in line.split()[1:]]
                if front and any(all(math.hypot(q[0] - x, q[1] - y) < w and q[2] > 44 for q in p) for x, y, w in TOPS): continue
                if garden and max(q[2] for q in p) > GARDEN_TOP: continue
                if wall and not any(abs(z - sum(q[2] for q in p) / len(p)) < .5 for z in floors.get((math.floor(sum(q[0] for q in p) / len(p) * 2), math.floor(sum(q[1] for q in p) / len(p) * 2)), ())) and any(max(q[2] for q in p) > c[2] - 9 and all(math.hypot(q[0] - c[0], q[1] - c[1]) < RING_WIDE - 1.5 and q[2] > c[2] - 22 for q in p)
                                or all(math.hypot(q[0] - c[0], q[1] - c[1]) < RING_WIDE + 4 and q[1] > c[1] + 8 for q in p)
                                or canal and c[2] > 40 and all(math.hypot(q[0] - c[0], q[1] - c[1]) < RING_WIDE + 12 and abs(q[0] + 255.5) > abs(c[0] + 255.5) + 13 and q[1] > c[1] - 14 and q[2] > 0 for q in p) for c in crowns): continue      # (and its stubs behind and beside)
            lines.append(line)
    used = {re.sub(r"\.\d{3}$", "", me.materials[0].name) for me in meshes}; kit_has = {l.split()[1] for n in ["keep", *DISTRICTS] for l in open(os.path.join(folder, f"sw_{n}_set0.mtl"), encoding="utf-8") if l.startswith("newmtl ")}; owned = used - kit_has      # (a cap has the city's own tiles)
    # (the slices in a file of their own, <model>.sections.obj: only the opened city has them)
    apart = [f"mtllib {os.path.basename(mtl)}\n"]
    for lines_, seen, some in ((lines, seen, [m for m in meshes if not m.name.startswith("section_")]), (apart, [0, 0, 0], [m for m in meshes if m.name.startswith("section_")])):
        for i, me in enumerate(some):
            me.calc_loop_triangles(); mat = re.sub(r"\.\d{3}$", "", me.materials[0].name); uv = me.uv_layers[0].data
            lines_.append(f"g {me.name.split('.')[0]}_{i}\nusemtl {'' if mat in owned else 'castle_'}{mat}\ns 1\n")
            for v in me.vertices: lines_.append(f"v {v.co.x:.5f} {v.co.z:.5f} {-v.co.y:.5f}\n")
            for l in uv: lines_.append(f"vt {l.uv.x:.6f} {l.uv.y:.6f}\n")
            nn = me.corner_normals
            for n in nn: n = n.vector; lines_.append(f"vn {n.x:.4f} {n.z:.4f} {-n.y:.4f}\n")
            for t in me.loop_triangles:              # (triangles, as wow.export writes: the scripts that read models count on it)
                lines_.append("f " + " ".join(f"{seen[0] + me.loops[l].vertex_index + 1}/{seen[1] + l + 1}/{seen[2] + l + 1}" for l in t.loops) + "\n")
            seen[0] += len(me.vertices); seen[1] += len(uv); seen[2] += len(nn)
    with open(obj[:-4] + ".sections.obj", "w", encoding="utf-8", newline="\n") as f: f.writelines(apart)
    # Mists' textures by their own names, from its own folder: where both games have a texture of one name, they needn't be the same
    here = os.path.dirname(obj); add = []
    for name in ["keep", *DISTRICTS]:
        keep = False
        for line in open(os.path.join(folder, f"sw_{name}_set0.mtl"), encoding="utf-8"):
            if line.startswith("newmtl "): n = line.split()[1]; keep = n in used; used.discard(n); line = f"newmtl castle_{n}\n"
            elif line.startswith("map_Kd "): line = "map_Kd " + os.path.relpath(os.path.normpath(os.path.join(folder, line[7:].strip())), here) + "\n"
            if keep: add.append(line if line.endswith("\n") else line + "\n")
    text = open(own[:-4] + ".mtl", encoding="utf-8").read().rstrip("\n") + "\n"
    add.append(f"newmtl {sections.STONE}\nillum 1\nmap_Kd section_stone.png\n")
    with open(mtl, "w", encoding="utf-8", newline="\n") as f: f.write(text + "".join(add))
    with open(obj, "w", encoding="utf-8", newline="\n") as f: f.writelines(lines)


def main():
    obj, kit_path = (os.path.abspath(a) for a in sys.argv[sys.argv.index("--") + 1:][:2])
    own = obj[:-4] + ".own"
    if "\ng castle_" not in open(obj, encoding="utf-8").read():          # fresh from the export
        shutil.copy2(obj, own + ".obj"); shutil.copy2(obj[:-4] + ".mtl", own + ".mtl")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    kit = load(kit_path); city = load(own + ".obj")          # (the kit first: a second material of one name is numbered)
    roofs = houses(os.path.dirname(kit_path), ways(obj))                # (first, as some of what we build is in its tiles)
    meshes, crowns = castle(city, kit); meshes += walks(os.path.dirname(kit_path))
    meshes += roofs
    # the opened city's slices
    names = sorted({g["groupName"].lower() for g in json.load(open(obj[:-4] + ".json", encoding="utf-8"))["groups"] if g.get("groupName")}, key=len, reverse=True)
    of = lambda o: next((n for n in names if o.name.lower().startswith(n)), o.name.lower()); rooms, keep_rooms, shells = {}, [], [[m, None, False] for m in meshes if m.name.startswith("roofs_")]
    for o in city:
        g = of(o)
        if g.startswith(TILED[0]) and o.active_material and o.active_material.name.startswith(TILED[1]): o.data.materials[0] = bpy.data.materials[RED]
        if re.search(OPENED, g): rooms.setdefault(g, []).append(sections.triangles(o.data))
        for k, w in CATHEDRAL.items():
            if re.search(w, g): rooms.setdefault(k, []).append(sections.triangles(o.data))
        if re.search(KEEP_ROOMS, g):
            T = sections.triangles(o.data); c = T.reshape(-1, 3).mean(0)
            if -600 < c[0] < -90 and 300 < c[1] < 620: keep_rooms.append(T)
        if re.search(SHELLS, g) and o.active_material:
            # (without what write() leaves out of it: our own pieces stand there)
            bm = bmesh.new(); bm.from_mesh(o.data); drop = [f for f in bm.faces if gone(g, o.active_material.name, [v.co for v in f.verts])]
            if drop: bmesh.ops.delete(bm, geom=drop, context="FACES"); bm.to_mesh(o.data)
            bm.free(); o.data.name = o.name; shells.append([o.data, o.name, False])
    # (what is inside a cut counts as the room's: the Cathedral's halls are one, and the stair comes up into the top of the mages' tower)
    whole = {k: [t for q in CATHEDRAL for t in rooms[q]] for k in CATHEDRAL}; whole["mageinterior04"] = [sections.triangles(o.data) for o in city if of(o).startswith("mageinterior")]
    castle_ = [m for m in meshes if m.name.startswith("castle_") and not m.name.startswith("castle_wall")]
    walls = [[m, None, False] for m in meshes if m.name.startswith("castle_wall")]; [ended(w[0]) for w in walls]; walls = [w for w in walls if len(w[0].polygons)]
    pieces, cuts = sections.houses({k: np.concatenate(v) for k, v in sorted(rooms.items())}, shells, walls, {k: np.concatenate(v) for k, v in whole.items()}, ways(obj))
    for c in cuts:
        if c["room"] == "interior": c["groups"] = r"^interior(?!01)"
        if c["room"] in CATHEDRAL: c["groups"] = CATHEDRAL[c["room"]]
    pieces += sections.keep(castle_, keep_rooms, KEEP_CUT, KEEP_FRONT, FRONT, "keep", [YARD_OPEN], GAPS)
    # and nothing before them: the walls and houses between a room and the map's eye
    t_, a_ = math.radians(TILT), math.radians(180 - TURNED); eye = Matrix.Rotation(a_, 3, "Z") @ Vector((0, -math.sin(t_), math.cos(t_))); cut_ = [[m, None, False] for m in pieces if m.name.startswith("section_") and not m.name.startswith("section_keep")]
    pieces = [m for m in pieces if m.name.startswith("over_") or m.name.startswith("section_keep")] + sections.clear({k: np.concatenate(v) for k, v in rooms.items()}, {c["room"]: c["plane"] for c in cuts}, shells + walls + cut_, tuple(eye)) + [c[0] for c in cut_]
    meshes = [m for m in meshes if not m.name.startswith(("roofs_", "castle_wall"))] + [w[0] for w in walls] + [s[0] for s in shells if s[1] is None] + [s[0] for s in shells if s[1] and s[2]] + pieces
    sections.picture(os.path.join(os.path.dirname(obj), "section_stone.png"), os.path.join(os.path.dirname(obj), "../../../..", CUT_STONE))
    # the game's trees that would grow through a roof of Mists' where the game has none: left out (blend_render.py)
    import csv
    from mathutils.bvhtree import BVHTree
    V, F = [], []
    for m in meshes:
        if m.name.startswith(("roofs_", "castle_")): k = len(V); V += [v.co.copy() for v in m.vertices]; F += [[k + i for i in p.vertices] for p in m.polygons]
    tree = BVHTree.FromPolygons(V, F); bare = []; stone = {}
    for c in cuts:
        c["plants"] = []; v_, f_ = [], []
        for m in meshes:
            if re.match(rf"section_{c['room']}(\.|$)", m.name): k = len(v_); v_ += [v.co.copy() for v in m.vertices]; f_ += [[k + i for i in p.vertices] for p in m.polygons if p.normal.z > .9]
        if f_: stone[c["room"]] = BVHTree.FromPolygons(v_, f_)
    for i, r in enumerate(csv.DictReader(open(obj[:-4] + "_ModelPlacementInformation.csv", encoding="utf-8"), delimiter=";")):
        if re.search(r"tree|bush", os.path.basename(r["ModelFile"].replace("\\", "/")).lower()):
            p = Vector((float(r["PositionX"]), float(r["PositionY"]), float(r["PositionZ"]) + 1.5)); hits = sum(tree.ray_cast(p + Vector((a, b, 0)), Vector((0, 0, 1)), 60)[0] is not None for a, b in ((0, 0), (1.2, 0), (-1.2, 0), (0, 1.2), (0, -1.2)))
            if hits >= 2 or "tree" in r["ModelFile"].lower() and any(math.dist(p[:2], q) < .5 for q in FELLED): bare.append(i)
            for c in cuts:
                if c["room"] in stone and stone[c["room"]].ray_cast(p, Vector((0, 0, 1)), 40)[0] is not None: c["plants"].append(i)
    json.dump(cuts, open(obj[:-4] + ".cuts.json", "w"), indent=1); print("finished: plants under cut stone:", {c["room"]: c["plants"] for c in cuts if c["plants"]})
    json.dump(bare, open(obj[:-4] + ".bare.json", "w")); print("finished: trees left out under roofs:", len(bare))
    write(obj, meshes, crowns, os.path.dirname(kit_path), {s[1] for s in shells if s[1] and s[2]})
    print("finished:", len(meshes), "pieces,", sum(len(m.polygons) for m in meshes), "faces, in", obj)


if __name__ == "__main__":
    main()
