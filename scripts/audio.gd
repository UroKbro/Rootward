extends Node
## Audio autoload (`Audio`): Audio.sfx(name, pitch), Audio.loop(name, on), Audio.music(name).
## Loads res://audio/sfx/<name>.ogg|.wav|.mp3 and res://audio/music/<name>.ogg|.mp3 when present; otherwise a
## quiet generated placeholder (sfx) or silence (music). See audio/README.md for every name.

const AM := preload("res://scripts/world/audio_math.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")

const POOL_SIZE := 12
const XFADE := 0.8

var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _streams := {} ## sfx name -> AudioStream (file or placeholder)
var _last := {} ## name -> last play time (rate limiting)
var _loops := {} ## name -> AudioStreamPlayer (beam_loop and friends)
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_front: AudioStreamPlayer
var current_music := ""
var _xfade: Tween
var _bus_sfx := "Master"
var _bus_music := "Master"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bus_sfx = _ensure_bus("SFX")
	_bus_music = _ensure_bus("Music")
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = _bus_sfx
		add_child(p)
		_pool.append(p)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for m in [_music_a, _music_b]:
		m.bus = _bus_music
		m.volume_db = -80.0
		add_child(m)
	_music_front = _music_a
	UiKit.sfx_hook = Callable(self, "sfx")
	if Graphics != null:
		Graphics.changed.connect(apply_volumes)
	apply_volumes()


func _ensure_bus(bus_name: String) -> String:
	if AudioServer.get_bus_index(bus_name) < 0:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")
	return bus_name


## Pushes the saved master / music / sfx volumes onto the buses.
func apply_volumes() -> void:
	_set_bus("Master", Graphics.master_vol)
	_set_bus("Music", Graphics.music_vol)
	_set_bus("SFX", Graphics.sfx_vol)


func _set_bus(bus_name: String, linear: float) -> void:
	var i := AudioServer.get_bus_index(bus_name)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, AM.volume_db(linear))


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## The stream for an sfx name: the dropped-in file when there is one, else the generated placeholder.
func stream_for(sfx_name: String) -> AudioStream:
	if _streams.has(sfx_name):
		return _streams[sfx_name]
	var s: AudioStream = null
	var path := AM.resolve("sfx", sfx_name, func(p: String): return ResourceLoader.exists(p))
	if path != "":
		s = load(path) as AudioStream
	if s == null and AM.is_sfx(sfx_name):
		s = AM.make_stream(sfx_name)
	_streams[sfx_name] = s
	return s


## Plays a one-shot. Unknown names are ignored. pitch 1.0 = as recorded.
func sfx(sfx_name: String, pitch := 1.0) -> void:
	if _pool.is_empty() or not AM.allow(_last, sfx_name, _now()):
		return
	var s := stream_for(sfx_name)
	if s == null:
		return
	var p := _free_player()
	p.stream = s
	p.pitch_scale = clampf(pitch, 0.25, 4.0)
	p.play()


func _free_player() -> AudioStreamPlayer:
	for i in POOL_SIZE:
		var p := _pool[(_next + i) % POOL_SIZE]
		if not p.playing:
			_next = (_next + i + 1) % POOL_SIZE
			return p
	var stolen := _pool[_next] # all busy: steal the oldest slot (round robin)
	_next = (_next + 1) % POOL_SIZE
	return stolen


## Starts or stops a looping sound (the PIPE beam). Safe to call every frame.
func loop(sfx_name: String, on: bool) -> void:
	if _pool.is_empty():
		return
	var p: AudioStreamPlayer = _loops.get(sfx_name)
	if not on:
		if p != null and p.playing:
			p.stop()
		return
	if p != null and p.playing:
		return
	if p == null:
		p = AudioStreamPlayer.new()
		p.bus = _bus_sfx
		add_child(p)
		_loops[sfx_name] = p
	var s := stream_for(sfx_name)
	if s == null:
		return
	AM.set_looping(s)
	p.stream = s
	p.play()


func loop_playing(sfx_name: String) -> bool:
	var p: AudioStreamPlayer = _loops.get(sfx_name)
	return p != null and p.playing


## Crossfades to a music track ("" = fade out). Missing files are silence. Same track twice: no restart.
func music(track: String) -> void:
	if _music_a == null or track == current_music:
		return
	current_music = track
	var path := AM.resolve("music", track, func(p: String): return ResourceLoader.exists(p))
	var s: AudioStream = load(path) as AudioStream if path != "" else null
	_crossfade_to(s)


## Fades the front music player out and a new one (null = silence) in at the same time, then stops the old one.
func _crossfade_to(s: AudioStream) -> void:
	var old := _music_front
	var fresh := _music_b if old == _music_a else _music_a
	if _xfade != null:
		_xfade.kill()
	if fresh.playing: # an unfinished fade-out of the same player: restart it cleanly
		fresh.stop()
	_music_front = fresh
	_xfade = create_tween().set_parallel(true)
	_xfade.tween_property(old, "volume_db", -80.0, XFADE)
	if s != null:
		AM.set_looping(s)
		fresh.stream = s
		fresh.volume_db = -80.0
		fresh.play()
		_xfade.tween_property(fresh, "volume_db", 0.0, XFADE)
	_xfade.chain().tween_callback(old.stop) # after both parallel fades
