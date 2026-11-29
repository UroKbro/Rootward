extends Node
## Run state, autoloaded as `Game`. Holds the scanned folder tree, the run path
## (deepest start dir first, root last), cached floors, flavor text and score.
## The logic here never touches the scene tree except in the goto_* helpers, so it
## is unit-testable (tests/test_game_state.gd).

const Scanner := preload("res://scripts/world/scanner.gd")
const Digest := preload("res://scripts/world/digest.gd")
const Bible := preload("res://scripts/world/bible.gd")
const Floorgen := preload("res://scripts/world/floorgen.gd")
const Loadout := preload("res://scripts/upgrades/loadout.gd")
const StyleRank := preload("res://scripts/world/style_rank.gd")
const Talents := preload("res://scripts/meta/talents.gd")
const ForgeMath := preload("res://scripts/world/forge_math.gd")
const StageScore := preload("res://scripts/world/stage_score.gd")
const Story := preload("res://scripts/world/story.gd")
const Records := preload("res://scripts/world/records.gd")

const MENU_SCENE := "res://scenes/boot.tscn"
const LOADING_SCENE := "res://scenes/loading.tscn"
const GAME_SCENE := "res://scenes/game.tscn"
const MAX_RECENT := 5
const UNLOCK_RATIO := 0.7

const RECENT_CFG_DEFAULT := "user://recent.cfg"
var recent_cfg_path := RECENT_CFG_DEFAULT
## Best run per folder. Tests point this at a temp file; shots mode never saves records.
var records_path := "user://records.cfg"

var root_path := ""
var tree: Dictionary = {}
## Array of dir nodes: index 0 = deepest start dir, last = the chosen root.
var run_path: Array = []
var floor_index := 0
## floor index -> generated floor dict (Floorgen.generate).
var floors: Dictionary = {}
## Flavor text (see world/bible.gd). begin_run() sets the folder-name stub; the loading screen replaces
## it with the validated model or template story via apply_story().
var bible: Dictionary = {}
var score := 0
var best_combo := 0
## Data shards collected this run (the HUD's diamond counter).
var shard_count := 0
## Run timer (seconds): starts at begin_run, runs across floors; game_world only ticks it while
## the floor is live (not paused, not on a pick screen, not on the loading screen).
var run_time := 0.0
## Style rank (scripts/world/style_rank.gd): its meter and PTS carry across the run's floors.
var style := StyleRank.new()
## HIDE HUD toggle (H / pad Select), kept across floors.
var hud_hidden := false
## Weapons (scripts/weapons.gd): owned ids and ammo/energy carry across floors, reset per run.
var owned_weapons: Array = ["ping"]
var weapon_ammo := {"scatter": 0.0, "pipe": 0.0, "compress": 0.0}
var current_weapon := "ping"
## Items, charms, abilities and melee (scripts/upgrades/loadout.gd): reset every run like owned weapons.
var loadout := Loadout.new()
## Gold Scrap ($) carried this run: reset in begin_run, dropped by kills, chests and bosses, spent at the Floor Forge.
## Always add through add_gold() so STYLE DIVIDEND applies.
var gold := 0
var gold_carry := 0.0 ## fractional STYLE DIVIDEND not yet paid; reset per run
## Floor Forge upgrades bought this run: weapon id -> {alt, element, cap} (scripts/world/forge_math.gd). Reset per run.
var forge := {}
## The selected cosmetics for this run ({"skin", "tint", "crosshair"} ids), read from Profile at run start.
var cosmetics := {"skin": "default", "tint": "stock", "crosshair": "cross"}
var bits_awarded := false
## Stage scoring (scripts/world/stage_score.gd): one result per cleared floor, in order. Reset per run.
var stage_results: Array = []
var secrets := 0 ## secrets found this run (no secrets system yet: add_secret() is the hook)
## Per-floor counters, reset by begin_floor_stats() when a floor starts.
var floor_time := 0.0
var floor_gold := 0
var floor_secrets := 0
var floor_style_start := 0
var run_seed := 0
## "idle" | "running" | "victory" | "defeat"
var state := "idle"
var last_result: Dictionary = {}
var recent_folders: Array = []

