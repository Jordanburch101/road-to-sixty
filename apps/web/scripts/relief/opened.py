"""The cities drawn by themselves (city.py), and how those with their roofs off are opened: the zones of their models and the
height each is cut at. lights.py asks too, for which lamps a roof taken off lets out. RELIEF_EXPORT names the export."""
import os
from pathlib import Path

# Stormwind's buildings that can be opened (blend_render.py's "open"), cut in its model's own yards, each about a storey
# over its own floors: the keep's lie 20 up its ramp, the Mage Quarter's terrace 2 to 14, the other districts' shops at the
# streets, 6 down. The cathedral, the walls and the mage tower stand. A piece is opened by the first zone that takes it.
YARD = (-391, 361, -345, 409)          # the keep's garden: its trees stay
KEEP = dict(groups=r"(^|_)(keep|smallhall|bighall|throneroom|outercloister|cloisterinner)", within=(-600, 300, -90, 620),
            plane=28.0, ground=True, garden=YARD, lifts=r"^castle_(?!wall)")        # (what stormwind.py stood over its rooms, for the same cut level and solid: section_keep; the city wall's towers stay)
FRONT = dict(KEEP, groups=r"(^|_)(keepconnector|bighall0(04|3)|smallhall0[234]|keeproom04)", plane=20.0)      # (its lower halls, cut lower: before KEEP, which takes the rest)
HOUSES = (r"(^|_)(shop|tavern|commonroom|bnkentrance|banklobby|flower|wine|auction|orphan|thief|cellar|room|garrison|warrior|holy|"
          r"dwarf|bazaar\d|magic|treefacades|nightelf|interior|jail|bigjail|bigprison|pvp|netavern|foyer|storage|wartavern|mne)")
MAGES = dict(groups=HOUSES, within=(-330, -410, -80, -150), plane=13.0)
SHOPS = dict(groups=HOUSES, plane=4.0)
# the shops, inns and banks that come away clean, each a storey over its own floor: which they are, and how their houses are sliced, is
# stormwind.py's and sections.py's
STREETS = dict(sections=True, ground=True, power=90, cap=(0.52, 0.47, 0.40), wide=0.8)
# Stormwind's quarters with a picture of their own ("apart"), each opened with the others closed round it, and their rooms: the Dwarven District against
# the keep's wall; the Cathedral and the shops round its square; the Mage Quarter, the top of its tower too
APART = dict(dwarven=r"commonroom06|shopb(27|3[23])|shopc(49|51)|shope01", cathedral=r"^cath|orphanage|shopb2[69]|shopc(37|40)|shopd1[89]",
             mage=r"mageinterior|wartavern|shopc(30|39|4[678])|shopd(01|2[2-5])")
# Dalaran's Violet Citadel: its hall, the round lobby with the stair, the rooms at its windows and its terrace all lie
# 20 up; cut over the lobby's gallery. The whole spire goes with the cut, so the view reaches north over all it covered.
CITADEL = dict(groups=r"(^|_)(violettowers|citadel|backrooms|lookout|archcon|leftwindow|rightwindow|connect\d|purple_parlor|vargoth)", plane=40.0,
               lit=r"(^|_)(citadel_lobby|backrooms|lookout|archcon|leftwindow|rightwindow)")
# Darnassus: the Temple of the Moon, over its inner gallery, and the terraces' shops and houses. The great outer houses are
# hollow in the game but for one room, on the ground in some and a floor up in others: each is cut over its room, and the
# rest given a floor of the city's own boards. The hall at the gate, the lodge, the bank and the great trees stand whole.
BOARDS = (Path(os.environ["RELIEF_EXPORT"]) / "dungeons/textures/floor/mm_drnss_floor_01.png").as_posix()
def houses(plane, fill, *boxes):
    return [dict(groups=r"(^|_)(condowall|condoint|int)\d*$", within=(x0, -z1, x1, -z0), plane=plane, fill=fill, floor=BOARDS, lit=r"(^|_)(int|condoint)\d*$", ground=True,
                 power=120, cap=(0.36, 0.22, 0.16), wide=1.0) for x0, x1, z0, z1 in boxes]
