extends SceneTree
## Headless runner: ~/tools/godot --headless --path . -s res://tests/run_tests.gd

const T := preload("res://tests/t.gd")

func _init() -> void:
	T.reset()
	var files: Array = []
	var d := DirAccess.open("res://tests")
	for f in d.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			files.append(f)
	files.sort()
	var tests_run := 0
	for f in files:
		var script: GDScript = load("res://tests/" + f)
		if script == null or not script.can_instantiate():
			T.failures.append("%s: failed to load/parse" % f)
			continue
		var inst = script.new()
		var methods: Array = []
		for m in script.get_script_method_list():
			if String(m["name"]).begins_with("test_"):
				methods.append(String(m["name"]))
		methods.sort()
		for m in methods:
			var before := T.failures.size()
			inst.call(m)
			tests_run += 1
			if T.failures.size() > before:
				for i in range(before, T.failures.size()):
					T.failures[i] = "%s::%s: %s" % [f, m, T.failures[i]]
	if T.failures.is_empty():
		print("PASS %d/%d (%d checks)" % [tests_run, tests_run, T.checks])
		quit(0)
	else:
		for fl in T.failures:
			print("FAIL ", fl)
		print("FAILED %d check(s)" % T.failures.size())
		quit(1)
