extends RefCounted

const T := preload("res://tests/t.gd")
const StageScore := preload("res://scripts/world/stage_score.gd")
const HudInfo := preload("res://scripts/world/hud_info.gd")
const Records := preload("res://scripts/world/records.gd")
const GameState := preload("res://scripts/game_state.gd")

const REC := "/tmp/rootward_records_test.cfg"


func _line(res: Dictionary, id: String) -> Dictionary:
	for l in res["lines"]:
		if l["id"] == id:
			return l
	return {}


func test_par_matches_hud() -> void:
	T.near(StageScore.par_time(8), HudInfo.par_seconds(8), 0.0001, "one shared par function")
	T.near(StageScore.par_time(8), 93.0, 0.0001, "45 s + 6 s x 8")
	T.eq(StageScore.par_score(0), 800, "par score base")
	T.eq(StageScore.par_score(10), 1800, "par score per enemy")


func test_time_bonus() -> void:
	T.eq(StageScore.time_bonus(40.0, 93.0), 1060, "53 s under par x 20")
	T.eq(StageScore.time_bonus(93.0, 93.0), 0, "at par")
	T.eq(StageScore.time_bonus(200.0, 93.0), 0, "over par never negative")


func test_lines_and_total() -> void:
	var res := StageScore.compute({"style": 300, "time": 60.0, "quota": 8, "kills": 10, "shards": 12, "damage": 0, "melee_kills": 2, "secrets": 0})
	T.eq(_line(res, "style")["value"], 300, "style passes through")
	T.eq(_line(res, "time")["value"], 660, "(93-60) x 20")
	T.eq(_line(res, "kills")["value"], 100, "10 kills x 10")
	T.eq(_line(res, "shards")["value"], 60, "12 shards x 5")
	T.eq(_line(res, "nohit")["value"], 500, "no damage -> +500")
	T.eq(_line(res, "melee")["value"], 50, "2 melee x 25")
	T.ok(_line(res, "secrets").is_empty(), "SECRETS hidden at zero")
	T.eq(res["total"], 300 + 660 + 100 + 60 + 500 + 50, "total is the sum")
	var hit := StageScore.compute({"style": 0, "time": 999.0, "quota": 8, "damage": 7})
	T.eq(_line(hit, "nohit")["value"], 0, "damage taken -> no bonus")
	T.eq(hit["total"], 0, "empty floor scores 0")
	var sec := StageScore.compute({"quota": 8, "secrets": 2, "time": 999.0, "damage": 1})
	T.eq(_line(sec, "secrets")["value"], 500, "secrets x 250 shown when non-zero")


func test_grades() -> void:
	T.eq(StageScore.grade_for(1800, 1800), "B", "par itself is a B")
	T.eq(StageScore.grade_for(2700, 1800), "S", "150% is S")
	T.eq(StageScore.grade_for(1980, 1800), "A", "110% is A")
	T.eq(StageScore.grade_for(1440, 1800), "B", "80% is B")
	T.eq(StageScore.grade_for(900, 1800), "C", "50% is C")
	T.eq(StageScore.grade_for(899, 1800), "D", "below 50% is D")
	T.eq(StageScore.grade_for(0, 0), "D", "zero par does not divide by zero")
	T.eq(StageScore.grade_for(99999, 0), "S", "huge over tiny par")


func test_run_total_and_grade() -> void:
	var stages := [{"total": 1000, "par_score": 1000}, {"total": 2000, "par_score": 1500}]
	T.eq(StageScore.run_total(stages), 3000, "sum")
	T.eq(StageScore.run_grade(stages), "A", "3000/2500 = 120%")
	T.eq(StageScore.run_total([]), 0, "empty run")


func test_records_best_per_folder() -> void:
	DirAccess.remove_absolute(REC)
	var r := Records.new(REC)
	T.eq(r.best("/a/b"), {}, "no record yet")
	var first := r.submit("/a/b", {"total": 5000, "grade": "B", "floors": 3, "time": 120.0, "victory": true})
	T.ok(first["new_best"], "first run is a record")
	var worse := r.submit("/a/b", {"total": 4000, "grade": "C", "floors": 3, "time": 100.0})
	T.ok(not worse["new_best"], "lower total is not a record")
	T.eq(worse["best"], 5000, "best stays")
	var other := r.submit("/a/c", {"total": 10, "grade": "D", "floors": 1})
	T.ok(other["new_best"], "folders are separate")
	var again := Records.new(REC) # reloaded from the file
	T.eq(again.best("/a/b")["total"], 5000, "saved to the file")
	T.eq(again.best("/a/b")["grade"], "B", "grade saved")
	T.eq(Records.key_for("/a/b/"), Records.key_for("/a/b"), "trailing slash does not matter")
	var f := FileAccess.open(REC, FileAccess.READ)
	T.ok(not f.get_as_text().contains("/a/b"), "no folder path written to the file")
	f.close()
	DirAccess.remove_absolute(REC)


func test_game_stage_flow() -> void:
	DirAccess.remove_absolute(REC)
	var g := GameState.new()
	g.records_path = REC
	g.recent_cfg_path = "/tmp/rootward_stage_recent.cfg"
	g.root_path = "/tmp/some_folder"
	g.begin_run("/tmp/some_folder", {"name": "x", "path": "/tmp/some_folder", "hidden": false, "files": [], "dirs": [], "file_count": 0})
	g.state = "running"
	g.floor_time = 0.0
	g.tick_run_time(30.0)
	g.style.total = 120
	g.add_secret()
	var res := g.record_stage({"kills": 5, "shards": 4, "damage": 0, "melee_kills": 1, "quota": 5})
	T.eq(g.stage_results.size(), 1, "stage stored")
	T.eq(res["lines"][0]["value"], 120, "style earned this floor")
	T.near(res["time"], 30.0, 0.001, "floor timer")
	T.ok(res["lines"].size() == 7, "secrets line shows after add_secret")
	T.eq(g.run_total(), res["total"], "run total")
	g.begin_floor_stats()
	T.near(g.floor_time, 0.0, 0.0001, "floor timer resets")
	T.near(g.run_time, 30.0, 0.0001, "run timer keeps going")
	g.state = "victory"
	var rec := g.submit_record()
	T.ok(rec["new_best"], "run saved as the folder record")
	T.eq(Records.new(REC).best("/tmp/some_folder")["total"], res["total"], "record on disk")
	g.free()
	DirAccess.remove_absolute(REC)
