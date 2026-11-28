extends Node
## Run state, autoloaded as `Game`. Holds the scanned folder tree, the run path
## (deepest start dir first, root last), cached floors, flavor text and score.
## The logic here never touches the scene tree except in the goto_* helpers, so it
## is unit-testable (tests/test_game_state.gd).

const Scanner := preload("res://scripts/world/scanner.gd")
const Digest := preload("res://scripts/world/digest.gd")
const Floorgen := preload("res://scripts/world/floorgen.gd")

const MENU_SCENE := "res://scenes/boot.tscn"
const LOADING_SCENE := "res://scenes/loading.tscn"
const GAME_SCENE := "res://scenes/game.tscn"
const MAX_RECENT := 5
const UNLOCK_RATIO := 0.7

var recent_cfg_path := "user://recent.cfg"

var root_path := ""
var tree: Dictionary = {}
## Array of dir nodes: index 0 = deepest start dir, last = the chosen root.
var run_path: Array = []
var floor_index := 0
## floor index -> generated floor dict (Floorgen.generate).
var floors: Dictionary = {}
## Flavor text. Task 7 fills it from the local model; default_bible() is the offline stub.
var bible: Dictionary = {}
var score := 0
var best_combo := 0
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


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autostart="):
			autostart_path = a.substr("--autostart=".length())
		elif a.begins_with("--shots="):
			shots_dir = a.substr("--shots=".length())
	load_recent()


# ------------------------------------------------------------------ run logic

## Synchronous: scan + set up the run. The loading screen does the same in steps
## (scan in a thread, then begin_run()).
func start_run(path: String) -> void:
	var p := path.simplify_path()
	begin_run(p, Scanner.scan(p))
	generate_bible()


func begin_run(path: String, scanned_tree: Dictionary) -> void:
	root_path = path
	tree = scanned_tree
	run_path = Scanner.pick_start_path(tree)
	run_seed = Digest.seed_for(path)
	floor_index = 0
	floors = {}
	score = 0
	best_combo = 0
	state = "running"
	last_result = {}
	bible = default_bible()
	add_recent(path)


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
	}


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


## Hook for Task 7 (local model writes the story). Offline default for now.
func generate_bible() -> void:
	bible = default_bible()


func floor_name(i: int) -> String:
	var fl: Array = bible.get("floors", [])
	if i >= 0 and i < fl.size():
		return String(fl[i].get("name", ""))
	if i >= 0 and i < run_path.size():
		return display_name(run_path[i])
	return ""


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
	print("SHOT ", path)
