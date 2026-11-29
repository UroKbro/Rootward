extends RefCounted

const T := preload("res://tests/t.gd")
const GameState := preload("res://scripts/game_state.gd")
const Scanner := preload("res://scripts/world/scanner.gd")

const ROOT := "/tmp/rootward_gs_fixture"
const RECENT := "user://test_recent.cfg"


func _mk(rel: String) -> void:
	var p := ROOT.path_join(rel)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("x")
	f.close()


func _rm(p: String) -> void:
	if not DirAccess.dir_exists_absolute(p):
		return
	var d := DirAccess.open(p)
	d.include_hidden = true
	for f in d.get_files():
		DirAccess.remove_absolute(p.path_join(f))
	for s in d.get_directories():
		_rm(p.path_join(s))
	DirAccess.remove_absolute(p)


## root/ (a.txt) -> src/ (2 files) -> deep/ (3 files); docs/ (1 file); .cache/ (hidden, 1 file)
func _fixture() -> void:
	_rm(ROOT)
	_mk("a.txt")
	_mk("docs/readme.md")
	_mk("src/main.gd")
	_mk("src/util.gd")
	_mk("src/deep/x.gd")
	_mk("src/deep/y.gd")
	_mk("src/deep/z.gd")
	_mk(".cache/c.bin")


func _game() -> Node:
	var g: Node = GameState.new()
	g.recent_cfg_path = RECENT
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECENT))
	g.load_recent()
	return g


func test_start_run_builds_run_path_deepest_first() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	T.eq(g.root_path, ROOT, "root_path")
	T.eq(g.state, "running", "state")
	T.eq(g.run_length(), 3, "deep, src, root")
	T.eq(String(g.run_path[0]["name"]), "deep", "start at the deepest dir")
	T.eq(String(g.run_path[1]["name"]), "src", "then the parent")
	T.eq(String(g.run_path[2]["path"]), ROOT, "end at the root")
	T.eq(g.floor_index, 0, "floor 0")
	T.ok(g.tree.has("dirs"), "tree stored")
	T.eq(g.score, 0, "score reset")
	T.eq(g.best_combo, 0, "best combo reset")
	T.ok(g.run_seed != 0, "run seed set")
	g.free()


func test_current_floor_is_generated_and_cached() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	var f: Dictionary = g.current_floor()
	T.ok(f.has("map") and f.has("spawn") and f.has("exit") and f.has("enemy_count"), "floor dict")
	T.ok(g.floors.has(0), "cached by index")
	T.ok(is_same(g.current_floor(), f), "second call returns the cached dict")
	var g2 := _game()
	g2.start_run(ROOT)
	T.eq(g2.current_floor()["map"], f["map"], "same folder, same layout")
	g2.free()
	g.free()


func test_advance_floor_to_victory() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	g.score = 1234
	g.best_combo = 7
	T.eq(g.advance_floor(), true, "to src")
	T.eq(g.floor_index, 1, "index 1")
	T.eq(g.score, 1234, "score persists across floors")
	T.eq(g.advance_floor(), true, "to root")
	T.eq(g.floor_index, 2, "index 2")
	T.eq(g.current_floor()["is_boss"], true, "root floor is a boss floor")
	T.eq(g.state, "running", "still running on the root floor")
	T.eq(g.advance_floor(), false, "clearing root ends the run")
	T.eq(g.state, "victory", "victory")
	T.eq(g.last_result["victory"], true, "result victory")
	T.eq(g.last_result["score"], 1234, "result score")
	T.eq(g.last_result["best_combo"], 7, "result combo")
	T.eq(g.last_result["floor_reached"], 3, "reached all floors")
	T.eq(g.advance_floor(), false, "no advancing after the run is over")
	g.free()


func test_end_run_defeat_and_retry() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	g.advance_floor()
	g.score = 50
	g.end_run(false)
	T.eq(g.state, "defeat", "defeat")
	T.eq(g.last_result["victory"], false, "result")
	T.eq(g.last_result["floor_reached"], 2, "floor reached is 1-based")
	T.eq(g.last_result["floors_total"], 3, "total")
	g.retry_run()
	T.eq(g.state, "running", "retry restarts")
	T.eq(g.floor_index, 0, "retry from the start")
	T.eq(g.score, 0, "retry resets score")
	T.eq(g.run_length(), 3, "same run")
	g.free()


func test_default_bible_floor_names() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	T.eq(g.floor_name(0), "DEEP", "dir name uppercased")
	T.eq(g.floor_name(1), "SRC", "src")
	T.eq(g.floor_name(2), ROOT.get_file().to_upper(), "root")
	T.eq(g.floor_label(), "FLOOR 1/3  DEEP", "HUD label")
	var hidden := {"name": ".cache", "path": ROOT + "/.cache", "hidden": true, "dirs": [], "files": [],
		"file_count": 1, "subtree_files": 1, "depth": 1, "is_dir": true, "truncated": false, "links": 0}
	var b: Dictionary = g.default_bible_for([hidden])
	T.eq(String(b["floors"][0]["name"]), "HIDDEN", "hidden dirs never show their name")
	g.free()