MOON = [dict(groups=r"(^|_)temple", within=(-445, -600, -165, -335), plane=20.0, lit=r"(^|_)templeint", power=300),
        *houses(13.0, 4.0, (-62, 11, -103, -33), (15, 73, 28, 92), (5, 67, 338, 405), (-92, -19, 451, 521)),
        *houses(-1.0, -11.5, (-133, -72, -108, -69), (-9, 48, -41, 25), (25, 62, 257, 319), (-30, 30, 405, 469), (-157, -89, 503, 557)),
        dict(groups=r"(^|_)(house|int)\d*$", plane=-1.0, ground=True, lit=r"(^|_)int\d*$", power=120, cap=(0.36, 0.22, 0.16), wide=1.0)]
# Thunder Bluff is many models, each with its own floor at about 0: its longhouses are cut over their lofts, its shops and
# lodges head high. Their cut walls are hide and timber.
def tents(plane, groups, *models, power=110):
    return [dict(model=m + ("" if "_set" in m else "_set0") + ".obj", groups=rf"(^|_)({groups})\d*$", plane=plane, lit=r"(^|_)(longhouseint|bigint|miningint|alchemistint|intwarrior|shamantent|druid)",
                 power=power, cap=(0.42, 0.31, 0.20), wide=0.8) for m in models]
BLUFF = [*tents(10.5, "longhouse|longhouseint", "lowermesab", "midmesaa", "uppermesab", "uppermesaa"), *tents(12.5, "longhouse|longhouseint", "lowermesaf"),
         *tents(6.5, "longhouse|longhouseint", "midmesad"), *tents(9.0, "bigext|bigint", "midmesad", "uppermesaa"),
         *tents(8.0, "bankext|miningint", "lowermesac", "uppermesae", "warriormesaa"), *tents(8.0, "alchemistext|alchemistint", "midmesab"),
         *tents(9.0, "warriorext|intwarrior", "taurenhuntertent"), *tents(9.0, "shamantent", "shamanmesa"), *tents(9.0, "druid", "taurendruidtent_set1")]
# Farholde, a town of many models round its keep, each cut in its own yards about a storey over its ground floor: the keep's
# lies at 20 under the war room, the cathedral's at 1 under its library, and the inn is cut over its rooms upstairs. The
# keep's outer walls and the tents and stalls stand. The keep and the smithy have hollows with no room in them, given a floor
def hold(plane, groups, model, power=130, **more):
    return dict(model=model, groups=groups, plane=plane, lit=r"(^|_)(?!ext|walls)[a-z]+\d*$", ground=True, power=power, cap=(0.50, 0.46, 0.40), wide=0.8, **more)
def flagged(fill, name):
    return dict(fill=fill, floor=(Path(os.environ["RELIEF_EXPORT"]) / f"dungeons/textures/floor/{name}.png").as_posix())
FARHOLDE = [hold(27.5, r"(^|_)(exterior005|war_room|left_|entry|rearstorage|righthall|lefthall|generalarea|stagingarea|cellar)", "20959_set1.obj", 55, **flagged(17.7, "mm_duskwood_stonefloor_01")),
            hold(8.0, r".", "20805_set1.obj", 200, **flagged(0.8, "mm_abbey_floor_02")), hold(8.5, r".", "20517_set6.obj"), hold(8.5, r".", "20427_set0.obj", **flagged(1.3, "mm_wf_blcksmth_floor_01")), hold(10.5, r".", "21141_set4.obj"),
            hold(8.5, r".", "20516_set1.obj"), hold(9.0, r".", "20428_set1.obj"), hold(9.5, r".", "20429_set6.obj"), hold(9.5, r".", "20429_set8.obj")]
