extends RefCounted
## The player's meta profile (pure, no scene tree): bits, bought and earned unlocks, selected cosmetics,
## talent ranks and achievements. Saves to a ConfigFile at `path` (the Profile autoload uses user://profile.cfg;
## tests pass a temp path, so they never touch the real save). Loaded with
## const ProfileCore := preload("res://scripts/meta/profile_core.gd")

const Skins := preload("res://scripts/meta/skins.gd")
const Talents := preload("res://scripts/meta/talents.gd")
const CfgSafe := preload("res://scripts/world/cfg_safe.gd")

var path := ""
var bits := 0
## kind -> ids bought with bits (free items are always available)
var owned := {"skin": [], "tint": [], "crosshair": []}
var selected := Skins.DEFAULTS.duplicate()
var talents := {} ## talent id -> bought rank
var achievements := {} ## achievement id -> true
var runs := 0


func _init(save_path := "") -> void:
	path = save_path


# ------------------------------------------------------------------ cosmetics

func is_unlocked(kind: String, id: String) -> bool:
	var d := Skins.item(kind, id)
	if d.is_empty():
		return false
	var u: Dictionary = d["unlock"]
	match String(u["kind"]):
		"free": return true
		"ach": return achievements.has(u["ach"])
	return (owned[kind] as Array).has(id)


## {"ok": bool, "reason": String}. reason is "" on success, else a short plain line for the UI.
func buy(kind: String, id: String) -> Dictionary:
	var d := Skins.item(kind, id)
	if d.is_empty():
		return {"ok": false, "reason": "UNKNOWN"}
	if is_unlocked(kind, id):
		return {"ok": false, "reason": "ALREADY YOURS"}
	var u: Dictionary = d["unlock"]
	if String(u["kind"]) != "bits":
		return {"ok": false, "reason": "LOCKED: %s" % Skins.unlock_line(u)}
	var cost := int(u["cost"])
	if bits < cost:
		return {"ok": false, "reason": "NEED %d MORE BITS" % (cost - bits)}
	bits -= cost
	(owned[kind] as Array).append(id)
	return {"ok": true, "reason": ""}


func select(kind: String, id: String) -> bool:
	if not is_unlocked(kind, id):
		return false
	selected[kind] = id
	return true


# ------------------------------------------------------------------ talents

func talent_rank(id: String) -> int:
	return int(talents.get(id, 0))


func buy_talent(id: String) -> Dictionary:
	if Talents.get_talent(id).is_empty():
		return {"ok": false, "reason": "UNKNOWN"}
	var cost := Talents.next_cost(id, talent_rank(id))
	if cost < 0:
		return {"ok": false, "reason": "MAXED"}
	if bits < cost:
		return {"ok": false, "reason": "NEED %d MORE BITS" % (cost - bits)}
	bits -= cost
	talents[id] = talent_rank(id) + 1
	return {"ok": true, "reason": ""}


func effects() -> Dictionary:
	return Talents.effects(talents)


# ------------------------------------------------------------------ progress

func award_bits(n: int) -> void:
	bits += maxi(n, 0)


## Records a game event and returns the achievement ids it newly earned.
## kind: "floor" (value = floor number reached), "boss", "combo" (value = combo), "win".
func record_event(kind: String, value := 0) -> Array:
	var ach := ""
	match kind:
		"floor": ach = "floor5" if value >= 5 else ""
		"boss": ach = "boss"
		"combo": ach = "combo20" if value >= 20 else ""
		"win": ach = "win"
	if ach == "" or achievements.has(ach):
		return []
	achievements[ach] = true
	return [ach]


# ------------------------------------------------------------------ save / load

func save_file() -> bool:
	if path == "":
		return false
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "bits", bits)
	cfg.set_value("profile", "runs", runs)
	cfg.set_value("profile", "owned", owned)
	cfg.set_value("profile", "selected", selected)
	cfg.set_value("profile", "talents", talents)
	cfg.set_value("profile", "achievements", achievements.keys())
	return cfg.save(path) == OK


## Loads and sanitizes (unknown ids dropped, ranks clamped, selections must be unlocked).
## False when there is no file, leaving the defaults.
func load_file() -> bool:
	var cfg := ConfigFile.new()
	if path == "" or CfgSafe.load_or_backup(cfg, path) != OK:
		return false
	bits = maxi(0, CfgSafe.get_int(cfg, "profile", "bits", 0))
	runs = maxi(0, CfgSafe.get_int(cfg, "profile", "runs", 0))
	var o = cfg.get_value("profile", "owned", {})
	for kind in Skins.KINDS:
		owned[kind] = []
		if o is Dictionary and o.get(kind) is Array:
			for id in o[kind]:
				if id is String and not Skins.item(kind, id).is_empty() and not (owned[kind] as Array).has(id):
					(owned[kind] as Array).append(id)
	talents = {}
	var t = cfg.get_value("profile", "talents", {})
	if t is Dictionary:
		for id in t:
			if id is String and Talents.max_rank(id) > 0:
				var r := clampi(CfgSafe.to_int(t[id], 0), 0, Talents.max_rank(id))
				if r > 0:
					talents[id] = r
	achievements = {}
	var a = cfg.get_value("profile", "achievements", [])
	if a is Array:
		for id in a:
			if id is String and Skins.ACHIEVEMENTS.has(id):
				achievements[id] = true
	var s = cfg.get_value("profile", "selected", {})
	selected = Skins.DEFAULTS.duplicate()
	if s is Dictionary:
		for kind in Skins.KINDS:
			if s.get(kind) is String and is_unlocked(kind, s[kind]):
				selected[kind] = s[kind]
	return true
