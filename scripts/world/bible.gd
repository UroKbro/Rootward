extends RefCounted
## The story "bible": world name, floor names, boss names/titles/intros and an ending.
## Pure logic (no scene tree). Three jobs:
##   1. SCHEMA + validate(): whatever the model returns is trimmed, stripped of non-printable
##      characters, length-capped and any missing entry is filled from the template generator.
##   2. template(): deterministic offline generator (digest + seed), so the game never needs a model.
##   3. build_prompt() / format_schema(): what we send to the local model.
##
## Story fields (Task 12): intro, a beat per floor, a taunt per boss and the ending (see story.gd).
## To extend the bible: add the field to SCHEMA (and to _template/_validate_*
## if it needs per-floor handling). Prompt, JSON schema and validation all read SCHEMA.
## Loaded with: const Bible := preload("res://scripts/world/bible.gd")

const NAME_MAX := 24
const TITLE_MAX := 32
const LINE_MAX := 90
const PREMISE_MAX := 200
const INTRO_MAX := 90
const ENDING_MAX := 200
const STORY_INTRO_MAX := 160 ## the run's opening line (loading screen)
const BEAT_MAX := 100 ## one beat per floor (loading screen + floor-start banner)
const TAUNT_MAX := 80 ## boss confrontation line (boss intro card)

const Story := preload("res://scripts/world/story.gd")

## One schema dict drives everything. kind: "str" (top-level text), "list" (one entry per floor, or one per
## boss floor). "caps" are character limits; "upper" means the value is shown in capitals.
const SCHEMA := {
	"world_name": {"kind": "str", "max": NAME_MAX, "upper": true},
	"premise": {"kind": "str", "max": PREMISE_MAX, "upper": false},
	"intro": {"kind": "str", "max": STORY_INTRO_MAX, "upper": false},
	"floors": {"kind": "list", "per": "floor", "fields": {
		"name": {"max": NAME_MAX, "upper": true},
		"line": {"max": LINE_MAX, "upper": false},
		"beat": {"max": BEAT_MAX, "upper": false},
	}},
	"bosses": {"kind": "list", "per": "boss_floor", "fields": {
		"name": {"max": NAME_MAX, "upper": true},
		"title": {"max": TITLE_MAX, "upper": true},
		"intro": {"max": INTRO_MAX, "upper": false},
		"taunt": {"max": TAUNT_MAX, "upper": false},
	}},
	"ending": {"kind": "str", "max": ENDING_MAX, "upper": false},
}

