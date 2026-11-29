extends RefCounted
## Pure audio logic (no scene tree): the sound catalogue, file-name resolution, per-name rate limiting
## and the placeholder synth. scripts/audio.gd (the `Audio` autoload) plays what this describes.

const SFX_EXTS := [".ogg", ".wav", ".mp3"]
const MUSIC_EXTS := [".ogg", ".mp3"]
const SFX_DIR := "res://audio/sfx/"
const MUSIC_DIR := "res://audio/music/"
const RATE := 22050
const DEFAULT_GAP := 0.03
const PEAK := 0.32 ## placeholder loudness: quiet on purpose, a real recording replaces it

## name -> [wave, f0 Hz, f1 Hz, seconds, gain, min seconds between plays]
## wave: sq (square), pu (25% pulse), tri (triangle), nz (noise), nzl (low-passed noise).
## f0 -> f1 is a pitch sweep; for noise it is the filter brightness. Pairs of notes: see ARPS.
const SFX := {
	"shoot_ping": ["sq", 1500.0, 700.0, 0.07, 0.8, 0.05],
	"shoot_scatter": ["nz", 0.6, 0.15, 0.16, 1.0, 0.08],
	"beam_loop": ["sq", 110.0, 110.0, 0.2, 0.5, 0.0],
	"compress_charge": ["tri", 120.0, 520.0, 0.5, 0.8, 0.3],
	"compress_boom": ["nzl", 0.5, 0.05, 0.45, 1.0, 0.1],
	"alt_fire": ["pu", 900.0, 300.0, 0.14, 0.8, 0.06],
	"melee_swing": ["nzl", 0.7, 0.2, 0.14, 0.7, 0.1],
	"melee_hit": ["nz", 0.5, 0.1, 0.1, 1.0, 0.05],
	"enemy_hit": ["pu", 520.0, 380.0, 0.05, 0.7, 0.05],
	"enemy_die": ["sq", 600.0, 90.0, 0.22, 0.8, 0.06],
	"enemy_shoot": ["pu", 380.0, 200.0, 0.09, 0.6, 0.08],
	"player_hurt": ["sq", 240.0, 110.0, 0.2, 0.9, 0.15],
	"player_die": ["tri", 400.0, 40.0, 0.9, 1.0, 0.5],
	"shield_break": ["nz", 0.8, 0.3, 0.25, 0.9, 0.15],
	"jump": ["tri", 260.0, 520.0, 0.1, 0.7, 0.08],
	"land": ["nzl", 0.4, 0.08, 0.09, 0.8, 0.08],
	"dash": ["nzl", 0.9, 0.3, 0.18, 0.8, 0.1],
	"footstep": ["nzl", 0.3, 0.1, 0.04, 0.45, 0.16],
	"shard": ["sq", 880.0, 1320.0, 0.09, 0.7, 0.03],
	"combo_up": ["pu", 660.0, 990.0, 0.14, 0.7, 0.1],
	"rank_up": ["sq", 440.0, 880.0, 0.4, 0.7, 0.3],
	"pickup": ["tri", 700.0, 1000.0, 0.1, 0.8, 0.05],
	"item_pickup": ["tri", 500.0, 1200.0, 0.22, 0.8, 0.1],
	"charm_equip": ["pu", 400.0, 800.0, 0.2, 0.7, 0.1],
	"ability_ready": ["tri", 1000.0, 1000.0, 0.12, 0.6, 0.2],
	"ability_use": ["sq", 200.0, 800.0, 0.25, 0.7, 0.1],
	"level_up": ["sq", 330.0, 990.0, 0.5, 0.7, 0.3],
	"portal_open": ["tri", 200.0, 800.0, 0.7, 0.8, 0.4],
	"portal_enter": ["tri", 900.0, 100.0, 0.6, 0.8, 0.4],
	"boss_intro": ["sq", 80.0, 60.0, 1.1, 0.9, 1.0],
	"boss_phase": ["sq", 140.0, 420.0, 0.5, 0.9, 0.5],
	"boss_die": ["nzl", 0.6, 0.02, 1.2, 1.0, 1.0],
	"door_seal": ["sq", 150.0, 70.0, 0.3, 0.8, 0.3],
	"ui_hover": ["tri", 1100.0, 1100.0, 0.025, 0.4, 0.04],
	"ui_click": ["sq", 800.0, 600.0, 0.05, 0.5, 0.04],
	"ui_back": ["sq", 600.0, 400.0, 0.06, 0.5, 0.05],
	"menu_open": ["pu", 400.0, 700.0, 0.1, 0.5, 0.1],
	"forge_buy": ["sq", 520.0, 1040.0, 0.3, 0.7, 0.15],
	"element_cryo": ["tri", 1800.0, 1300.0, 0.12, 0.6, 0.08],
	"element_volt": ["nz", 0.9, 0.5, 0.1, 0.7, 0.08],
	"element_void": ["tri", 150.0, 60.0, 0.25, 0.8, 0.1],
	"chest_open": ["pu", 300.0, 900.0, 0.35, 0.8, 0.2],
	"coin": ["sq", 1400.0, 1900.0, 0.08, 0.6, 0.05],
	"mine_arm": ["sq", 1200.0, 1200.0, 0.05, 0.5, 0.2],
	"mine_boom": ["nzl", 0.7, 0.05, 0.4, 1.0, 0.1],
	"rail_strike": ["sq", 2000.0, 100.0, 0.6, 0.9, 0.5],
	"results_tick": ["tri", 1300.0, 1300.0, 0.03, 0.4, 0.03],
	"story_type": ["pu", 1600.0, 1500.0, 0.02, 0.3, 0.04],
	"title_boot": ["sq", 100.0, 600.0, 0.6, 0.7, 0.5],
}

