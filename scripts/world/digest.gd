extends RefCounted
## Compact, privacy-safe summary of a scanned tree (for the LLM / templates).
## Hidden entries contribute to counts but their names are replaced by "(hidden)".

static func seed_for(path: String) -> int:
	return absi(hash(path.simplify_path()))

static func ext_histogram(dir_node: Dictionary) -> Dictionary:
	var h := {}
	for f in dir_node["files"]:
		h[f["ext"]] = h.get(f["ext"], 0) + 1
	return h

static func _top(h: Dictionary, n: int) -> Array:
	var arr: Array = []
	for k in h:
		arr.append([k, h[k]])
	arr.sort_custom(func(a, b): return a[1] > b[1] or (a[1] == b[1] and String(a[0]) < String(b[0])))
	return arr.slice(0, n)

static func _walk(node: Dictionary, hist: Dictionary, counts: Dictionary) -> void:
	for f in node["files"]:
		hist[f["ext"]] = hist.get(f["ext"], 0) + 1
	counts["files"] += node["files"].size()
	for d in node["dirs"]:
		counts["dirs"] += 1
		_walk(d, hist, counts)

static func summarize(tree: Dictionary, run_path: Array) -> Dictionary:
	var hist := {}
	var counts := {"files": 0, "dirs": 0}
	_walk(tree, hist, counts)
	var floors: Array = []
	for node in run_path:
		floors.append({
			"name": "(hidden)" if node["hidden"] else node["name"],
			"files": node["file_count"],
			"subdirs": node["dirs"].size(),
			"top_types": _top(ext_histogram(node), 3),
		})
	return {
		"root_name": "(hidden)" if tree["hidden"] else tree["name"],
		"total_files": counts["files"],
		"total_dirs": counts["dirs"],
		"top_types": _top(hist, 8),
		"floors": floors,
	}