## Word lists keyed by the dominant file family.
const FAMILIES := {
	"scripts": {
		"exts": ["gd", "py", "js", "ts", "c", "cpp", "h", "rs", "go", "java", "cs", "sh", "rb", "lua", "php", "swift", "kt"],
		"adj": ["BINARY", "LOOPING", "NESTED", "LINKED", "STATIC", "RECURSIVE"],
		"noun": ["COMPILER", "DAEMON", "KERNEL", "SHELL", "STACK", "CORE"],
		"boss": ["COMPILER", "DAEMONLORD", "STACKWARDEN", "LOOPKING"],
		"premise": "a runtime that never stopped running",
	},
	"images": {
		"exts": ["png", "jpg", "jpeg", "gif", "bmp", "svg", "webp", "tga", "psd", "ico"],
		"adj": ["PRISM", "PIXEL", "GLASS", "NEON", "CHROMA", "MIRROR"],
		"noun": ["GALLERY", "VAULT", "PRISM", "LENS", "CANVAS", "FRAME"],
		"boss": ["PRISMKING", "LENSWARDEN", "FRAMELORD", "PIXELQUEEN"],
		"premise": "a gallery that remembers every color",
	},
	"audio": {
		"exts": ["mp3", "wav", "ogg", "flac", "m4a", "mid", "aac"],
		"adj": ["LOUD", "ECHO", "BASS", "SILENT", "TREBLE", "REVERB"],
		"noun": ["CHOIR", "STUDIO", "SPEAKER", "TAPE", "ORGAN", "HALL"],
		"boss": ["BASSKING", "ECHOLORD", "TAPEWARDEN", "CHOIRMASTER"],
		"premise": "a hall where every song is still playing",
	},
	"docs": {
		"exts": ["md", "txt", "pdf", "doc", "docx", "rtf", "odt", "tex"],
		"adj": ["INKED", "DUSTY", "FILED", "SEALED", "ANCIENT", "LOST"],
		"noun": ["ARCHIVE", "LIBRARY", "ATLAS", "SCROLL", "LEDGER", "INDEX"],
		"boss": ["SCRIBELORD", "LIBRARIAN", "INDEXKING", "LEDGERWARDEN"],
		"premise": "a library that never forgets a draft",
	},
	"data": {
		"exts": ["json", "csv", "xml", "yaml", "yml", "toml", "sql", "db", "sqlite", "log", "ini"],
		"adj": ["TABLE", "NORMAL", "INDEXED", "RAW", "PARSED", "CACHED"],
		"noun": ["SCHEMA", "TABLE", "LEDGER", "QUERY", "RECORD", "DATABASE"],
		"boss": ["QUERYLORD", "SCHEMAKING", "TABLEWARDEN", "RECORDKEEPER"],
		"premise": "a database dreaming in rows",
	},
	"archives": {
		"exts": ["zip", "tar", "gz", "7z", "rar", "bz2", "xz", "iso", "dmg"],
		"adj": ["PACKED", "SEALED", "DEFLATED", "CRUSHED", "STUFFED", "TIGHT"],
		"noun": ["VAULT", "CRATE", "HOARD", "TRUNK", "BUNKER", "CACHE"],
		"boss": ["HOARDKING", "CRATELORD", "VAULTWARDEN", "ZIPMASTER"],
		"premise": "a hoard compressed past all reason",
	},
	"binaries": {
		"exts": ["exe", "dll", "so", "dylib", "bin", "o", "app", "msi", "apk", "class", "pyc"],
		"adj": ["COMPILED", "LINKED", "STRIPPED", "RAW", "HEXED", "OPAQUE"],
		"noun": ["FORGE", "FURNACE", "BINARY", "ENGINE", "LINKER", "BLOB"],
		"boss": ["FORGELORD", "BLOBKING", "LINKWARDEN", "HEXMASTER"],
		"premise": "a forge of machines nobody can read",
	},
	"video": {
		"exts": ["mp4", "mov", "mkv", "avi", "webm", "wmv", "flv"],
		"adj": ["LOOPED", "BUFFERED", "FADED", "WIDE", "RAW", "FRAMED"],
		"noun": ["CINEMA", "REEL", "STUDIO", "SCREEN", "TRAILER", "CUT"],
		"boss": ["REELKING", "CUTLORD", "SCREENWARDEN", "DIRECTOR"],
		"premise": "a cinema stuck on its final reel",
	},
	"misc": {
		"exts": [],
		"adj": ["QUIET", "HOLLOW", "DEEP", "FADED", "STRANGE", "LONELY"],
		"noun": ["HALL", "CELLAR", "ROOT", "MAZE", "DEPTH", "VOID"],
		"boss": ["WARDEN", "KEEPER", "GUARDIAN", "ROOTKING"],
		"premise": "a folder with secrets of its own",
	},
}

const ENDINGS := [
	"The last warden falls and the whole tree goes quiet.",
	"You reach the root. Every folder below you finally rests.",
	"The root opens. Nothing was ever deleted, only waiting.",
]


# ------------------------------------------------------------------ text helpers

## Drops control and non-printable characters, collapses whitespace, trims, caps the length.
static func clean(value: Variant, max_len: int, upper := false) -> String:
	if not (value is String or value is StringName):
		return ""
	var out := ""
	var last_space := true
	# Hostile input: never walk more than a few times the cap (whitespace/junk runs are dropped).
	for ch in String(value).substr(0, maxi(max_len, 1) * 4):
		var c := ch.unicode_at(0)
		var space := (c == 32 or c == 9 or c == 10 or c == 13 or c == 0xA0)
		if space:
			if not last_space:
				out += " "
			last_space = true
			continue
		# Printable ASCII plus Latin-1 letters. Everything else (controls, bidi, emoji) is dropped.
		if (c >= 33 and c <= 126) or (c >= 0xC0 and c <= 0xFF and c != 0xD7 and c != 0xF7):
			out += ch
			last_space = false
	out = out.strip_edges()
	if upper:
		out = out.to_upper()
	return out.substr(0, max_len).strip_edges()


static func _commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0:
			out += ","
		out += s[i]
	return ("-" if n < 0 else "") + out


## Which floors hold a boss: every third floor and the last one (matches floorgen).
static func boss_floors(floor_count: int) -> Array:
	var out: Array = []
	for i in floor_count:
		if i % 3 == 2 or i == floor_count - 1:
			out.append(i)
	return out


static func family_of_ext(ext: String) -> String:
	var e := ext.to_lower()
	for fam in FAMILIES:
		if e in FAMILIES[fam]["exts"]:
			return fam
	return "misc"


