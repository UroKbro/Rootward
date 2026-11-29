extends RefCounted
## Cosmetic data (pure, no scene tree): 8 player skins, 4 weapon tints, 4 crosshair styles and the
## 4 achievements that unlock some skins. Currency is "bits". Loaded with
## const Skins := preload("res://scripts/meta/skins.gd")
##
## unlock: {"kind": "free"} | {"kind": "bits", "cost": N} | {"kind": "ach", "ach": id}

const NeonPalette := preload("res://scripts/palette.gd")

const DEEP_PURPLE := Color("#4b1d7a")
const PLUM := Color("#8a1f5c")

const ACHIEVEMENTS := {
	"floor5": {"name": "REACH FLOOR 5", "line": "GET TO FLOOR 5"},
	"boss": {"name": "BEAT A BOSS", "line": "DEFEAT ANY BOSS"},
	"combo20": {"name": "X20 COMBO", "line": "HIT A X20 COMBO"},
	"win": {"name": "WIN A RUN", "line": "REACH THE ROOT"},
}
const ACHIEVEMENT_IDS := ["floor5", "boss", "combo20", "win"]

## head_shape: box | cube | hood | round. pack_shape: box | tank | fin | wide | glitch | none.
const SKINS := [
	{"id": "default", "name": "DEFAULT", "body": NeonPalette.VIOLET, "head": NeonPalette.CYAN, "visor": NeonPalette.YELLOW,
		"pack": NeonPalette.HOT_PINK, "head_shape": "box", "pack_shape": "box", "ghost": false,
		"unlock": {"kind": "free"}},
	{"id": "corrupted", "name": "CORRUPTED", "body": NeonPalette.NIGHT, "head": NeonPalette.HOT_PINK, "visor": NeonPalette.NIGHT,
		"pack": NeonPalette.HOT_PINK, "head_shape": "box", "pack_shape": "glitch", "ghost": false,
		"unlock": {"kind": "ach", "ach": "boss"}},
	{"id": "archivist", "name": "ARCHIVIST", "body": Color("#123a6b"), "head": NeonPalette.ORANGE, "visor": NeonPalette.NIGHT,
		"pack": NeonPalette.CREAM, "head_shape": "cube", "pack_shape": "wide", "ghost": false,
		"unlock": {"kind": "bits", "cost": 120}},
	{"id": "rootkit", "name": "ROOTKIT", "body": NeonPalette.NIGHT, "head": NeonPalette.LIME, "visor": NeonPalette.HOT_PINK,
		"pack": NeonPalette.LIME, "head_shape": "hood", "pack_shape": "none", "ghost": false,
		"unlock": {"kind": "ach", "ach": "floor5"}},
	{"id": "ghost", "name": "GHOST", "body": NeonPalette.CREAM, "head": NeonPalette.CREAM, "visor": NeonPalette.NIGHT,
		"pack": NeonPalette.CREAM, "head_shape": "round", "pack_shape": "fin", "ghost": true,
		"unlock": {"kind": "ach", "ach": "combo20"}},
	{"id": "neon", "name": "NEON", "body": NeonPalette.MINT, "head": NeonPalette.YELLOW, "visor": NeonPalette.HOT_PINK,
		"pack": NeonPalette.CYAN, "head_shape": "round", "pack_shape": "tank", "ghost": false,
		"unlock": {"kind": "bits", "cost": 80}},
	{"id": "mono", "name": "MONO", "body": NeonPalette.CREAM, "head": Color.WHITE, "visor": NeonPalette.NIGHT,
		"pack": DEEP_PURPLE, "head_shape": "cube", "pack_shape": "box", "ghost": false,
		"unlock": {"kind": "bits", "cost": 40}},
	{"id": "gold_byte", "name": "GOLD BYTE", "body": NeonPalette.YELLOW, "head": NeonPalette.ORANGE, "visor": NeonPalette.CREAM,
		"pack": NeonPalette.ORANGE, "head_shape": "round", "pack_shape": "tank", "ghost": false,
		"unlock": {"kind": "ach", "ach": "win"}},
]

## color a.a == 0 means "no tint: each weapon keeps its own color".
const TINTS := [
	{"id": "stock", "name": "STOCK", "color": Color(0, 0, 0, 0), "unlock": {"kind": "free"}},
	{"id": "sunset", "name": "SUNSET", "color": NeonPalette.ORANGE, "unlock": {"kind": "bits", "cost": 30}},
	{"id": "toxic", "name": "TOXIC", "color": NeonPalette.LIME, "unlock": {"kind": "bits", "cost": 30}},
	{"id": "void", "name": "VOID", "color": NeonPalette.VIOLET, "unlock": {"kind": "bits", "cost": 30}},
]

