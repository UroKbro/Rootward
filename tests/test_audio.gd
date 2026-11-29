extends RefCounted
const T := preload("res://tests/t.gd")
const AM := preload("res://scripts/world/audio_math.gd")
const GraphicsScript := preload("res://scripts/graphics_settings.gd")

const SPEC_SFX := ["shoot_ping", "shoot_scatter", "beam_loop", "compress_charge", "compress_boom", "melee_swing", "melee_hit",
	"enemy_hit", "enemy_die", "enemy_shoot", "player_hurt", "player_die", "shield_break", "jump", "land", "dash", "footstep",
	"shard", "combo_up", "rank_up", "item_pickup", "charm_equip", "ability_ready", "ability_use", "level_up", "portal_open",
	"portal_enter", "boss_intro", "boss_phase", "boss_die", "door_seal", "ui_hover", "ui_click", "ui_back", "menu_open",
	"pickup", "forge_buy", "alt_fire", "element_cryo", "element_volt", "element_void", "chest_open", "coin", "mine_arm",
	"mine_boom", "rail_strike", "results_tick", "story_type", "title_boot"]
const TMP := "user://test_audio_settings.cfg"


func test_every_name_has_a_recipe_and_description() -> void:
	for n in SPEC_SFX:
		T.ok(AM.is_sfx(n), "recipe for " + n)
		T.ok(AM.DESC.has(n), "description for " + n)
	T.eq(AM.SFX.size(), SPEC_SFX.size(), "no extra undocumented names")
	T.eq(AM.DESC.size(), AM.SFX.size(), "descriptions match recipes")


func test_readme_lists_every_name() -> void:
	var f := FileAccess.open("res://audio/README.md", FileAccess.READ)
	T.ok(f != null, "audio/README.md exists")
	if f == null:
		return
	var text := f.get_as_text()
	for n in SPEC_SFX:
		T.ok(text.contains("`" + n + "`"), "README mentions " + n)
	for m in AM.MUSIC:
		T.ok(text.contains("`" + m + "`"), "README mentions music " + m)


func test_path_resolution_prefers_ogg_then_wav_then_mp3() -> void:
	T.eq(AM.candidates("sfx", "dash"), ["res://audio/sfx/dash.ogg", "res://audio/sfx/dash.wav", "res://audio/sfx/dash.mp3"], "sfx order")
	T.eq(AM.candidates("music", "boss"), ["res://audio/music/boss.ogg", "res://audio/music/boss.mp3"], "music order")
	var have := {"res://audio/sfx/dash.wav": true, "res://audio/sfx/dash.mp3": true}
	var ex := func(p: String): return have.has(p)
	T.eq(AM.resolve("sfx", "dash", ex), "res://audio/sfx/dash.wav", "wav beats mp3")
	have["res://audio/sfx/dash.ogg"] = true
	T.eq(AM.resolve("sfx", "dash", ex), "res://audio/sfx/dash.ogg", "ogg wins")
	T.eq(AM.resolve("sfx", "land", ex), "", "nothing dropped in: placeholder")
	T.eq(AM.resolve("music", "menu", ex), "", "music silence")
	T.eq(AM.resolve("sfx", "../../etc/passwd", func(_p): return true), "", "path tricks refused")
	T.eq(AM.resolve("sfx", "", func(_p): return true), "", "empty name refused")


func test_rate_limit() -> void:
	var last := {}
	T.ok(AM.allow(last, "shoot_scatter", 10.0), "first plays")
	T.ok(not AM.allow(last, "shoot_scatter", 10.02), "second within gap is dropped")
	T.ok(AM.allow(last, "shoot_ping", 10.02), "other names are independent")
	T.ok(AM.allow(last, "shoot_scatter", 10.0 + AM.min_gap("shoot_scatter") + 0.001), "plays again after the gap")
	var plays := 0
	var l2 := {}
	for i in 100: # 100 shots in one second of "spam" at 100 Hz
		if AM.allow(l2, "footstep", i * 0.01):
			plays += 1
	T.ok(plays <= 7, "footsteps are throttled (%d)" % plays)


func test_placeholders_are_quiet_distinct_and_cached_shape() -> void:
	var seen := {}
	for n in SPEC_SFX:
		var d := AM.synth(n)
		T.ok(d.size() >= 2 * int(AM.RATE * 0.02), "non-empty " + n)
		var peak := 0
		for i in range(0, d.size(), 2):
			peak = maxi(peak, absi(d.decode_s16(i)))
		T.ok(peak < 14000, "quiet " + n)
		T.ok(peak > 300, "audible " + n)
		seen[d.slice(0, mini(d.size(), 4000)).hex_encode()] = true
	T.ok(seen.size() >= SPEC_SFX.size() - 2, "names sound different (%d distinct)" % seen.size())
	T.eq(AM.synth("dash"), AM.synth("dash"), "deterministic")
	var loop := AM.make_stream("beam_loop")
	T.eq(loop.loop_mode, AudioStreamWAV.LOOP_FORWARD, "beam loops")
	T.eq(AM.make_stream("dash").loop_mode, AudioStreamWAV.LOOP_DISABLED, "one-shots do not")