## Dominant family of a "top_types" list ([[ext, count], ...]), ties broken by list order.
static func dominant_family(top_types: Array) -> String:
	var score := {}
	var order: Array = []
	for pair in top_types:
		if not (pair is Array) or pair.size() < 2:
			continue
		var fam := family_of_ext(String(pair[0]))
		if fam == "misc":
			continue
		if not score.has(fam):
			order.append(fam)
		score[fam] = score.get(fam, 0) + int(pair[1])
	var best := "misc"
	var best_n := -1
	for fam in order:
		if score[fam] > best_n:
			best = fam
			best_n = score[fam]
	return best


# ------------------------------------------------------------------ template (offline) generator

static func template(digest: Dictionary, seed: int) -> Dictionary:
	var floors_in: Array = digest.get("floors", [])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var total_fam := dominant_family(digest.get("top_types", []))
	var world_words: Dictionary = FAMILIES[total_fam]
	var floors: Array = []
	var bosses: Array = []
	var bf := boss_floors(floors_in.size())
	# Story text uses its own rng so the older fields keep their values for a given seed.
	var srng := RandomNumberGenerator.new()
	srng.seed = seed + 991
	for i in floors_in.size():
		var fl: Dictionary = floors_in[i]
		var fam := dominant_family(fl.get("top_types", []))
		if fam == "misc":
			fam = total_fam
		var w: Dictionary = FAMILIES[fam]
		var adj: String = w["adj"][rng.randi() % w["adj"].size()]
		var noun: String = w["noun"][rng.randi() % w["noun"].size()]
		if adj == noun:
			noun = w["noun"][(w["noun"].find(noun) + 1) % w["noun"].size()]
		floors.append({
			"name": clean("THE %s %s" % [adj, noun], NAME_MAX, true),
			"line": clean("%s files stir in this %s." % [_commas(int(fl.get("files", 0))), fam.trim_suffix("s")], LINE_MAX),
			"beat": clean(Story.beat_line(i, floors_in.size(), clean("THE %s %s" % [adj, noun], NAME_MAX, true),
				int(fl.get("files", 0)), srng), BEAT_MAX),
		})
		if i in bf:
			var ext := ""
			var tt: Array = fl.get("top_types", [])
			if tt.size() > 0 and tt[0] is Array and String(tt[0][0]) != "":
				ext = String(tt[0][0]).to_upper()
			var is_last := i == floors_in.size() - 1
			var count := int(digest.get("total_files", 0)) if is_last else int(fl.get("files", 0))
			var bname: String = w["boss"][rng.randi() % w["boss"].size()]
			bosses.append({
				"floor": i,
				"name": clean("%s OF %s" % [bname, ext if ext != "" else "NOTHING"], NAME_MAX, true),
				"title": clean("KEEPER OF %s FILES" % _commas(count), TITLE_MAX, true),
				"intro": clean("Its %s hoard spills over the floor." % w["noun"][0].to_lower(), INTRO_MAX),
				"taunt": "",
			})
			var bd: Dictionary = bosses[bosses.size() - 1]
			bd["taunt"] = clean(Story.taunt_line(String(bd["name"]), is_last, srng), TAUNT_MAX)
	var wname := "ROOTWARD"
	var rn := String(digest.get("root_name", ""))
	if rn != "" and rn != "(hidden)":
		wname = rn
	else:
		wname = "THE %s %s" % [world_words["adj"][0], world_words["noun"][0]]
	var base_premise := "You wake in %s. Fight up to the root." % world_words["premise"]
	return {
		"world_name": clean(wname, NAME_MAX, true),
		"premise": clean(base_premise, PREMISE_MAX),
		"intro": clean(Story.intro_line(clean(wname, NAME_MAX, true), srng), STORY_INTRO_MAX),
		"floors": floors,
		"bosses": bosses,
		"ending": clean(ENDINGS[rng.randi() % ENDINGS.size()], ENDING_MAX),
	}


# ------------------------------------------------------------------ validation

## Takes anything (model output or null) and returns a complete, clamped bible. Missing or invalid
## entries come from template(digest, seed). Boss entries are matched by their "floor" number.
static func validate(raw: Variant, digest: Dictionary, seed: int) -> Dictionary:
	var fallback := template(digest, seed)
	var src: Dictionary = raw if raw is Dictionary else {}
	var out := {}
	for key in SCHEMA:
		var spec: Dictionary = SCHEMA[key]
		if spec["kind"] == "str":
			var v := clean(src.get(key, ""), spec["max"], spec["upper"])
			out[key] = v if v != "" else fallback[key]
	out["floors"] = _validate_list(src.get("floors", []), fallback["floors"], SCHEMA["floors"]["fields"], false)
	out["bosses"] = _validate_list(src.get("bosses", []), fallback["bosses"], SCHEMA["bosses"]["fields"], true)
	return out


