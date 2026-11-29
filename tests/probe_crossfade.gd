extends SceneTree
## Run: ~/tools/godot --headless --path . -s res://tests/probe_crossfade.gd
## Checks that the music crossfade overlaps: halfway through, the old track is fading out AND the new one fading in.

var _t := 0.0
var _audio: Node
var _ok := true


func _setup() -> void:
	_audio = root.get_node("Audio")
	var wav := AudioStreamWAV.new()
	wav.data = PackedByteArray()
	wav.data.resize(88200) # 1 s of 16-bit mono at the default 44100 Hz mix rate, silent
	wav.mix_rate = 44100
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = 44100
	_audio._music_a.volume_db = 0.0
	_audio._music_a.stream = wav
	_audio._music_a.play()
	_audio._music_front = _audio._music_a
	_audio._crossfade_to(wav)


func _process(delta: float) -> bool:
	if _audio == null:
		_setup()
		return false
	var before := _t
	_t += delta
	var half: float = _audio.XFADE * 0.5
	if before < half and _t >= half:
		var o: float = _audio._music_a.volume_db
		var n: float = _audio._music_b.volume_db
		print("PROBE mid-fade old=%.1f dB new=%.1f dB old_playing=%s" % [o, n, _audio._music_a.playing])
		_ok = o < -3.0 and o > -79.0 and n > -79.0 and n < -3.0
	if _t > _audio.XFADE + 0.3:
		_ok = _ok and not _audio._music_a.playing and _audio._music_b.volume_db > -0.5
		print("PROBE end old_playing=%s new=%.1f dB" % [_audio._music_a.playing, _audio._music_b.volume_db])
		print("PROBE ", "PASS" if _ok else "FAIL")
		quit(0 if _ok else 1)
	return false