const CROSSHAIRS := [
	{"id": "cross", "name": "CROSS", "unlock": {"kind": "free"}},
	{"id": "dot", "name": "DOT", "unlock": {"kind": "bits", "cost": 20}},
	{"id": "ring", "name": "RING", "unlock": {"kind": "bits", "cost": 20}},
	{"id": "chevron", "name": "CHEVRON", "unlock": {"kind": "bits", "cost": 30}},
]

const KINDS := ["skin", "tint", "crosshair"]
const DEFAULTS := {"skin": "default", "tint": "stock", "crosshair": "cross"}


static func list(kind: String) -> Array:
	match kind:
		"skin": return SKINS
		"tint": return TINTS
		"crosshair": return CROSSHAIRS
	return []


static func ids(kind: String) -> Array:
	var out: Array = []
	for d in list(kind):
		out.append(d["id"])
	return out


## The data row for an id, or {} if unknown.
static func item(kind: String, id: String) -> Dictionary:
	for d in list(kind):
		if d["id"] == id:
			return d
	return {}


static func tint_color(id: String) -> Color:
	var d := item("tint", id)
	return d["color"] if not d.is_empty() else Color(0, 0, 0, 0)


## One short line for what it takes to get an item: "FREE", "40 BITS" or "BEAT A BOSS".
static func unlock_line(unlock: Dictionary) -> String:
	match String(unlock.get("kind", "free")):
		"bits": return "%d BITS" % int(unlock["cost"])
		"ach": return String(ACHIEVEMENTS[unlock["ach"]]["name"])
	return "FREE"


## The skin an achievement unlocks, or "" for none.
static func skin_for_achievement(ach: String) -> String:
	for d in SKINS:
		if d["unlock"].get("ach", "") == ach:
			return d["name"]
	return ""


# ------------------------------------------------------------------ body parts

## Third-person body as part dictionaries {m: capsule|box|prism|sphere|cyl, s, p, c}. Sizes: capsule and cyl
## use s.x = radius, s.y = height; sphere s.x = radius; box and prism use the full size.
## Used by the player and by the locker preview, so both always match.
static func parts(skin_id: String) -> Array:
	var d := item("skin", skin_id)
	if d.is_empty():
		d = SKINS[0]
	var out: Array = [_p("capsule", Vector3(0.38, 1.3, 0), Vector3(0, 0.75, 0), d["body"])]
	match String(d["head_shape"]):
		"cube":
			out.append(_p("box", Vector3(0.7, 0.7, 0.66), Vector3(0, 1.62, 0), d["head"]))
			out.append(_p("box", Vector3(0.3, 0.1, 0.3), Vector3(0.12, 2.0, 0), d["head"]))
			out.append(_p("box", Vector3(0.5, 0.14, 0.12), Vector3(0, 1.64, -0.34), d["visor"]))
		"hood":
			out.append(_p("prism", Vector3(0.78, 0.66, 0.66), Vector3(0, 1.62, 0.02), d["head"]))
			out.append(_p("box", Vector3(0.4, 0.12, 0.1), Vector3(0, 1.52, -0.3), d["visor"]))
		"round":
			out.append(_p("sphere", Vector3(0.36, 0, 0), Vector3(0, 1.58, 0), d["head"]))
			out.append(_p("box", Vector3(0.42, 0.12, 0.1), Vector3(0, 1.6, -0.32), d["visor"]))
		_:
			out.append(_p("box", Vector3(0.62, 0.42, 0.5), Vector3(0, 1.55, 0), d["head"]))
			out.append(_p("box", Vector3(0.5, 0.14, 0.12), Vector3(0, 1.58, -0.26), d["visor"]))
	match String(d["pack_shape"]):
		"box":
			out.append(_p("box", Vector3(0.36, 0.5, 0.18), Vector3(0, 1.05, 0.32), d["pack"]))
		"tank":
			out.append(_p("cyl", Vector3(0.16, 0.62, 0), Vector3(0, 1.08, 0.36), d["pack"]))
		"fin":
			out.append(_p("prism", Vector3(0.42, 0.7, 0.16), Vector3(0, 1.18, 0.34), d["pack"]))
		"wide":
			out.append(_p("box", Vector3(0.62, 0.46, 0.2), Vector3(0, 1.08, 0.34), d["pack"]))
		"glitch":
			out.append(_p("box", Vector3(0.36, 0.2, 0.18), Vector3(0.1, 1.22, 0.32), d["pack"]))
			out.append(_p("box", Vector3(0.36, 0.2, 0.18), Vector3(-0.1, 0.9, 0.36), d["pack"]))
	return out


static func _p(m: String, s: Vector3, p: Vector3, c: Color) -> Dictionary:
	return {"m": m, "s": s, "p": p, "c": c}
