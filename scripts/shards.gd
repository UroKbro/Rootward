extends Node3D

const NeonPalette := preload("res://scripts/palette.gd")
## The first dopamine loop: data shards scattered through the floor.
## Grab one, then grab the next before the combo timer drains to multiply the points.
## Each pickup: pixel burst, screen flash, a blip that climbs in pitch with the combo.

signal collected(pos: Vector3, combo: int, points: int, color: Color)
signal combo_dropped(final_combo: int)
## Every scoring event (shard or kill), for the HUD's rank feed.
signal scored(label: String, combo: int, points: int, color: Color, pos: Vector3)

const SHARD_COUNT := 24
const PICKUP_RADIUS := 1.4
const COMBO_WINDOW := 2.5 # seconds to grab the next shard
const RESPAWN_TIME := 6.0
const BASE_POINTS := 10

## Run upgrades (set by game_world from Game.loadout): KILL STREAK window, MAGNET radius, MIRROR chance.
var combo_window := COMBO_WINDOW
var magnet_mult := 1.0
var mirror_chance := 0.0

var score := 0
## Style rank score multiplier (game_world copies Game.style.score_mult() here).
var style_mult := 1.0
## Shards picked up (carried across floors through Game.shard_count).
var collected_count := 0
var combo := 0
var best_combo := 0
var combo_timer := 0.0

var _player: Node3D
var _cells: Array[Vector2i] = []
var _cell := 3.0
var _rng := RandomNumberGenerator.new()
var _luck := RandomNumberGenerator.new() ## MIRROR rolls (kept apart so shard placement stays stable)
var _shards: Array[Dictionary] = []
var _blip: AudioStreamPlayer
var _t := 0.0


## start_cells: the floor's shard cells (first placement); empty = SHARD_COUNT random cells.
## Respawned shards land on random open cells.
func setup(player: Node3D, open_cells: Array[Vector2i], cell_size: float, start_cells: Array[Vector2i] = [], rng_seed := 1337) -> void:
	_player = player
	_cells = open_cells
	_cell = cell_size
	_rng.seed = rng_seed
	_luck.seed = rng_seed + 17
	var count := start_cells.size() if not start_cells.is_empty() else SHARD_COUNT
	for i in count:
		var color: Color = NeonPalette.LOOT[i % NeonPalette.LOOT.size()]
		var spr := NeonPalette.pixel_sprite(color, 0.05, "shard")
		add_child(spr)
		var entry := {"node": spr, "color": color, "phase": _rng.randf() * TAU, "alive": true, "respawn": 0.0}
		if start_cells.is_empty():
			_place(entry)
		else:
			_place_at(entry, start_cells[i])
		_shards.append(entry)
	_blip = AudioStreamPlayer.new()
	_blip.stream = _make_blip()
	_blip.volume_db = -10.0
	add_child(_blip)


func combo_ratio() -> float:
	return clampf(combo_timer / combo_window, 0.0, 1.0)


func _place(entry: Dictionary) -> void:
	_place_at(entry, _cells[_rng.randi_range(0, _cells.size() - 1)])


func _place_at(entry: Dictionary, c: Vector2i) -> void:
	var jitter := Vector2(_rng.randf_range(-0.8, 0.8), _rng.randf_range(-0.8, 0.8))
	entry["base"] = Vector3((c.x + 0.5) * _cell + jitter.x, 1.0, (c.y + 0.5) * _cell + jitter.y)
	var node: Node3D = entry["node"]
	node.position = entry["base"]
	node.visible = true
	node.scale = Vector3.ONE


