extends RefCounted

const T := preload("res://tests/t.gd")
const Scanner := preload("res://scripts/world/scanner.gd")
const Digest := preload("res://scripts/world/digest.gd")
const GameState := preload("res://scripts/game_state.gd")

var root := ""

func _mk(rel: String, size := 0) -> void:
	var p := root.path_join(rel)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	if size > 0:
		f.store_buffer(PackedByteArray([1]) if size == 1 else _bytes(size))
	f.close()

func _bytes(n: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(n)
	return b

func _setup() -> void:
	root = "/tmp/rootward_scan_fixture"
	_cleanup()
	DirAccess.make_dir_recursive_absolute(root)
	_mk("a.TXT", 10)
	_mk("b.png", 20)
	_mk("noext", 5)
	_mk(".hiddenfile", 3)
	_mk(".env", 3)
	_mk("server.pem", 3)
	_mk("my_password_list.txt", 3)
	_mk(".ssh/id_rsa", 3)
	_mk("node_modules/x/index.js", 3)
	_mk("Library/foo.txt", 3)
	_mk("docs/readme.md", 7)
	_mk("docs/notes.md", 7)
	_mk("docs/img/p1.png", 1)
	_mk("src/main.gd", 4)
	_mk("src/util.gd", 4)
	_mk("src/more/a.gd", 4)
	_mk("src/more/b.gd", 4)
	_mk("src/more/c.gd", 4)
	_mk(".stash/stashed.txt", 1)  # hidden dir, not skipped by name
	_mk("tie_a/f.txt", 1)
	_mk("tie_b/f.txt", 1)

func _cleanup() -> void:
	_rm(root)

func _rm(p: String) -> void:
	if p == "" or not DirAccess.dir_exists_absolute(p):
		return
	var d := DirAccess.open(p)
	d.include_hidden = true
	for f in d.get_files():
		DirAccess.remove_absolute(p.path_join(f))
	for s in d.get_directories():
		_rm(p.path_join(s))
	DirAccess.remove_absolute(p)

func _listing(p: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(p)
	d.include_hidden = true
	for f in d.get_files():
		var fp := p.path_join(f)
		out.append("%s|%d|%d" % [fp, FileAccess.get_size(fp), FileAccess.get_modified_time(fp)])
	for s in d.get_directories():
		out.append(p.path_join(s))
		out.append_array(_listing(p.path_join(s)))
	out.sort()
	return out

func _find(node: Dictionary, name: String) -> Dictionary:
	for d in node["dirs"]:
		if d["name"] == name:
			return d
	return {}

func test_is_skipped() -> void:
	for n in [".ssh", ".GnuPG", ".aws", ".kube", ".docker", ".git", "node_modules", "Library", ".Trash", "LIBRARY", "My Keychain", "passwords", "client_secret", "api_Token", "Credentials"]:
		T.ok(Scanner.is_skipped(n, true), "dir skipped " + n)
	for n in ["a.pem", "b.KEY", "c.p12", "d.pfx", ".env", "x.kdbx", "my_password.txt"]:
		T.ok(Scanner.is_skipped(n, false), "file skipped " + n)
	T.ok(not Scanner.is_skipped("docs", true), "docs ok")
	T.ok(not Scanner.is_skipped("readme.md", false), "readme ok")
	T.ok(not Scanner.is_skipped("keyboard.txt", false), "keyboard ok")
	T.ok(not Scanner.is_skipped("a.pem", true), "dir named a.pem not subject to file suffix rule")

func test_scan_counts_and_skips() -> void:
	_setup()
	var before := _listing(root)
	var tree := Scanner.scan(root)
	T.eq(tree["name"], "rootward_scan_fixture", "root name")
	T.eq(tree["path"], root, "root path")
	T.ok(tree["is_dir"], "is_dir")
	T.eq(tree["depth"], 0, "depth")
	T.ok(not tree["truncated"], "not truncated")
	# direct files: a.TXT b.png noext .hiddenfile
	T.eq(tree["file_count"], 4, "direct files")
	# subtree: 4 + docs 3 + src 5 + .stash 1 + tie 2 = 15
	T.eq(tree["subtree_files"], 15, "subtree files")
	var names: Array = []
	for d in tree["dirs"]:
		names.append(d["name"])
	names.sort()
	T.eq(names, [".stash", "docs", "src", "tie_a", "tie_b"], "dirs")
	var fnames: Array = []
	for f in tree["files"]:
		fnames.append(f["name"])
	T.ok(not (".env" in fnames), "env skipped")
	T.ok(not ("server.pem" in fnames), "pem skipped")
	T.ok(not ("my_password_list.txt" in fnames), "password skipped")
	T.ok(".hiddenfile" in fnames, "hidden listed")
	for f in tree["files"]:
		if f["name"] == "a.TXT":
			T.eq(f["ext"], "txt", "ext lowercased")
			T.eq(f["size"], 10, "size")
			T.ok(f["mtime"] > 0, "mtime")
			T.ok(not f["hidden"], "not hidden")
		if f["name"] == "noext":
			T.eq(f["ext"], "", "no ext")
		if f["name"] == ".hiddenfile":
			T.ok(f["hidden"], "hidden flag")
	T.ok(_find(tree, ".stash")["hidden"], "hidden dir flag")
	T.eq(_find(tree, "docs")["depth"], 1, "docs depth")
	T.eq(_find(_find(tree, "docs"), "img")["depth"], 2, "img depth")
	T.eq(_find(tree, "src")["subtree_files"], 5, "src subtree")
	T.eq(_find(tree, "src")["file_count"], 2, "src direct")
	T.eq(tree["links"], 0, "links")
	T.eq(_listing(root), before, "fixture unmodified")
	_cleanup()

func test_pick_start_path() -> void:
	_setup()
	var tree := Scanner.scan(root)
	var path := Scanner.pick_start_path(tree)
	# src (5) beats docs (3); inside src, more (3) is the only child.
	T.eq(path.size(), 3, "path length")
	T.eq(path[0]["name"], "more", "deepest first")
	T.eq(path[1]["name"], "src", "middle")
	T.eq(path[2]["name"], "rootward_scan_fixture", "root last")
	_cleanup()
	# tie-break alphabetical
	root = "/tmp/rootward_scan_fixture"
	DirAccess.make_dir_recursive_absolute(root)
	_mk("zz/f.txt", 1)
	_mk("aa/f.txt", 1)
	var t2 := Scanner.scan(root)
	var p2 := Scanner.pick_start_path(t2)
	T.eq(p2[0]["name"], "aa", "tie alphabetical")
	_cleanup()

func test_truncation_and_progress() -> void:
	_setup()
	var tree := Scanner.scan(root, 6)
	T.ok(tree["truncated"], "truncated")
	var total := 0
	var stack := [tree]
	while not stack.is_empty():
		var n: Dictionary = stack.pop_back()
		total += n["files"].size() + n["dirs"].size()
		stack.append_array(n["dirs"])
	T.ok(total <= 6, "entries capped at 6, got %d" % total)
	var seen := [0, 0]
	var cb := func(n: int) -> void:
		seen[0] += 1
		seen[1] = n
	var full := Scanner.scan_with_progress(root, cb, 50000, 12)
	T.ok(seen[0] >= 1, "progress called")
	T.ok(not full["truncated"], "full not truncated")
	# many entries: progress at least every 500
	for i in range(1200):
		_mk("bulk/f%d.txt" % i)
	seen[0] = 0; seen[1] = 0
	Scanner.scan_with_progress(root, cb)
	T.ok(seen[0] >= 2, "progress called repeatedly, got %d" % seen[0])
	_cleanup()

func test_depth_cap() -> void:
	_setup()
	_mk("d1/d2/d3/d4/deep.txt", 1)
	var tree := Scanner.scan(root, 50000, 2)
	var d2 := _find(_find(tree, "d1"), "d2")
	T.eq(d2["depth"], 2, "d2 depth")
	T.eq(d2["dirs"].size(), 0, "not descended past max_depth")
	_cleanup()

func test_digest() -> void:
	_setup()
	var tree := Scanner.scan(root)
	T.eq(Digest.seed_for("/a/b/../c"), Digest.seed_for("/a/c"), "simplify path")
	T.ok(Digest.seed_for("/some/path") >= 0, "seed positive")
	T.eq(Digest.seed_for("/some/path"), Digest.seed_for("/some/path"), "seed stable")
	var h := Digest.ext_histogram(tree)
	T.eq(h.get("txt", 0), 1, "txt count")
	T.eq(h.get("png", 0), 1, "png count")
	T.eq(h.get("", 0), 2, "noext + hidden file")
	var run := Scanner.pick_start_path(tree)
	run.reverse()
	var s := Digest.summarize(tree, run)
	T.eq(s["root_name"], "rootward_scan_fixture", "root_name")
	T.eq(s["total_files"], 15, "total files")
	T.eq(s["total_dirs"], 7, "total dirs")  # .stash docs img src more tie_a tie_b
	T.ok(s["top_types"].size() <= 8, "top 8")
	T.eq(s["top_types"][0][0], "gd", "top type gd")
	T.eq(s["top_types"][0][1], 5, "gd count")
	T.eq(s["floors"].size(), 3, "floors")
	for fl in s["floors"]:
		T.ok(fl["top_types"].size() <= 3, "floor top 3")
	var json := JSON.stringify(s)
	T.ok(json.find(".stash") == -1, "hidden dir name absent")
	T.ok(json.find(".hiddenfile") == -1, "hidden file name absent")
	T.ok(json.find("stashed") == -1, "hidden content absent")
	# hidden dir on run path shows as (hidden)
	var hid := _find(tree, ".stash")
	var s2 := Digest.summarize(tree, [tree, hid])
	T.eq(s2["floors"][1]["name"], "(hidden)", "hidden floor name")
	T.ok(JSON.stringify(s2).find(".stash") == -1, "hidden name absent 2")
	_cleanup()

func test_hidden_subtree_inherits_hidden() -> void:
	root = "/tmp/rootward_scan_fixture"
	_cleanup()
	_mk(".cache/a/b/1.bin", 1)
	_mk(".cache/a/b/2.bin", 1)
	_mk(".cache/a/b/3.bin", 1)
	_mk("docs/x.txt", 1)
	var tree := Scanner.scan(root)
	var a := _find(_find(tree, ".cache"), "a")
	var b := _find(a, "b")
	T.ok(a["hidden"] and b["hidden"], "children of a hidden folder are hidden")
	T.ok(b["files"][0]["hidden"], "files in a hidden folder are hidden")
	var path := Scanner.pick_start_path(tree)
	T.eq(path[0]["name"], "docs", "visible child preferred over the bigger hidden one")
	T.eq(path.size(), 2, "does not enter .cache")
	_cleanup()
	# only a hidden subtree: it can be entered, but nothing reaches the digest or display_name
	_mk(".cache/a/b/1.bin", 1)
	var t2 := Scanner.scan(root)
	var run := Scanner.pick_start_path(t2)
	T.eq(run.size(), 4, "falls back into the hidden subtree")
	for n in run.slice(0, 3):
		T.eq(GameState.display_name(n), "HIDDEN", "display_name masks %s" % "node")
	var rr := run.duplicate()
	rr.reverse()
	var json := JSON.stringify(Digest.summarize(t2, rr))
	T.ok(json.find("\"a\"") == -1 and json.find("\"b\"") == -1 and json.find(".cache") == -1, "digest has no hidden names")
	_cleanup()

func test_dot_named_root_is_hidden() -> void:
	var p := "/tmp/.rootward_dot_root"
	DirAccess.make_dir_recursive_absolute(p)
	var tree := Scanner.scan(p)
	T.ok(tree["hidden"], "dot-named root is hidden")
	DirAccess.remove_absolute(p)
	root = "/tmp/rootward_scan_fixture"
	_setup()
	T.ok(not Scanner.scan(root)["hidden"], "normal root not hidden")
	_cleanup()