## Two-note arpeggios layered after the first note (name -> [semitone offsets]); gives chimes their shape.
const ARPS := {
	"rank_up": [0, 4, 7, 12],
	"level_up": [0, 4, 7, 12],
	"item_pickup": [0, 7],
	"forge_buy": [0, 7],
	"combo_up": [0, 5],
	"charm_equip": [0, 7],
	"chest_open": [0, 4, 7],
	"ability_ready": [0, 12],
}

const MUSIC := ["menu", "floor", "boss", "victory", "loading"]
const LOOPING := ["beam_loop"]

## One-line meaning of every sound, in the same order as docs and audio/README.md.
const DESC := {
	"shoot_ping": "PING pistol fires",
	"shoot_scatter": "SCATTER shotgun fires",
	"beam_loop": "PIPE beam is on (loops while held)",
	"compress_charge": "COMPRESS starts charging",
	"compress_boom": "COMPRESS orb explodes",
	"alt_fire": "any alt-fire shot (burst, slug, boomerang, split)",
	"melee_swing": "melee weapon swings",
	"melee_hit": "melee swing connects",
	"enemy_hit": "an enemy takes damage",
	"enemy_die": "an enemy is destroyed",
	"enemy_shoot": "an enemy fires a bolt",
	"player_hurt": "the player takes damage",
	"player_die": "the player is down",
	"shield_break": "the shield pops",
	"jump": "jump or wall-kick",
	"land": "landing, slam impact",
	"dash": "dash",
	"footstep": "each step while running",
	"shard": "data shard collected (pitch climbs with the combo)",
	"combo_up": "combo reaches a new tier (every 5)",
	"rank_up": "style rank goes up",
	"pickup": "ammo, health or weapon pickup",
	"item_pickup": "an upgrade item or charm is picked",
	"charm_equip": "a charm is equipped",
	"ability_ready": "an ability cooldown finishes",
	"ability_use": "an ability fires",
	"level_up": "a new rank letter or talent is bought",
	"portal_open": "the exit portal unlocks",
	"portal_enter": "stepping into the portal",
	"boss_intro": "boss fight starts",
	"boss_phase": "boss changes phase",
	"boss_die": "boss defeated",
	"door_seal": "boss arena seals",
	"ui_hover": "menu focus or hover moves",
	"ui_click": "menu button pressed",
	"ui_back": "menu back or close",
	"menu_open": "a menu or the pause screen opens",
	"forge_buy": "buying a forge upgrade",
	"element_cryo": "CRYO chamber hit",
	"element_volt": "VOLT chamber arc",
	"element_void": "VOID chamber tick",
	"chest_open": "a chest or cache opens",
	"coin": "a coin is collected or shot",
	"mine_arm": "a Mag-Mine arms",
	"mine_boom": "a Mag-Mine explodes",
	"rail_strike": "Orbital Rail-Strike lands",
	"results_tick": "score counting up on the results card",
	"story_type": "story text typing, one tick per letter",
	"title_boot": "start screen logo boots in",
}