# Hyjal's great tree, its crown over a thousand yards up and as wide as a small zone: cut across the trunk under its lowest
# leaves, so what stands at its foot shows (note 58)
CROWN = [dict(groups=r".", plane=225.0, cap=(0.34, 0.22, 0.12), wide=2.0, fill=225.4, rings=True)]
# The great tree on Elwynn's border, solid like Hyjal's: across the trunk where its boughs part (note 75)
BOUGHS = [dict(groups=r".", plane=72.0, cap=(0.34, 0.22, 0.12), wide=1.5, fill=72.4, rings=True)]
# Teldrassil's tree at the Oracle Glade is a building: a hall in the hollow trunk, a library before it, over the way in, and a
# wing to its east. Cut over the library's shelves (note 73, Jordan's pick over a lower cut that showed the hall and wing)
ORACLE = [dict(groups=r".", plane=36.0, cap=(0.34, 0.22, 0.12), wide=1.0, lit=r"(^|_)(interiortree|interior|eastwing)\d", power=160, tidy=14)]
# Blackrock Mountain (note 76): the cavern over the lava, the crypt in its hanging rock and the north gate, whose floors lie at
# 20 to 60. (The south gate and its road stand in the open and are left as they are.) Its other halls to the east, and the quarry, prison and workshop far below, are left out (Jordan's choice). The
# mountain is ground, sliced with the cavern, its cut in its own rock.
ROCK = [dict(groups=r"(^|_)(bigass01|crypt|firstroomcrypt|goinginstair|turndowstair|ramp|searinggate|elbow02)",
             without=r"^(?!.*(bigass|crypt|goinginstair|turndowstair|ramp|searinggate|burningstepp|elbow0[12]))", plane=72.0, ground=True, slice=30,
             rock=(Path(os.environ["RELIEF_EXPORT"]) / "tileset/burningstepps/burningsteppsrock01.png").as_posix(), cap=(0.20, 0.17, 0.15), wide=2.0,
             # (its lava's bed runs on west of its wall, under the mountain)
             shelves=[([(-165, -60), (-165, 20), (-134, 22), (-115, 28), (-88, 10), (-62, -4), (-35, -12), (0, -9), (22, -2), (38, 5), (38, -27), (0, -92), (-15, -100), (-49, -106), (-89, -88), (-101, -80), (-96, -68), (-106, -49), (-128, -60)], 20.0),       # (and no lava between the statue and the ring: Jordan's choice)
                      ([(-260, -220), (-260, -60), (-128, -60), (-106, -49), (-96, -68), (-101, -80), (-89, -88), (-49, -106), (-15, -100), (0, -92), (38, -27), (220, -27), (220, -220)], 53.0),
                      ([(38, -27), (25, -7), (31, 18), (58, 15), (220, 12), (220, -27)], 12.0)],
             whole=r"statue01|chain01", pours=r"lavaflow", lids=[(-24.9, 89.0, -12.2, 102.6, 59.5)],
             lid=(Path(os.environ["RELIEF_EXPORT"]) / "dungeons/textures/floor/bm_brspire_stnfloor01.png").as_posix(),
             lit=r"(searinggate|crypt)", power=260)]
# The same rooms in their own light, a picture to each of the mountain's levels (which of the model's groups they are): the ring
# road with its two gates, and the crypt in its middle; the quarries and the workshop deep under its north side; Blackrock Spire's
# halls east of it, and the ones that lie under those. Every group of the model is in one of them, or is the land outside, or past the Depths' portal
BLACKHALL = r"^(bigass01|searinggateinside|burningsteppesgate|elbow0[12])"
BLACKCRYPT = r"^(cryptexit|crypt|firstroomcrypt|goinginstair|turndowstair|ramp)"
BLACKDEEP = r"^(quarry|workshop|storeroom)"         # (not prisonhub: it is past the portal of Blackrock Depths, at the workshop's west end. Jordan's choice)
BLACKLOW = r"^(elbow3|split|bottomroom|stairsup|oh_lawdy)"
BLACKSPIRE = r"^(orc|khazadum|upwego|minimi|youtalkingtome|littledarlings|ninipoopoo|hoochiemama|samoans|viewroom|whoopthereitis|lookoutgeorge|highwalk|bitohallway|outpost|pacman|dogwinkle|eekymonkey)"
MOLTEN = (Path(os.environ["RELIEF_EXPORT"]) / "dungeons/textures/lava/mm_molten_01.png").as_posix()
BLACKROCK = (Path(os.environ["RELIEF_EXPORT"]) / "tileset/burningstepps/burningsteppsrock01.png").as_posix()
# Blackrock Mountain cut level round each of those levels, whose own pictures are set into it, the lowest first (blackpit). The
# rock under the higher rooms stays ("holds": whose, how far round them, up to where)
def pit_(groups, plane, **more):
    return dict(groups=rf"(^|_)({groups})", plane=plane, ground=True, bare=True, stays=r"outside", rock=BLACKROCK, rock_all=True, rock_size=80.0, rock_dim=0.62, cap=(0.2, 0.17, 0.15), wide=2.0, **more)
