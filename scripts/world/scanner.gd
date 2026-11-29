extends RefCounted
## Read-only folder scanner. Only lists directories and reads file metadata
## (size, mtime); never opens a file and never writes anything.

const SKIP_DIR_NAMES := [".ssh", ".gnupg", ".aws", ".kube", ".docker", ".git", "node_modules", "library", ".trash"]
const SKIP_SUBSTRINGS := ["keychain", "password", "secret", "token", "credential"]
const SKIP_FILE_SUFFIXES := [".pem", ".key", ".p12", ".pfx", ".env", ".kdbx"]
const PROGRESS_EVERY := 500

static func is_skipped(name: String, is_dir: bool) -> bool:
	var n := name.to_lower()
	if is_dir and n in SKIP_DIR_NAMES:
		return true
	for s in SKIP_SUBSTRINGS:
		if n.contains(s):
			return true
	if not is_dir:
		for suf in SKIP_FILE_SUFFIXES:
			if n.ends_with(suf):
				return true
	return false

static func scan(root_path: String, max_entries := 50000, max_depth := 12) -> Dictionary:
	return scan_with_progress(root_path, Callable(), max_entries, max_depth)

static func scan_with_progress(root_path: String, progress: Callable, max_entries := 50000, max_depth := 12) -> Dictionary:
	var path := root_path.simplify_path()
	if path.length() > 1 and path.ends_with("/"):
		path = path.left(-1)
	var state := {"seen": 0, "max": max_entries, "max_depth": max_depth, "truncated": false, "progress": progress}
	var root_name: String = path.get_file() if path.get_file() != "" else path
	var root := _new_node(root_name, path, 0, root_name.begins_with("."))
	_scan_dir(root, state)
	root["truncated"] = state["truncated"]
	if progress.is_valid():
		progress.call(state["seen"])
	return root

static func _new_node(name: String, path: String, depth: int, hidden: bool) -> Dictionary:
	return {
		"name": name, "path": path, "is_dir": true, "depth": depth,
		"files": [] as Array[Dictionary], "dirs": [] as Array[Dictionary],
		"file_count": 0, "subtree_files": 0, "hidden": hidden,
		"truncated": false, "links": 0,
	}

# Returns false once the entry cap is hit.
static func _take(state: Dictionary) -> bool:
	if state["seen"] >= state["max"]:
		state["truncated"] = true
		return false
	state["seen"] += 1
	if state["seen"] % PROGRESS_EVERY == 0 and state["progress"].is_valid():
		state["progress"].call(state["seen"])
	return true

static func _scan_dir(node: Dictionary, state: Dictionary) -> void:
	var d := DirAccess.open(node["path"])
	if d == null:
		return
	d.include_hidden = true
	d.include_navigational = false
	var dir_names := Array(d.get_directories())
	var file_names := Array(d.get_files())
	dir_names.sort()
	file_names.sort()
	for fname in file_names:
		var fpath: String = node["path"].path_join(fname)
		if is_skipped(fname, false):
			continue
		if d.is_link(fname):
			node["links"] += 1
			continue
		if not _take(state):
			break
		node["files"].append({
			"name": fname,
			"ext": fname.trim_prefix(".").get_extension().to_lower(),
			"size": FileAccess.get_size(fpath),
			"mtime": FileAccess.get_modified_time(fpath),
			"hidden": node["hidden"] or fname.begins_with("."),
		})
		node["file_count"] += 1
	node["subtree_files"] = node["file_count"]
	for dname in dir_names:
		if state["truncated"]:
			break
		if is_skipped(dname, true):
			continue
		if d.is_link(dname):
			node["links"] += 1
			continue
		if not _take(state):
			break
		var child := _new_node(dname, node["path"].path_join(dname), node["depth"] + 1, node["hidden"] or dname.begins_with("."))
		if child["depth"] < state["max_depth"]:
			_scan_dir(child, state)
		node["dirs"].append(child)
		node["subtree_files"] += child["subtree_files"]

static func pick_start_path(tree: Dictionary) -> Array:
	var chain: Array = [tree]
	var cur := tree
	var levels := 0
	while levels < 12:
		var best := {}
		# Prefer visible children; a hidden child is only entered when no visible one has files.
		var visible_has := false
		for c in cur["dirs"]:
			if not c["hidden"] and c["subtree_files"] > 0:
				visible_has = true
		for c in cur["dirs"]:
			if visible_has and c["hidden"]:
				continue
			if best.is_empty() or c["subtree_files"] > best["subtree_files"] \
					or (c["subtree_files"] == best["subtree_files"] and String(c["name"]) < String(best["name"])):
				best = c
		if best.is_empty():
			break
		chain.append(best)
		cur = best
		levels += 1
	chain.reverse()
	return chain