func test_volume_db() -> void:
	T.eq(AM.volume_db(0.0), -80.0, "mute")
	T.near(AM.volume_db(1.0), 0.0, 0.001, "full")
	T.ok(AM.volume_db(0.5) < 0.0, "half is quieter")


func test_settings_round_trip() -> void:
	DirAccess.remove_absolute(TMP)
	var g = GraphicsScript.new()
	g.save_path = TMP
	g.set_volume("master", 0.5)
	g.set_volume("music", 0.2)
	g.set_volume("sfx", 1.0)
	g.set_fov(100.0)
	g.set_third_person(true)
	g.fullscreen = true
	g.sensitivity = 1.5
	g._save()
	var h = GraphicsScript.new()
	h.save_path = TMP
	h._load()
	T.near(h.master_vol, 0.5, 0.001, "master")
	T.near(h.music_vol, 0.2, 0.001, "music")
	T.near(h.sfx_vol, 1.0, 0.001, "sfx")
	T.near(h.fov, 100.0, 0.001, "fov")
	T.ok(h.third_person, "camera")
	T.ok(h.fullscreen, "window mode")
	T.near(h.sensitivity, 1.5, 0.001, "sensitivity")
	DirAccess.remove_absolute(TMP)
	g.free()
	h.free()


func test_settings_clamp() -> void:
	DirAccess.remove_absolute(TMP)
	var g = GraphicsScript.new()
	g.save_path = TMP
	g.set_volume("master", 7.0)
	g.set_volume("music", -3.0)
	g.set_fov(500.0)
	T.near(g.master_vol, 1.0, 0.001, "volume max")
	T.near(g.music_vol, 0.0, 0.001, "volume min")
	T.near(g.fov, GraphicsScript.FOV_MAX, 0.001, "fov max")
	g.set_fov(10.0)
	T.near(g.fov, GraphicsScript.FOV_MIN, 0.001, "fov min")
	DirAccess.remove_absolute(TMP)
	g.free()


func test_set_looping_covers_every_stream_type() -> void:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.data = PackedByteArray([0, 0, 1, 1, 2, 2, 3, 3])
	AM.set_looping(w)
	T.eq(w.loop_mode, AudioStreamWAV.LOOP_FORWARD, "wav loops")
	T.eq(w.loop_end, 4, "wav loop end = whole clip")
	var m := AudioStreamMP3.new()
	AM.set_looping(m)
	T.ok(m.loop, "mp3 loops")
	var o := AudioStreamOggVorbis.new()
	AM.set_looping(o)
	T.ok(o.loop, "ogg loops")


func test_settings_wrong_types_fall_back_per_key() -> void:
	DirAccess.remove_absolute(TMP)
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "preset", 5)
	cfg.set_value("graphics", "overrides", [1, 2])
	cfg.set_value("audio", "master", "loud")
	cfg.set_value("audio", "music", 0.3)
	cfg.set_value("view", "fov", {"a": 1})
	cfg.set_value("view", "third_person", true)
	cfg.save(TMP)
	var h = GraphicsScript.new()
	h.save_path = TMP
	h._load()
	T.ok(GraphicsScript.PRESETS.has(h.preset), "bad preset type -> a valid preset")
	T.ok(h.overrides.is_empty(), "bad overrides type -> empty")
	T.near(h.master_vol, 0.8, 0.001, "bad master -> default")
	T.near(h.music_vol, 0.3, 0.001, "good music kept")
	T.near(h.fov, GraphicsScript.FOV_DEFAULT, 0.001, "bad fov -> default")
	T.ok(h.third_person, "good camera kept")
	# unknown / mistyped override keys are dropped
	cfg.set_value("graphics", "overrides", {"fps_cap": 30, "bogus": 1, "particles": "x"})
	cfg.save(TMP)
	h._load()
	T.eq(h.overrides, {"fps_cap": 30}, "only known, same-typed overrides survive")
	# an unparseable file is copied to .bad
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string("[audio\nmaster = = =")
	f.close()
	DirAccess.remove_absolute(TMP + ".bad")
	h._load()
	T.ok(FileAccess.file_exists(TMP + ".bad"), "bad settings file backed up")
	DirAccess.remove_absolute(TMP + ".bad")
	DirAccess.remove_absolute(TMP)
	h.free()