## Loading-screen handoff: when true, the loading screen scans `root_path` first.
var needs_scan := false
## Command-line automation (parsed in _ready).
var autostart_path := ""
var shots_dir := ""
## --floor=N: start the next new run at floor index N (automation, e.g. to reach a boss floor).
var start_floor := 0
## The start screen shows once per launch; going back to the menu after a run skips it.
var title_seen := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autostart="):
			autostart_path = a.substr("--autostart=".length())
		elif a.begins_with("--shots="):
			shots_dir = a.substr("--shots=".length())
		elif a.begins_with("--floor="):
			start_floor = maxi(0, int(a.substr("--floor=".length())))
	load_recent()


# ------------------------------------------------------------------ run logic

## Synchronous: scan + set up the run. The loading screen does the same in steps
## (scan in a thread, then begin_run()).
func start_run(path: String) -> void:
	var p := path.simplify_path()
	begin_run(p, Scanner.scan(p))


func begin_run(path: String, scanned_tree: Dictionary) -> void:
	root_path = path
	tree = scanned_tree
	run_path = Scanner.pick_start_path(tree)
	run_seed = Digest.seed_for(path)
	floor_index = 0
	floors = {}
	score = 0
	best_combo = 0
	shard_count = 0
	run_time = 0.0
	style = StyleRank.new()
	reset_weapons()
	loadout = Loadout.new()
	gold = 0
	gold_carry = 0.0
	forge = {}
	bits_awarded = false
	stage_results = []
	secrets = 0
	begin_floor_stats()
	var prof := _profile()
	if prof != null:
		loadout.apply_talents(prof.effects())
		cosmetics = prof.cosmetics()
	state = "running"
	last_result = {}
	bible = default_bible()
	add_recent(path)


## The Profile autoload, or null outside the scene tree (unit tests), so tests never touch the real save.
func _profile() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/Profile")


## Records a game event with the profile (floor / boss / combo / win). Returns names of newly unlocked skins' achievements.
func record_event(kind: String, value := 0) -> Array:
	var prof := _profile()
	if prof == null:
		return []
	return prof.record_event(kind, value)


## Gold Scrap multiplier right now: STYLE DIVIDEND by the current style rank (1.0 without the talent).
func gold_scrap_mult() -> float:
	return Talents.dividend_mult(loadout.fx, style.rank_id())


## Every Gold Scrap drop goes through here. Returns the gold actually added.
## The STYLE DIVIDEND bonus of each coin is carried as a fraction and paid once it adds up to a whole $,
## so 1 $ coins are not rounded away.
func add_gold(base: int) -> int:
	var total := base * gold_scrap_mult() + gold_carry
	var n := int(floor(total + 0.0001))
	gold_carry = maxf(total - float(n), 0.0)
	gold += n
	floor_gold += n
	return n


## Secrets hook: no secrets system exists yet. Whatever adds one calls this; SECRETS shows up on the
## results card only once it is non-zero.
func add_secret(n := 1) -> void:
	secrets += n
	floor_secrets += n


## A floor starts: its timer, gold, secrets and style baseline begin at zero.
func begin_floor_stats() -> void:
	floor_time = 0.0
	floor_gold = 0
	floor_secrets = 0
	floor_style_start = style.total


## Style points earned on this floor (the style meter's PTS since the floor started).
func floor_style() -> int:
	return maxi(style.total - floor_style_start, 0)


## Scores the floor that was just cleared and stores it. `counts`: {kills, shards, damage, melee_kills, quota}.
## Returns StageScore.compute()'s dict plus "floor" (index) and "name".
func record_stage(counts: Dictionary) -> Dictionary:
	var stats := counts.duplicate()
	stats["style"] = floor_style()
	stats["time"] = floor_time
	stats["secrets"] = floor_secrets
	var res := StageScore.compute(stats)
	res["floor"] = floor_index
	res["name"] = floor_name(floor_index)
	res["gold"] = floor_gold
	stage_results.append(res)
	return res


func run_total() -> int:
	return StageScore.run_total(stage_results)


func _records_on() -> bool:
	return is_inside_tree() and shots_dir == ""


## Saves the finished run as this folder's record when it is the best so far. Returns Records.submit()'s dict.
func submit_record() -> Dictionary:
	var run := {"total": run_total(), "grade": StageScore.run_grade(stage_results), "floors": stage_results.size(),
		"time": run_time, "victory": state == "victory"}
	return Records.new(records_path).submit(root_path, run)


## The forge upgrades bought for weapon `id` ({alt, element, cap}).
func forge_state(id: String) -> Dictionary:
	return ForgeMath.state_of(forge, id)


## Buys a forge offer with gold. True when it went through.
func buy_forge(offer: Dictionary) -> bool:
	var r := ForgeMath.buy(gold, forge, offer)
	if r["ok"]:
		gold = r["gold"]
		forge = r["forge"]
	return r["ok"]