func _process(delta: float) -> void:
	_t += delta
	if combo > 0:
		combo_timer -= delta
		if combo_timer <= 0.0:
			combo_dropped.emit(combo)
			combo = 0
			combo_timer = 0.0
	for e in _shards.duplicate():
		var node: Node3D = e["node"]
		if not e["alive"]:
			e["respawn"] -= delta
			if e["respawn"] <= 0.0:
				e["alive"] = true
				_place(e)
			continue
		var ph: float = e["phase"]
		node.position = e["base"] + Vector3(0, sin(_t * 3.0 + ph) * 0.15, 0)
		var pulse := 1.0 + 0.12 * sin(_t * 6.0 + ph)
		node.scale = Vector3(pulse, pulse, pulse)
		if _player:
			var to := node.global_position - (_player.global_position + Vector3(0, 0.9, 0))
			if Vector2(to.x, to.z).length() < PICKUP_RADIUS * magnet_mult and absf(to.y) < 1.6:
				_collect(e)


func _collect(e: Dictionary) -> void:
	e["alive"] = false
	e["respawn"] = RESPAWN_TIME
	var node: Node3D = e["node"]
	node.visible = false
	if e.get("once", false):
		_shards.erase(e)
		node.queue_free()
	collected_count += 1
	var base := BASE_POINTS * (2 if mirror_chance > 0.0 and _luck.randf() < mirror_chance else 1)
	var points := register(node.global_position, e["color"], base, "SHARD")
	collected.emit(node.global_position, combo, points, e["color"])


## Adds a scoring event to the shared combo (shards and kills both chain).
func register(pos: Vector3, color: Color, base: int, label: String) -> int:
	combo = combo + 1 if combo_timer > 0.0 else 1
	combo_timer = combo_window
	best_combo = maxi(best_combo, combo)
	var points := int(round(base * combo * style_mult))
	score += points
	_burst(pos, color)
	_blip.pitch_scale = minf(1.0 + 0.08 * (combo - 1), 2.5)
	_blip.play()
	scored.emit(label, combo, points, color, pos)
	return points


## Drops n one-time shards in a ring around pos (boss rewards). They don't respawn.
func drop_at(pos: Vector3, n: int, radius := 1.6) -> void:
	for i in n:
		var color: Color = NeonPalette.LOOT[i % NeonPalette.LOOT.size()]
		var spr := NeonPalette.pixel_sprite(color, 0.05, "shard")
		add_child(spr)
		var a := TAU * i / n
		var base := Vector3(pos.x + cos(a) * radius, 1.0, pos.z + sin(a) * radius)
		spr.position = base
		_shards.append({"node": spr, "color": color, "phase": _rng.randf() * TAU, "alive": true,
			"respawn": 0.0, "base": base, "once": true})


func reset_run() -> void:
	score = 0
	combo = 0
	combo_timer = 0.0


## For automated screenshots: collect the live shard nearest the player.
func debug_collect_one() -> void:
	var best: Dictionary = {}
	var best_d := INF
	for e in _shards:
		if not e["alive"]:
			continue
		var d: float = (e["node"] as Node3D).global_position.distance_to(_player.global_position)
		if d < best_d:
			best_d = d
			best = e
	if not best.is_empty():
		_collect(best)


func _burst(pos: Vector3, color: Color) -> void:
	var count := int(8 * float(Graphics.get_value("particles")))
	for i in count:
		var p := NeonPalette.pixel_sprite(color if i % 2 == 0 else NeonPalette.CREAM, 0.025, "orb")
		add_child(p)
		p.global_position = pos
		var dir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.2, 1.2), _rng.randf_range(-1, 1)).normalized()
		var tw := p.create_tween().set_parallel(true)
		tw.tween_property(p, "global_position", pos + dir * _rng.randf_range(0.8, 1.6), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(p, "scale", Vector3.ZERO, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(p.queue_free)


## A tiny square-wave "bling" generated in code, so no audio files are needed.
static func _make_blip() -> AudioStreamWAV:
	var rate := 22050
	var length := int(rate * 0.09)
	var data := PackedByteArray()
	data.resize(length * 2)
	for i in length:
		var t := float(i) / rate
		var freq := 880.0 if t < 0.04 else 1320.0
		var square := 1.0 if fmod(t * freq, 1.0) < 0.5 else -1.0
		var env := 1.0 - float(i) / length
		data.encode_s16(i * 2, int(square * env * 9000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav
