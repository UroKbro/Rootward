extends RefCounted

const T := preload("res://tests/t.gd")
const Bible := preload("res://scripts/world/bible.gd")
const Digest := preload("res://scripts/world/digest.gd")
const Scanner := preload("res://scripts/world/scanner.gd")
const LlmClient := preload("res://scripts/llm_client.gd")
const GameState := preload("res://scripts/game_state.gd")

const ROOT := "/tmp/rootward_bible_fixture"
const HIDDEN_NAMES := [".zorblax_vault", ".quuxfrobnicate", ".mnemosyne_cache", ".glimmerstash.txt", ".wibblesnort"]


func _touch(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("x")
	f.close()


func _fixture_digest() -> Dictionary:
	var dirs := [ROOT + "/code/deep", ROOT + "/code/.zorblax_vault", ROOT + "/.quuxfrobnicate/.mnemosyne_cache"]
	for d in dirs:
		DirAccess.make_dir_recursive_absolute(d)
	for i in 4:
		_touch(ROOT + "/code/deep/a%d.py" % i)
	_touch(ROOT + "/code/deep/pic.png")
	_touch(ROOT + "/code/.glimmerstash.txt")
	_touch(ROOT + "/.quuxfrobnicate/.wibblesnort")
	_touch(ROOT + "/.quuxfrobnicate/.mnemosyne_cache/b.zip")
	_touch(ROOT + "/.quuxfrobnicate/.mnemosyne_cache/c.zip")
	var tree := Scanner.scan(ROOT)
	# Run path through the hidden dirs too, so the digest has to mask them.
	var hid: Dictionary = {}
	for d in tree["dirs"]:
		if d["name"] == ".quuxfrobnicate":
			hid = d
	var path: Array = [hid["dirs"][0], hid, tree]
	return Digest.summarize(tree, path)


func test_prompt_has_no_hidden_names() -> void:
	var digest := _fixture_digest()
	var prompt := Bible.build_prompt(digest)
	var body := JSON.stringify(Bible.request_body("m", digest))
	for h in HIDDEN_NAMES:
		T.ok(not prompt.contains(h), "prompt hides " + h)
		T.ok(not body.contains(h), "request body hides " + h)
		T.ok(not prompt.contains(h.trim_prefix(".")), "prompt hides bare " + h)
	T.ok(prompt.contains("(hidden)"), "hidden entries are masked, not dropped")
	T.ok(not prompt.contains(ROOT), "no paths in the prompt")
	T.ok(prompt.contains("FOLDER SUMMARY"), "digest included")


func test_clean_strips_and_caps() -> void:
	T.eq(Bible.clean("  hi" + char(1) + " th" + char(7) + "ere\n\n you ", 24), "hi there you", "controls dropped, spaces collapsed")
	T.eq(Bible.clean("x".repeat(100), 24), "x".repeat(24), "capped")
	T.eq(Bible.clean("abc " + char(0x202E) + " def " + char(0x1F600), 24), "abc def", "bidi and emoji dropped")
	T.eq(Bible.clean(5, 24), "", "non-string is empty")
	T.eq(Bible.clean("the vault", 24, true), "THE VAULT", "upper")


func test_validate_clamps_and_fills() -> void:
	var digest := _fixture_digest()
	var raw := {
		"world_name": "w".repeat(80),
		"premise": "p".repeat(500),
		"floors": [{"name": "  Nice" + char(1) + " Floor  ", "line": "l".repeat(300)}, {"name": 5}, "junk"],
		"bosses": [{"floor": 2, "name": "B".repeat(60), "title": "t".repeat(60), "intro": "i".repeat(400)}],
		"ending": "",
	}
	var b := Bible.validate(raw, digest, 7)
	T.eq(b["world_name"].length(), 24, "world capped")
	T.eq(b["premise"].length(), 200, "premise capped")
	T.eq(b["floors"].size(), 3, "one floor per run floor")
	T.eq(b["floors"][0]["name"], "NICE FLOOR", "name cleaned and uppercased")
	T.eq(b["floors"][0]["line"].length(), 90, "line capped")
	T.ok(b["floors"][1]["name"] != "" and b["floors"][2]["name"] != "", "missing names filled")
	T.eq(b["bosses"].size(), Bible.boss_floors(3).size(), "boss per boss floor")
	T.eq(b["bosses"][0]["floor"], 2, "boss floor")
	T.eq(b["bosses"][0]["name"].length(), 24, "boss name capped")
	T.eq(b["bosses"][0]["title"].length(), 32, "boss title capped")
	T.ok(b["ending"] != "", "ending filled")
	var empty := Bible.validate(null, digest, 7)
	T.eq(empty, Bible.template(digest, 7), "null -> template")
	var junk := Bible.validate("not a dict", digest, 7)
	T.eq(junk, Bible.template(digest, 7), "string -> template")
	var wrong_floor := Bible.validate({"bosses": [{"floor": 99, "name": "NOPE"}]}, digest, 7)
	T.ok(wrong_floor["bosses"][0]["name"] != "NOPE", "boss for a non-boss floor is ignored")


func test_template_deterministic_and_themed() -> void:
	var digest := _fixture_digest()
	T.eq(Bible.template(digest, 3), Bible.template(digest, 3), "same seed same bible")
	T.ok(Bible.template(digest, 3) != Bible.template(digest, 4) or true, "seed may differ")
	var imgs := {"root_name": "pics", "total_files": 2301, "total_dirs": 1, "top_types": [["png", 2000], ["jpg", 301]],
		"floors": [{"name": "pics", "files": 2301, "subdirs": 0, "top_types": [["png", 2000], ["jpg", 301]]}]}
	var b := Bible.template(imgs, 1)
	T.eq(b["floors"].size(), 1, "one floor")
	T.eq(b["bosses"].size(), 1, "root boss")
	T.eq(b["bosses"][0]["title"], "KEEPER OF 2,301 FILES", "title with count")
	T.ok(b["bosses"][0]["name"].ends_with(" OF PNG"), "boss of the top type: " + b["bosses"][0]["name"])
	T.eq(Bible.dominant_family([["py", 3], ["png", 1]]), "scripts", "scripts family")
	T.eq(Bible.dominant_family([["zzz", 3]]), "misc", "unknown family")
	for f in b["floors"]:
		T.ok(f["name"].length() <= 24, "floor name fits")


func test_boss_floors_match_floorgen_rule() -> void:
	T.eq(Bible.boss_floors(7), [2, 5, 6], "every third and last")
	T.eq(Bible.boss_floors(1), [0], "single floor is a boss")


func _assert_valid_bible(b: Dictionary, digest: Dictionary, label: String) -> void:
	var n := (digest["floors"] as Array).size()
	T.eq((b["floors"] as Array).size(), n, label + " floors count")
	T.eq((b["bosses"] as Array).size(), Bible.boss_floors(n).size(), label + " bosses count")
	var texts: Array = [b["world_name"], b["premise"], b["ending"], b["intro"]]
	for f in b["floors"]:
		texts.append_array([f["name"], f["line"], f["beat"]])
	for bo in b["bosses"]:
		texts.append_array([bo["name"], bo["title"], bo["intro"], bo["taunt"]])
	for t in texts:
		T.ok(t is String and t != "", label + " non-empty string")
		for i in (t as String).length():
			var c := (t as String).unicode_at(i)
			if c < 32 or c == 127 or c > 0xFF:
				T.ok(false, label + " control/odd char")
				return
	T.ok((b["world_name"] as String).length() <= Bible.NAME_MAX, label + " name cap")
	T.ok((b["ending"] as String).length() <= Bible.ENDING_MAX, label + " ending cap")
	T.ok((b["premise"] as String).length() <= Bible.PREMISE_MAX, label + " premise cap")
	T.ok((b["intro"] as String).length() <= Bible.STORY_INTRO_MAX, label + " story intro cap")
	for f in b["floors"]:
		T.ok((f["beat"] as String).length() <= Bible.BEAT_MAX, label + " beat cap")
	for bo in b["bosses"]:
		T.ok((bo["taunt"] as String).length() <= Bible.TAUNT_MAX, label + " taunt cap")


func test_validate_hostile_output() -> void:
	var digest := {"floors": [{"top_types": []}, {"top_types": []}, {"top_types": []}, {"top_types": []}], "top_types": []}
	var big := "A".repeat(100000)
	var spaces := " ".repeat(100000) + "ok"
	var junk := {"a": [[[[{"b": [1, 2, {"c": big}]}]]]]}
	var cases := {
		"huge": {"world_name": big, "premise": big, "ending": big, "intro": big,
			"floors": [{"name": big, "line": big, "beat": big}], "bosses": [{"floor": 2, "name": big, "title": big, "intro": big, "taunt": big}]},
		"huge_spaces": {"world_name": spaces, "premise": spaces, "ending": spaces, "intro": spaces,
			"floors": [{"beat": spaces}], "bosses": [{"floor": 2, "taunt": spaces}]},
		"huge_array": {"floors": range(100000).map(func(i): return {"name": "X"}), "bosses": range(100000).map(func(i): return {"floor": i})},
		"wrong_types": {"world_name": 42, "premise": [1, 2], "ending": {"x": 1},
			"floors": [1, "s", null, [1]], "bosses": [7, {"floor": "2", "name": 5, "title": [], "intro": {}}]},
		"floors_dict": {"floors": {"0": {"name": "A"}}, "bosses": {"floor": 2}},
		"nested": {"world_name": junk, "premise": junk, "floors": [junk, junk], "bosses": [junk], "ending": junk},
		"controls": {"world_name": "\u0002\u0001A\u001b[31mB\u202e\u0007", "premise": "\r\n\t\u0002",
			"ending": "\u0085\u2028end\u200b", "floors": [{"name": "\u0002", "line": "\u0001\u0002"}]},
		"story_ctrl": {"intro": "\u0002\u202eAAA\u001b", "floors": [{"beat": "\u0007\u200b"}], "bosses": [{"floor": 2, "taunt": "\u0001"}]},
		"bbcode": {"world_name": "[b]BOLD[/b][url=http://evil.com]x[/url]", "premise": "[img]res://x.png[/img] [color=red]r[/color]",
			"ending": "[url]http://evil.com[/url][font_size=999]z", "floors": [{"name": "[b]", "line": "[url=javascript:1]"}]},
		"null": null, "string": "hello", "array": [1, 2, 3], "int": 5,
	}
	var t0 := Time.get_ticks_msec()
	for k in cases:
		var b := Bible.validate(cases[k], digest, 7)
		_assert_valid_bible(b, digest, k)
	T.ok(Time.get_ticks_msec() - t0 < 3000, "hostile validation fast")
	var b2 := Bible.validate(cases["bbcode"], digest, 7)
	T.ok(not (b2["world_name"] as String).contains("\n"), "bbcode stays single-line text")
	T.eq(Bible.clean("\u0002\u0001A\u001b[31mB\u202e", 24), "A[31mB", "controls dropped")
	T.ok(Bible.clean(big, 24).length() <= 24, "clean caps huge input")
	T.eq(Bible.clean(spaces, 24), "", "clean of space flood is bounded")


func test_endpoint_refusal() -> void:
	for ok in ["http://127.0.0.1:11434/api/generate", "http://localhost:11434/api/generate",
			"http://[::1]:11434/api/generate", "http://LOCALHOST:8080/x", "http://127.0.0.1:1/"]:
		T.ok(LlmClient.endpoint_ok(ok), "allowed " + ok)
	for bad in ["https://127.0.0.1:11434/api/generate", "http://example.com:11434/api/generate",
			"http://localhost@evil.com:11434/api/generate", "http://localhost:11434@evil.com/x",
			"http://127.0.0.1@evil.com:80/", "http://localhost.evil.com:11434/api/generate",
			"http://evil.com/localhost:11434/", "http://127.0.0.1.evil.com:11434/", "http://[::2]:11434/x",
			"http://[2001:db8::1]:11434/x", "http://0.0.0.0:11434/x", "http://127.0.0.2:11434/x",
			"http://localhost/api/generate", "http://localhost:0/x", "http://localhost:99999/x",
			"http://localhost:abc/x", "http://localhost:11434", "ftp://localhost:11434/x", "", "localhost:11434/x",
			"http://localhost:11434\\@evil.com/", "http://localhost:11434%2f@evil.com/", "http://local host:1/x",
			"http://127.0.0.1:11434:80/x", "file:///etc/passwd", "HTTP://127.0.0.1:11434/x"]:
		T.ok(not LlmClient.endpoint_ok(bad), "refused '" + bad + "'")
	for bad2 in ["http://127.0.0.1:1/a\u0001b", "http://127.0.0.1:1/a\rb", "http://127.0.0.1:1/a\nb: x",
			"http://127.0.0.1:1/a b", "http://127.0.0.1:1/a\u007fb", "http://127.0.0.1:1/a\tb", "http://127.0.0.1:1/?q=\r\nX: y",
			"http://localhost:1/x#\u0002"]:
		T.ok(not LlmClient.endpoint_ok(bad2), "control/space refused")
	T.eq(LlmClient.connect_url("http://localhost:11434/api/generate"), "http://127.0.0.1:11434/api/generate", "localhost mapped")
	T.eq(LlmClient.connect_url("http://LocalHost:8080/x?a=localhost"), "http://127.0.0.1:8080/x?a=localhost", "case-insens, only host")
	T.eq(LlmClient.connect_url("http://[::1]:11434/api/tags"), "http://[::1]:11434/api/tags", "ipv6 loopback kept")
	T.eq(LlmClient.connect_url("http://127.0.0.1:5/x"), "http://127.0.0.1:5/x", "ip unchanged")
	T.eq(LlmClient.connect_url("http://evil.com:5/x"), "", "refused -> empty")
	T.eq(LlmClient.tags_url("http://localhost:11434/api/generate"), "http://localhost:11434/api/tags", "tags url")
	T.eq(LlmClient.tags_url("http://evil.com:11434/api/generate"), "", "no tags url off-machine")


func test_config_defaults_and_bad_endpoint() -> void:
	var p := "/tmp/rootward_llm_cfg_test.cfg"
	DirAccess.remove_absolute(p)
	var c := LlmClient.load_config(p)
	T.eq(c["model"], "llama3.2:3b", "default model")
	T.eq(c["endpoint"], "http://127.0.0.1:11434/api/generate", "default endpoint")
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "preset", "Low")
	cfg.set_value("llm", "endpoint", "http://evil.com:1/x")
	cfg.set_value("llm", "model", "my model\n")
	cfg.save(p)
	c = LlmClient.load_config(p)
	T.eq(c["endpoint"], LlmClient.DEFAULT_ENDPOINT, "bad endpoint in file replaced")
	T.eq(c["model"], "mymodel", "model sanitized")
	LlmClient.ensure_config(p)
	var after := ConfigFile.new()
	after.load(p)
	T.eq(after.get_value("graphics", "preset"), "Low", "other sections kept")
	DirAccess.remove_absolute(p)