func reset_weapons() -> void:
	owned_weapons = ["ping"]
	weapon_ammo = {"scatter": 0.0, "pipe": 0.0, "compress": 0.0}
	current_weapon = "ping"


## Consumes --floor=N once (the loading screen calls it after begin_run).
func apply_start_floor() -> void:
	if run_path.is_empty():
		start_floor = 0
		return
	if start_floor == 0 and not shots_dir.is_empty():
		# Screenshot mode lands on the first boss floor (index 2, else the root) so the boss shots exist.
		start_floor = mini(2, run_path.size() - 1)
	if start_floor > 0:
		floor_index = clampi(start_floor, 0, run_path.size() - 1)
	start_floor = 0


## Same folder again, without rescanning.
func retry_run() -> void:
	var b := bible
	begin_run(root_path, tree)
	if not b.is_empty():
		bible = b


func run_length() -> int:
	return run_path.size()


func current_dir() -> Dictionary:
	return run_path[floor_index]


func current_floor() -> Dictionary:
	return floor_at(floor_index)


## Pure and thread-safe for a given index (the loading screen calls it off the main thread).
func floor_at(i: int) -> Dictionary:
	if floors.has(i):
		return floors[i]
	var dir: Dictionary = run_path[i]
	var f := Floorgen.generate(dir, i, run_length(), Digest.seed_for(String(dir["path"])))
	floors[i] = f
	return f


## true if there is a next floor; false when the root floor was cleared (victory).
func advance_floor() -> bool:
	if state != "running":
		return false
	if floor_index + 1 >= run_length():
		end_run(true)
		return false
	floor_index += 1
	return true


func end_run(victory: bool) -> void:
	state = "victory" if victory else "defeat"
	last_result = {
		"victory": victory,
		"score": score,
		"best_combo": best_combo,
		"floor_reached": floor_index + 1,
		"floors_total": run_length(),
		"floor_name": floor_name(floor_index),
		"bits": 0,
		"unlocked": [],
		"stages": stage_results.duplicate(),
		"run_total": run_total(),
		"run_grade": StageScore.run_grade(stage_results),
		"run_time": run_time,
		"secrets": secrets,
		"ending": Story.ending(bible) if victory else "",
		"record": {"new_best": false, "previous": 0, "best": 0},
	}
	_award_run_bits(victory) # first: a records problem must never cost the player the payout
	if _records_on():
		last_result["record"] = submit_record()


## Bits = score / 100 (+BITS talent), paid once per run; also records the "win" achievement.
func _award_run_bits(victory: bool) -> void:
	if bits_awarded:
		return
	bits_awarded = true
	var bits := Talents.bits_for(score, float(loadout.fx.get("bits_mult", 1.0)))
	last_result["bits"] = bits
	var prof := _profile()
	if prof == null:
		return
	prof.award_run(bits)
	var got: Array = record_event("floor", floor_index + 1)
	if victory:
		got.append_array(record_event("win"))
	last_result["unlocked"] = got


func tick_run_time(delta: float) -> void:
	if state == "running":
		run_time += delta
		floor_time += delta


## "mm:ss.cc" (capped at 99:59.99), fixed width for the HUD timer.
static func format_run_time(t: float) -> String:
	var cs := clampi(int(floor(t * 100.0)), 0, 99 * 6000 + 5999)
	return "%02d:%02d.%02d" % [floori(cs / 6000.0), floori(cs / 100.0) % 60, cs % 100]


static func kills_needed(enemy_count: int) -> int:
	return int(ceil(UNLOCK_RATIO * enemy_count - 0.0001))


# ------------------------------------------------------------------ flavor text

static func display_name(dir: Dictionary) -> String:
	if dir.get("hidden", false):
		return "HIDDEN"
	return String(dir["name"]).to_upper()


func default_bible() -> Dictionary:
	return default_bible_for(run_path)


func default_bible_for(path_nodes: Array) -> Dictionary:
	var floor_entries: Array = []
	for d in path_nodes:
		floor_entries.append({"name": display_name(d)})
	var world := "ROOTWARD"
	if not path_nodes.is_empty():
		world = display_name(path_nodes[path_nodes.size() - 1])
	return {"world_name": world, "floors": floor_entries}


## Digest of the run for the story prompt (hidden names already masked).
func digest() -> Dictionary:
	return Digest.summarize(tree, run_path)


