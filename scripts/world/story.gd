extends RefCounted
## The run's story (pure, no scene tree). You are a process sent into a folder to reach ROOT.
## Two jobs:
##   1. Offline text generators (intro, a beat per floor, a boss taunt). Bible.template() uses them, so the
##      bible always has story text even without a model.
##   2. Readers over a bible dict (model output after Bible.validate, or an older stub bible without the story
##      fields): intro / beat / taunt / ending always return text, deterministic for the same bible.
## Loaded with: const Story := preload("res://scripts/world/story.gd")

const BANNER_LINE := 36 ## characters per banner line (a beat shows as 1-2 lines)
const TYPE_CPS := 45.0 ## typewriter speed on the loading screen, characters per second

const INTROS := [
	"A process wakes deep in %s. Somewhere above, ROOT is waiting.",
	"You are a stray process in %s. Climb every folder and reach ROOT.",
	"The scheduler dropped you into %s. The only way out is up to ROOT.",
]
const FIRST_BEATS := [
	"Process spawned in %s. The way up is full of locks.",
	"%s is the deepest folder. Nothing runs here by choice.",
	"You boot in %s. Every file here has noticed you.",
]
const MID_BEATS := [
	"%s hums with %s files. They do not want a visitor.",
	"Climb through %s. %s files are still running.",
	"%s smells of old caches. %s files watch the stairs.",
	"Another level up: %s. The signal to ROOT grows louder.",
]
const LAST_BEATS := [
	"%s at last. ROOT is one fight away.",
	"This is %s. The last lock before ROOT.",
]
const TAUNTS := [
	"NO PROCESS LEAVES %s.",
	"I AM THE LOCK ON THIS FOLDER.",
	"YOU WERE NEVER MEANT TO RUN HERE.",
	"TURN BACK, PROCESS. THIS IS MY CACHE.",
]
const FINAL_TAUNTS := [
	"ROOT BELONGS TO ME. KILL -9 ON YOU.",
	"YOU CAME FAR, PROCESS. NOT FAR ENOUGH.",
]


static func _pick(list: Array, rng: RandomNumberGenerator) -> String:
	return list[rng.randi() % list.size()]


static func _rng(seed: Variant) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = absi(hash(seed))
	return r


static func _commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0:
			out += ","
		out += s[i]
	return out


# ------------------------------------------------------------------ offline generators

static func intro_line(world: String, rng: RandomNumberGenerator) -> String:
	return _pick(INTROS, rng) % world


## i = floor index (0 = deepest), n = floors in the run. The first and last floors get their own lines.
static func beat_line(i: int, n: int, floor_name: String, files: int, rng: RandomNumberGenerator) -> String:
	if i <= 0:
		return _pick(FIRST_BEATS, rng) % floor_name
	if i >= n - 1:
		return _pick(LAST_BEATS, rng) % floor_name
	var tpl := _pick(MID_BEATS, rng)
	if tpl.count("%s") == 2:
		return tpl % [floor_name, _commas(files)]
	return tpl % floor_name


static func taunt_line(boss_name: String, is_final: bool, rng: RandomNumberGenerator) -> String:
	var tpl := _pick(FINAL_TAUNTS if is_final else TAUNTS, rng)
	return tpl % boss_name if tpl.contains("%s") else tpl


# ------------------------------------------------------------------ readers over a bible

static func _world(bible: Dictionary) -> String:
	var w := String(bible.get("world_name", ""))
	return w if w != "" else "ROOTWARD"


static func intro(bible: Dictionary) -> String:
	var t := String(bible.get("intro", ""))
	return t if t != "" else intro_line(_world(bible), _rng([_world(bible), "intro"]))


## The beat for floor i of n: bible text, else a deterministic offline line.
static func beat(bible: Dictionary, i: int, n: int) -> String:
	var fl: Array = bible.get("floors", [])
	var name := ""
	if i >= 0 and i < fl.size() and fl[i] is Dictionary:
		var t := String(fl[i].get("beat", ""))
		if t != "":
			return t
		name = String(fl[i].get("name", ""))
	if name == "":
		name = "FLOOR %d" % (i + 1)
	return beat_line(i, n, name, 0, _rng([_world(bible), "beat", i])).replace(" 0 files", " many files")


## Boss confrontation line for the boss on floor i (bible bosses entry matched by floor).
static func taunt(bible: Dictionary, i: int, is_final: bool) -> String:
	var bname := ""
	for b in bible.get("bosses", []):
		if b is Dictionary and int(b.get("floor", -1)) == i:
			var t := String(b.get("taunt", ""))
			if t != "":
				return t
			bname = String(b.get("name", ""))
	return taunt_line(bname if bname != "" else "ROOT", is_final, _rng([_world(bible), "taunt", i]))


static func ending(bible: Dictionary) -> String:
	var t := String(bible.get("ending", ""))
	return t if t != "" else "You reach the root. Every folder below you finally rests."


## The whole story in one dict: {"intro", "beats": [per floor], "taunts": {floor: text}, "ending"}.
static func build(bible: Dictionary, floor_count: int) -> Dictionary:
	var beats: Array = []
	for i in floor_count:
		beats.append(beat(bible, i, floor_count))
	var taunts := {}
	for b in bible.get("bosses", []):
		if b is Dictionary:
			var f := int(b.get("floor", -1))
			taunts[f] = taunt(bible, f, f == floor_count - 1)
	return {"intro": intro(bible), "beats": beats, "taunts": taunts, "ending": ending(bible)}


# ------------------------------------------------------------------ presentation helpers

## Word-wraps a beat into at most `max_lines` banner lines of about `width` characters (the rest is cut).
static func split_lines(text: String, width := BANNER_LINE, max_lines := 2) -> Array:
	var lines: Array = []
	var cur := ""
	for w in text.split(" ", false):
		if cur != "" and cur.length() + 1 + w.length() > width:
			lines.append(cur)
			cur = w
		else:
			cur = w if cur == "" else cur + " " + w
	if cur != "":
		lines.append(cur)
	if lines.size() > max_lines:
		lines = lines.slice(0, max_lines)
	return lines


## Typewriter: the part of `text` shown after t seconds.
static func typed(text: String, t: float, cps := TYPE_CPS) -> String:
	return text.substr(0, clampi(int(t * cps), 0, text.length()))
