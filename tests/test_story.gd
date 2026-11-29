extends RefCounted

const T := preload("res://tests/t.gd")
const Story := preload("res://scripts/world/story.gd")
const Bible := preload("res://scripts/world/bible.gd")


func _digest(n: int) -> Dictionary:
	var floors: Array = []
	for i in n:
		floors.append({"name": "d%d" % i, "files": 40 + i * 1000, "subdirs": 1, "top_types": [["py", 5]]})
	return {"root_name": "proj", "total_files": 5000, "total_dirs": n, "top_types": [["py", 9]], "floors": floors}


func test_template_has_story_for_every_floor() -> void:
	for n in [1, 3, 5, 8]:
		var b := Bible.template(_digest(n), 11)
		T.ok(String(b["intro"]) != "", "intro for %d floors" % n)
		T.eq((b["floors"] as Array).size(), n, "beat per floor")
		for f in b["floors"]:
			T.ok(String(f["beat"]) != "" and String(f["beat"]).length() <= Bible.BEAT_MAX, "beat present and capped")
		for bo in b["bosses"]:
			T.ok(String(bo["taunt"]) != "" and String(bo["taunt"]).length() <= Bible.TAUNT_MAX, "taunt present and capped")
		T.ok(String(b["ending"]) != "", "ending present")


func test_template_story_deterministic() -> void:
	T.eq(Bible.template(_digest(6), 5), Bible.template(_digest(6), 5), "same seed, same story")
	var s1 := Story.build(Bible.template(_digest(6), 5), 6)
	var s2 := Story.build(Bible.template(_digest(6), 5), 6)
	T.eq(s1, s2, "build is deterministic")
	T.eq((s1["beats"] as Array).size(), 6, "one beat per floor")
	T.eq((s1["taunts"] as Dictionary).size(), Bible.boss_floors(6).size(), "one taunt per boss")


func test_fallback_for_bible_without_story() -> void:
	var stub := {"world_name": "PROJ", "floors": [{"name": "A"}, {"name": "B"}, {"name": "C"}]}
	T.ok(Story.intro(stub) != "", "intro fallback")
	for i in 3:
		T.ok(Story.beat(stub, i, 3) != "", "beat fallback %d" % i)
	T.eq(Story.beat(stub, 1, 3), Story.beat(stub, 1, 3), "fallback is deterministic")
	T.ok(Story.taunt(stub, 2, true) != "", "taunt fallback")
	T.ok(Story.ending({}) != "", "ending fallback")
	T.eq(Story.beat({"floors": [{"name": "A", "beat": "Hello there."}]}, 0, 1), "Hello there.", "bible text wins")


func test_validate_story_fields_clamped_and_filled() -> void:
	var d := _digest(3)
	var raw := {"intro": "i".repeat(500), "floors": [{"name": "A", "line": "l", "beat": "b".repeat(500)}],
		"bosses": [{"floor": 2, "name": "B", "title": "T", "intro": "x", "taunt": "t".repeat(500)}], "ending": "e"}
	var b := Bible.validate(raw, d, 3)
	T.eq(b["intro"].length(), Bible.STORY_INTRO_MAX, "intro capped")
	T.eq(b["floors"][0]["beat"].length(), Bible.BEAT_MAX, "beat capped")
	T.ok(b["floors"][1]["beat"] != "", "missing beat filled")
	T.eq(b["bosses"][0]["taunt"].length(), Bible.TAUNT_MAX, "taunt capped")
	var empty := Bible.validate({}, d, 3)
	T.ok(empty["intro"] != "" and empty["floors"][2]["beat"] != "" and empty["bosses"][0]["taunt"] != "", "empty fills story")
	T.ok("intro" in Bible.format_schema(3)["required"], "schema asks for an intro")
	T.ok("beat" in Bible.format_schema(3)["properties"]["floors"]["items"]["properties"], "schema asks for beats")


func test_split_and_typed() -> void:
	var lines := Story.split_lines("Process spawned in THE BINARY COMPILER. The way up is full of locks and more words.")
	T.ok(lines.size() <= 2, "at most two lines")
	for l in lines:
		T.ok(String(l).length() <= Story.BANNER_LINE + 12, "line is short")
	T.eq(Story.split_lines("short"), ["short"], "one short line")
	T.eq(Story.split_lines(""), [], "empty")
	T.eq(Story.typed("hello", 0.0), "", "nothing yet")
	T.eq(Story.typed("hello", 100.0), "hello", "all of it")
	T.eq(Story.typed("hello", 2.0 / Story.TYPE_CPS), "he", "two chars")