## Installs the story: `raw` is the model's parsed JSON, or null for the offline template. Either way it is
## validated/filled by Bible.validate, so the bible is always complete. source = "model" | "offline".
func apply_story(raw: Variant, model := "") -> void:
	bible = Bible.validate(raw, digest(), run_seed)
	bible["source"] = "model" if raw != null else "offline"
	bible["model"] = model if raw != null else ""


func floor_name(i: int) -> String:
	var fl: Array = bible.get("floors", [])
	if i >= 0 and i < fl.size():
		return String(fl[i].get("name", ""))
	if i >= 0 and i < run_path.size():
		return display_name(run_path[i])
	return ""


## Real folder name for floor i (masked when hidden), shown beside the story name in the HUD.
func folder_name(i: int) -> String:
	if i >= 0 and i < run_path.size():
		return display_name(run_path[i])
	return ""


## Boss name, title and intro line for floor i: from the bible's bosses entry for that floor (or the older
## floors[i].boss form), else "<DIRNAME> WARDEN" / "KEEPER OF N FILES" (N = files in the subtree).
func boss_info(i: int) -> Dictionary:
	var entry: Dictionary = {}
	for b in bible.get("bosses", []):
		if b is Dictionary and int(b.get("floor", -1)) == i:
			entry = b
			break
	var fl: Array = bible.get("floors", [])
	if entry.is_empty() and i >= 0 and i < fl.size() and fl[i].get("boss") is Dictionary:
		entry = fl[i]["boss"]
	var dname := "ROOT"
	var files := 0
	if i >= 0 and i < run_path.size():
		dname = display_name(run_path[i])
		files = int(run_path[i].get("subtree_files", run_path[i].get("file_count", 0)))
	return {
		"name": String(entry.get("name", "%s WARDEN" % dname)).to_upper(),
		"title": String(entry.get("title", "KEEPER OF %d FILES" % files)).to_upper(),
		"intro": String(entry.get("intro", "")),
		"taunt": Story.taunt(bible, i, i == run_length() - 1),
	}


## The story beat for floor i (bible text, or an offline line when the bible has none).
func floor_beat(i: int) -> String:
	return Story.beat(bible, i, run_length())


func story_intro() -> String:
	return Story.intro(bible)


func floor_label() -> String:
	return "FLOOR %d/%d  %s" % [floor_index + 1, run_length(), floor_name(floor_index)]


# ------------------------------------------------------------------ recent folders

func load_recent() -> void:
	recent_folders = []
	var cfg := ConfigFile.new()
	if cfg.load(recent_cfg_path) != OK:
		return
	var arr = cfg.get_value("recent", "folders", [])
	if arr is Array:
		for p in arr:
			if p is String and recent_folders.size() < MAX_RECENT:
				recent_folders.append(p)


func add_recent(path: String) -> void:
	recent_folders.erase(path)
	recent_folders.push_front(path)
	while recent_folders.size() > MAX_RECENT:
		recent_folders.pop_back()
	if not is_inside_tree() and recent_cfg_path == RECENT_CFG_DEFAULT:
		return # a detached instance (a test) never writes the real recent file
	if shots_dir != "":
		return # screenshot mode never writes the real recent-folders file
	var cfg := ConfigFile.new()
	cfg.set_value("recent", "folders", recent_folders)
	cfg.save(recent_cfg_path)


# ------------------------------------------------------------------ scene flow

## From the menu: remember the folder and let the loading screen scan it.
func request_run(path: String) -> void:
	root_path = path.simplify_path()
	if root_path.length() > 1 and root_path.ends_with("/"):
		root_path = root_path.left(-1)
	needs_scan = true
	get_tree().change_scene_to_file.call_deferred(LOADING_SCENE)


func goto_loading() -> void:
	needs_scan = false
	get_tree().change_scene_to_file.call_deferred(LOADING_SCENE)


func goto_game() -> void:
	get_tree().change_scene_to_file.call_deferred(GAME_SCENE)


func goto_menu() -> void:
	state = "idle"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file.call_deferred(MENU_SCENE)


# ------------------------------------------------------------------ screenshots

## Saves the current frame as <shots_dir>/<file_name> and prints a SHOT line.
func save_shot(file_name: String) -> void:
	DirAccess.make_dir_recursive_absolute(shots_dir)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := shots_dir.path_join(file_name)
	img.save_png(path)
	print("SHOT ", path, "  fps=", Engine.get_frames_per_second())