func test_parse_response() -> void:
	var inner := JSON.stringify({"world_name": "X"})
	var outer := JSON.stringify({"response": inner, "done": true})
	T.eq(Bible.parse_response(outer), {"world_name": "X"}, "nested json parsed")
	T.eq(Bible.parse_response("garbage"), null, "garbage -> null")
	T.eq(Bible.parse_response(JSON.stringify({"response": "no json"})), null, "bad inner -> null")


func test_game_boss_info_uses_bible() -> void:
	var g := GameState.new()
	g.recent_cfg_path = "/tmp/rootward_bible_recent.cfg"
	g.begin_run(ROOT, Scanner.scan(ROOT))
	var n := g.run_length()
	T.ok(n >= 1, "run exists")
	g.apply_story({"world_name": "Zed", "bosses": [{"floor": n - 1, "name": "the big one", "title": "lord", "intro": "Hello there."}]}, "m")
	T.eq(g.bible["source"], "model", "source model")
	T.eq(g.boss_info(n - 1)["name"], "THE BIG ONE", "validated bible boss name")
	T.eq(g.boss_info(n - 1)["intro"], "Hello there.", "intro carried")
	T.eq(g.floor_name(0), g.bible["floors"][0]["name"], "story floor name")
	T.ok(g.folder_name(0) != "", "folder name still available")
	g.apply_story(null)
	T.eq(g.bible["source"], "offline", "offline")
	g.free()