func test_hidden_start_dir_is_hidden_in_label() -> void:
	_rm(ROOT)
	_mk(".stash/one.txt")
	_mk(".stash/two.txt")
	var g := _game()
	g.start_run(ROOT)
	T.eq(g.run_length(), 2, "hidden dir is still a floor")
	T.eq(g.floor_name(0), "HIDDEN", "hidden name")
	g.free()


func test_recent_folders_persist_max_five() -> void:
	var g := _game()
	for i in 7:
		g.add_recent("/tmp/folder_%d" % i)
	g.add_recent("/tmp/folder_3")
	T.eq(g.recent_folders.size(), 5, "max 5")
	T.eq(g.recent_folders[0], "/tmp/folder_3", "most recent first, deduped")
	T.eq(g.recent_folders[1], "/tmp/folder_6", "then the rest")
	var g2 := _game_keep()
	T.eq(g2.recent_folders, g.recent_folders, "persisted in the cfg")
	g2.free()
	g.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECENT))


func _game_keep() -> Node:
	var g: Node = GameState.new()
	g.recent_cfg_path = RECENT
	g.load_recent()
	return g


func test_start_run_adds_recent() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	T.eq(g.recent_folders, [ROOT], "start_run remembers the folder")
	g.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECENT))


func test_kills_needed() -> void:
	T.eq(GameState.kills_needed(10), 7, "70% of 10")
	T.eq(GameState.kills_needed(4), 3, "ceil(2.8)")
	T.eq(GameState.kills_needed(18), 13, "ceil(12.6)")
	T.eq(GameState.kills_needed(0), 0, "none")


func test_single_dir_run() -> void:
	_rm(ROOT)
	_mk("only.txt")
	var g := _game()
	g.start_run(ROOT)
	T.eq(g.run_length(), 1, "root only")
	T.eq(g.current_floor()["is_boss"], true, "final floor is a boss floor")
	T.eq(g.advance_floor(), false, "victory straight away")
	g.free()
	_rm(ROOT)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECENT))


func test_dot_named_root_display_name_is_hidden() -> void:
	var p := "/tmp/.rootward_gs_dot_root"
	DirAccess.make_dir_recursive_absolute(p)
	var tree := Scanner.scan(p)
	T.eq(GameState.display_name(tree), "HIDDEN", "dot-named root masked")
	DirAccess.remove_absolute(p)


func test_boss_info_defaults_and_bible() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	var info: Dictionary = g.boss_info(0)
	T.eq(info["name"], "DEEP WARDEN", "default name from dir")
	T.eq(info["title"], "KEEPER OF 3 FILES", "default title from subtree files")
	g.bible["floors"][1]["boss"] = {"name": "THE COMPILER", "title": "LORD OF BUILDS"}
	T.eq(g.boss_info(1)["name"], "THE COMPILER", "bible name wins")
	T.eq(g.boss_info(1)["title"], "LORD OF BUILDS", "bible title wins")
	g.run_path[2]["hidden"] = true
	T.eq(g.boss_info(2)["name"], "HIDDEN WARDEN", "hidden dir masked")
	g.free()


func test_start_floor_applied_once() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	g.start_floor = 2
	g.apply_start_floor()
	T.eq(g.floor_index, 2, "jumped to floor 2")
	T.eq(g.start_floor, 0, "consumed")
	g.floor_index = 0
	g.start_floor = 99
	g.apply_start_floor()
	T.eq(g.floor_index, 2, "clamped to the root floor")
	g.free()


func test_run_timer_spans_floors_and_resets() -> void:
	_fixture()
	var g := _game()
	g.start_run(ROOT)
	T.near(g.run_time, 0.0, 0.0001, "timer starts at 0")
	g.tick_run_time(1.5)
	g.advance_floor()
	g.tick_run_time(2.25)
	T.near(g.run_time, 3.75, 0.0001, "keeps running across floors")
	g.style.add_event("kill", "ping")
	g.shard_count = 5
	g.retry_run()
	T.near(g.run_time, 0.0, 0.0001, "new run resets the timer")
	T.eq(g.shard_count, 0, "shard count resets")
	T.eq(g.style.total, 0, "style resets")
	g.end_run(false)
	g.tick_run_time(5.0)
	T.near(g.run_time, 0.0, 0.0001, "stopped once the run ended")
	g.free()


func test_format_run_time() -> void:
	T.eq(GameState.format_run_time(0.0), "00:00.00", "zero")
	T.eq(GameState.format_run_time(297.57), "04:57.57", "reference time")
	T.eq(GameState.format_run_time(61.019), "01:01.01", "centiseconds floor")
	T.eq(GameState.format_run_time(99999.0), "99:59.99", "caps")