static func sfx_names() -> Array:
	return SFX.keys()


static func is_sfx(name: String) -> bool:
	return SFX.has(name)


## Candidate resource paths for a sound, in priority order (ogg first).
static func candidates(kind: String, name: String) -> Array:
	var out: Array = []
	var dir := SFX_DIR if kind == "sfx" else MUSIC_DIR
	for e in (SFX_EXTS if kind == "sfx" else MUSIC_EXTS):
		out.append(dir + name + e)
	return out


## First candidate for which exists(path) is true, else "". Names are plain identifiers (no path tricks).
static func resolve(kind: String, name: String, exists: Callable) -> String:
	if not valid_name(name):
		return ""
	for p in candidates(kind, name):
		if exists.call(p):
			return p
	return ""


static func valid_name(name: String) -> bool:
	if name == "":
		return false
	for i in name.length():
		var c := name.unicode_at(i)
		var ok := (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95
		if not ok:
			return false
	return true


static func min_gap(name: String) -> float:
	if SFX.has(name):
		return float(SFX[name][5])
	return DEFAULT_GAP


## Rate limit: true (and records `now`) when `name` may play; false when it played less than its gap ago.
static func allow(last: Dictionary, name: String, now: float) -> bool:
	if last.has(name) and now - float(last[name]) < min_gap(name):
		return false
	last[name] = now
	return true


static func volume_db(linear: float) -> float:
	if linear <= 0.001:
		return -80.0
	return linear_to_db(linear)


# ------------------------------------------------------------------ placeholder synth

## 16-bit mono samples for a catalogue name. Deterministic (seeded noise), so the cache is stable.
static func synth(name: String) -> PackedByteArray:
	var data := PackedByteArray()
	if not SFX.has(name):
		return data
	var r: Array = SFX[name]
	var wave: String = r[0]
	var f0: float = r[1]
	var f1: float = r[2]
	var dur: float = r[3]
	var gain: float = r[4]
	var n := int(RATE * dur)
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var phase := 0.0
	var lp := 0.0
	var steps: Array = ARPS.get(name, [])
	var loop := LOOPING.has(name)
	for i in n:
		var u := float(i) / n
		var freq := lerpf(f0, f1, u)
		if not steps.is_empty():
			freq = f0 * pow(2.0, float(steps[mini(int(u * steps.size()), steps.size() - 1)]) / 12.0)
		var v := 0.0
		match wave:
			"sq":
				phase = fposmod(phase + freq / RATE, 1.0)
				v = 1.0 if phase < 0.5 else -1.0
			"pu":
				phase = fposmod(phase + freq / RATE, 1.0)
				v = 1.0 if phase < 0.25 else -1.0
			"tri":
				phase = fposmod(phase + freq / RATE, 1.0)
				v = 4.0 * absf(phase - 0.5) - 1.0
			"nz":
				var bright := lerpf(f0, f1, u)
				lp += (rng.randf_range(-1.0, 1.0) - lp) * clampf(bright, 0.05, 1.0)
				v = lp
			_: # nzl: darker, rumbling noise
				var br := lerpf(f0, f1, u) * 0.4
				lp += (rng.randf_range(-1.0, 1.0) - lp) * clampf(br, 0.02, 1.0)
				v = lp * 2.0
		var env := 1.0
		if not loop:
			env = minf(1.0, float(i) / 40.0) * pow(1.0 - u, 1.5)
		data.encode_s16(i * 2, int(clampf(v * env * gain * PEAK, -1.0, 1.0) * 32767.0))
	return data


## Wraps synth() in an AudioStreamWAV (looping for LOOPING names).
static func make_stream(name: String) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = synth(name)
	if LOOPING.has(name):
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = wav.data.size() / 2
	return wav


## Makes a stream loop: Ogg/MP3 via `loop`, WAV via loop_mode (a loop end of 0 means the whole clip).
static func set_looping(s: AudioStream) -> void:
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = true
	elif s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		if w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			if w.loop_end <= 0:
				w.loop_end = w.data.size() / maxi(1, (2 if w.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if w.stereo else 1))
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