RING = r"bigass01|cryptexit|crypt|firstroomcrypt|goinginstair|turndowstair|ramp|searinggateinside|elbow02|storeroom"
BLACKPIT = [pit_(RING, 58.0, slice=16), pit_(BLACKSPIRE[2:-1], 76.0, slice=12),
            pit_(r"elbow01|burningsteppesgate", 4.0, slice=8, rise=3.0),
            pit_(BLACKLOW[2:-1], 28.0, slice=5, rise=4.0, holds=[(rf"(^|_)({BLACKSPIRE[2:-1]})", 3, 76.0)]),
            pit_(r"quarry|workshop", -44.0, slice=17, rise=5.0, holds=[(r"(^|_)bigass01", 6, 58.0, (-22.0, 101.0, 134.0)), (r"(^|_)(elbow02|searinggate)", 6, 58.0)])]
# Ironforge's mountain cut level round the city, whose own cut-away picture is set into it (set_in). The cut keeps the
# mountain's snow, up to the city's walls (Jordan's choice over bare rock)
HILL = [dict(groups=r".", plane=13.0, ground=True, slice=14, bare=True, cap=(0.2, 0.18, 0.16))]
# The Undercity under Lordaeron's ruins: a steep pit in its own rock down to it, its cut-away picture set in, the ruins and
# the lake gone where they lay over it and standing round the edge
PIT = [dict(groups=r".", without=r"ffroute|sewerent", way=True, below=-20.0, plane=-108.0, ground=True, slice=8, rise=5.0, bare=True, rock_all=True, rock_size=66.0, cap=(0.2, 0.18, 0.16),
            rock=(Path(os.environ["RELIEF_EXPORT"]) / "dungeons/textures/rock/jlo_udercity_rock.png").as_posix())]
# Gnomeregan's way in, under the snow west of Dun Morogh: a pit as the Undercity's, down to the halls before the instance. The
# way down from its gatehouse, the bend and the lift's hall lie over them: a picture of their own, set in over the first
GNOMES = [dict(groups=r".", below=-80.0, plane=-135.0, ground=True, slice=8, rise=5.0, bare=True, rock_all=True, rock_size=66.0, cap=(0.2, 0.18, 0.16),
               rock=(Path(os.environ["RELIEF_EXPORT"]) / "dungeons/textures/rock/jlo_udercity_rock.png").as_posix())]