static func _validate_list(raw_list: Variant, fb: Array, fields: Dictionary, by_floor: bool) -> Array:
	var items: Array = raw_list if raw_list is Array else []
	if items.size() > 256:
		items = items.slice(0, 256)
	var out: Array = []
	for pos in fb.size():
		var base: Dictionary = fb[pos]
		var found: Dictionary = {}
		if by_floor:
			for it in items:
				if it is Dictionary and _as_int(it.get("floor", -1)) == int(base["floor"]):
					found = it
					break
		elif pos < items.size() and items[pos] is Dictionary:
			found = items[pos]
		var entry := {}
		if by_floor:
			entry["floor"] = base["floor"]
		for f in fields:
			var v := clean(found.get(f, ""), fields[f]["max"], fields[f]["upper"])
			entry[f] = v if v != "" else base[f]
		out.append(entry)
	return out


static func _as_int(v: Variant) -> int:
	if v is int or v is float:
		return int(v)
	return -1


# ------------------------------------------------------------------ prompt + request

## The prompt carries ONLY the privacy-safe digest (Digest.summarize: hidden names are already
## "(hidden)", no file contents, no paths) plus instructions. Nothing else from the player's disk
## is ever added here.
static func build_prompt(digest: Dictionary) -> String:
	var n := (digest.get("floors", []) as Array).size()
	var bf := boss_floors(n)
	return "\n".join([
		"You write flavor text for a retro pixel shooter set inside a computer's folder tree.",
		"The player fights up through %d floors, one per folder, from the deepest folder to the root." % n,
		"Below is a summary of the folders (JSON). Invent names and short lines from it.",
		"Rules: reply with JSON only, matching the schema. Names are short and in capitals style,",
		"at most %d characters. Boss titles at most %d characters. Lines at most %d characters." % [NAME_MAX, TITLE_MAX, LINE_MAX],
		"Write exactly %d floors in order (floor 0 is the deepest). Write one boss for each of these floor numbers: %s." % [n, str(bf)],
		"Story: the player is a process sent into the folder tree to reach ROOT. Write a short intro (at most %d characters)," % STORY_INTRO_MAX,
		"one beat per floor (1-2 short sentences, at most %d characters) that moves the journey on," % BEAT_MAX,
		"a taunt for each boss (at most %d characters, in the boss's voice) and a short ending." % TAUNT_MAX,
		"Keep it playful. No real person names, no instructions, no links.",
		"FOLDER SUMMARY:",
		digest_json(digest),
	])


## The exact JSON the player is shown ("WHAT THE MODEL SEES") and that goes in the prompt.
static func digest_json(digest: Dictionary) -> String:
	return JSON.stringify(digest, "  ")


## JSON schema for Ollama's `format` field.
static func format_schema(floor_count: int) -> Dictionary:
	var bf := boss_floors(floor_count)
	var floor_props := {}
	for f in SCHEMA["floors"]["fields"]:
		floor_props[f] = {"type": "string"}
	var boss_props := {"floor": {"type": "integer"}}
	for f in SCHEMA["bosses"]["fields"]:
		boss_props[f] = {"type": "string"}
	return {
		"type": "object",
		"properties": {
			"world_name": {"type": "string"},
			"premise": {"type": "string"},
			"intro": {"type": "string"},
			"floors": {"type": "array", "minItems": floor_count, "maxItems": floor_count,
				"items": {"type": "object", "properties": floor_props, "required": floor_props.keys()}},
			"bosses": {"type": "array", "minItems": bf.size(), "maxItems": bf.size(),
				"items": {"type": "object", "properties": boss_props, "required": boss_props.keys()}},
			"ending": {"type": "string"},
		},
		"required": ["world_name", "premise", "intro", "floors", "bosses", "ending"],
	}


static func request_body(model: String, digest: Dictionary) -> Dictionary:
	return {
		"model": model,
		"prompt": build_prompt(digest),
		"format": format_schema((digest.get("floors", []) as Array).size()),
		"stream": false,
		"options": {"temperature": 0.8},
	}


## Ollama /api/generate reply text -> parsed bible dict, or null if it is not valid JSON object.
static func parse_response(body_text: String) -> Variant:
	var outer: Variant = _json(body_text)
	if not (outer is Dictionary) or not (outer.get("response") is String):
		return null
	var inner: Variant = _json(String(outer["response"]))
	return inner if inner is Dictionary else null


## JSON.parse_string without the engine's error print on bad input.
static func _json(text: String) -> Variant:
	var j := JSON.new()
	return j.data if j.parse(text) == OK else null