PORTAL = [(1, -1, 439), (1, 0, 330)]       # what the game sets out past its portal, for a backdrop: over both lines (x, y, how far), left out
CITIES = [
    # torchlit (Jordan's pick of three): its lanterns up and the even light down. It is not on the map by itself: ironhill, which
    # must be drawn after it, sets it into its mountain
    dict(name="ironforge", continent=0, model="20884_set0.obj", cut=True, part=True, look=dict(lamp=2200, ambient=0.08, key=0.6, bake=0.85)),
    dict(name="ironhill", continent=0, model="20884_set0.obj", rect=(32.75, 40.75, 2.5, 2.2), height=507, north=0.45, high=800, px=2048, open=HILL, set_in="ironforge",
         wet=False, look=dict(roof_shade=0), render=dict(holes=0)),
    dict(name="undercity", continent=0, model="20736_set0.obj", cut=True, part=True,     # (not on the map by itself: underpit sets it into the ground)
         halo=(0.45, 1.0, 0.12),
         look=dict(also=["ffroute"], climbs=["sewerent", "ffroute"], back=True, liquids=0, slime_lamp=3000, lamp=2200, ambient=0.08, key=0.6, bake=0.85)),     # (torchlit, as Ironforge is)
                  # its canals' slime is in the model itself, under plain water
    dict(name="underpit", continent=0, model="20736_set0.obj", rect=(30.2, 28.0, 2.2, 2.1), height=62, north=0.25, high=500, px=2048, open=PIT, set_in="undercity",
         clip="edge", halo=(0.22, 0.5, 0.06),         # (its glow at half: down in the pit it lit everything green)
         wet=False, look=dict(roof_shade=0), render=dict(holes=0)),
    dict(name="gnomeregan", continent=0, model="kz_gnomeragon_set0.obj", cut=True, part=True,      # (set into its pit, as the Undercity is)
         look=dict(level=261.0, past=PORTAL, lamp=2200, ambient=0.08, key=0.6, bake=0.85)),
    dict(name="gnomedoor", continent=0, model="kz_gnomeragon_set0.obj", cut=True, part=True,
         look=dict(level=348.0, only=r"^(enthall|elevator)", over=-92.0, climbs=["enthall"], back="whole", lamp=2200, ambient=0.08, key=0.6, bake=0.85)),
    dict(name="gnomepit", continent=0, model="kz_gnomeragon_set0.obj", rect=(30.0, 40.8, 1.35, 1.35), height=395, north=0.3, high=500, px=2048, open=GNOMES, set_in=("gnomeregan", "gnomedoor"),
         stands=[(75.797, 26.9, 76.0, 27.265), (75.8165, 26.9, 76.0, 27.265)],      # (its gatehouse is on the map: the pit ends behind it, the way down at its back wall)
         clip="line", wet=False, look=dict(roof_shade=0, past=PORTAL), render=dict(holes=0)),
    dict(name="stormwind", continent=0, model="21138_set0.obj", rect=(29.2, 46.8, 2.55, 2.35), height=102,     # harbour to gate
         open=[FRONT, KEEP, dict(STREETS, but="|".join(APART.values()))], px=2048, wet=False, shade_too=True, look=dict(roof_shade=0, plants=True),      # (so many roofs off: their shade would lie on every street)
         pits=["parkinn"], apart={n: dict(rect=r, open=[dict(STREETS, only=APART[n])], pits=p) for n, r, p in (("dwarven", (30.5, 47.4, 0.78, 0.8), ["bank"]),
             ("cathedral", (30.05, 47.5, 0.8, 0.9), []), ("mage", (29.8, 48.3, 1.02, 1.05), ["lamb", "recluse"]))}, variants=dict(plain=[], keep=[FRONT, KEEP], all=[FRONT, KEEP, MAGES, SHOPS])),
    dict(name="dalaran", continent=0, model="18950_set0.obj", north=0.5, open=[CITADEL]),
    dict(name="darnassus", continent=1, model="darnassis_set0.obj", open=MOON, wet=False, look=dict(roof_shade=0)),
    dict(name="thunderbluff", continent=1, rect=(31.12, 33.75, 1.68, 1.05), height=180, open=BLUFF),   # game tiles: x, y, w, h
    dict(name="farholde", continent=0, rect=(40.9, 48.72, 0.8, 0.85), height=50, px=2048, open=FARHOLDE, wet=False, look=dict(roof_shade=0),
         render=dict(fire_power=1.6)),       # (the keep has forty torches and braziers in one hall: at their full light it was all white)
    dict(name="greattree", continent=1, model="20543_set0.obj", north=1.7, high=1400, open=CROWN, wet=False, look=dict(roof_shade=0)),
    dict(name="elwynntree", continent=0, model="21076_set0.obj", north=0.45, high=450, open=BOUGHS, shade_too=True, wet=False, look=dict(roof_shade=0)),
    dict(name="oracletree", continent=1, model="nightelfabbey_set1.obj", north=0.45, high=450, open=ORACLE, wet=False, look=dict(roof_shade=0)),
    # (torchlit as Ironforge is; blackpit sets it into its mountain)
    dict(name="blackhall", continent=0, model="21070_set0.obj", cut=True, part=True, px=4096,
         look=dict(only=BLACKHALL, off=[(-165.0, -72.0, -85.0, 30.0, 25.0, (-22.0, 101.0, 114.0)), (-165.0, -72.0, -80.0, -2.0, -35.0, (-22.0, 101.0, 136.0)), (-52.0, 68.0, 8.0, 128.0, 30.0, (0.0, 0.0, -1.0), r"pillar|stnwall|trim|rockflr"), (-200.0, -200.0, 90.0, 45.0, -35.0, (-22.0, 101.0, 122.0), r"rockwall|lavarock"), (-165.0, -72.0, -72.0, 40.0, -35.0, (-22.0, 101.0, 122.0), r"stnwall|trim")], solid=r"rockwall02", beds=[(-20.0, 97.0, 25.0, 13.0)], cap=(0.17, 0.135, 0.11), round=(-22.0, 101.0, 112.0, -35.0), molten=MOLTEN, over=-120.0, level=256.0, clip=52.0, squeeze=0.45, shallow=20.0, whole=r"statue01|chain01", pours=r"lavaflow", lamp=2200, ambient=0.08, key=0.6, bake=0.85)),
    dict(name="blackcrypt", continent=0, model="21070_set0.obj", cut=True, part=True, px=4096,
         look=dict(only=BLACKCRYPT, cap=(0.17, 0.135, 0.11), over=5.0, level=259.0, clip=8.0, squeeze=1.0, shallow=60.0, lamp=2200, ambient=0.08, key=0.6, bake=0.85)),
    dict(name="blackdeep", continent=0, model="21070_set0.obj", cut=True, part=True, px=4096,
         look=dict(only=BLACKDEEP, clear=[(-447.0, -31.0, -385.0, 12.0)], off=[(-600.0, -200.0, 0.0, 200.0, -200.0, (0.0, 0.0, -1.0), r"lavawalltrans")], molten=MOLTEN, cap=(0.17, 0.135, 0.11), over=-200.0, level=174.0, clip=16.0, squeeze=1.0, shallow=60.0, lamp=3600, ambient=0.16, key=1.0, bake=1.3)),
    dict(name="blacklow", continent=0, model="21070_set0.obj", cut=True, part=True, px=4096,
         look=dict(only=BLACKLOW, cap=(0.17, 0.135, 0.11), over=-10.0, level=248.0, clip=20.0, squeeze=1.0, shallow=60.0, lamp=2200, ambient=0.08, key=0.6, bake=0.85)),
    dict(name="blackspire", continent=0, model="21070_set0.obj", cut=True, part=True, px=4096,
         look=dict(only=BLACKSPIRE, cap=(0.17, 0.135, 0.11), over=30.0, level=298.0, clip=14.0, squeeze=1.0, shallow=60.0, lamp=2200, ambient=0.08, key=0.6, bake=0.85)),
    dict(name="blackpit", continent=0, model="21070_set0.obj", rect=(33.4422, 45.1522, 1.3574, 1.26), height=235.9, north=0.0, high=600, px=4096, render=dict(holes=0), open=BLACKPIT, set_in=("blackdeep", "blackhall", "blackcrypt", "blacklow", "blackspire"), under=dict(blackdeep=192.0, blacklow=264.0), clip="line", wet=False, look=dict(roof_shade=0)),
    dict(name="blackrock", continent=0, model="21070_set0.obj", north=0.5, high=600, px=2048, render=dict(holes=0), open=ROCK, wet=False, look=dict(roof_shade=0)),
]
