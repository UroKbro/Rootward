extends Control

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
## Crisp HUD drawn above the pixel filter, in the Silkscreen pixel font.
## - Bottom left: "vitals" panel: pixel heart badge, slanted segmented HP bar with a
##   chip-damage trail, and a cyan shield bar underneath. Weapon chip beside it.
## - Top right: score, combo, and the SYNC rank panel with a live event feed.
## - Center: crosshair, segmented dash meter, hit marker.

const PX := 4.0 # one "art pixel" of the HUD, in screen pixels

const RANKS := [
	# threshold, letter, name, color
	[0.0, "D", "DORMANT", Color("#7b2cbf")],
	[20.0, "C", "CACHED", Color("#19d3ff")],
	[45.0, "B", "BUFFERED", Color("#2ef2a8")],
	[75.0, "A", "ACCELERATED", Color("#ffd23f")],
	[110.0, "S", "SUPERUSER", Color("#ff9f1c")],
	[150.0, "R", "ROOT ACCESS", Color("#ff2e88")],
]

var _player: Node
var _shards: Node
var _enemies: Node
var _score_label: Label
var _combo_label: Label
var _status: Label
var _rank_letter: Label
var _rank_name: Label
var _feed: VBoxContainer
var _hp_text: Label
var _banner: Label
var _floor_label: Label
var _objective: Label
var _shown_score := 0.0
var _score_punch := 0.0
var _combo_punch := 0.0
var _ghost_hp := 100.0 # trails behind real HP to show chip damage
var _hurt_shake := 0.0
var _hitmarker := 0.0
var _style := 0.0 # 0..~180, decays; drives the rank
var _rank_idx := 0
var _rank_punch := 0.0
var _time := 0.0


func setup(player: Node, shards: Node, enemies: Node) -> void:
	_player = player
	_shards = shards
	_enemies = enemies
	_score_label = _make_label(48, NeonPalette.YELLOW)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_score_label)
	_combo_label = _make_label(24, NeonPalette.HOT_PINK)
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_combo_label)
	_status = _make_label(16, NeonPalette.CREAM)
	_status.position = Vector2(16, 76)
	add_child(_status)
	_rank_letter = _make_label(64, NeonPalette.VIOLET)
	add_child(_rank_letter)
	_rank_name = _make_label(16, NeonPalette.CREAM)
	add_child(_rank_name)
	_feed = VBoxContainer.new()
	_feed.add_theme_constant_override("separation", 2)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_feed)
	_hp_text = _make_label(16, NeonPalette.CREAM)
	add_child(_hp_text)
	_banner = _make_label(48, NeonPalette.HOT_PINK)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.modulate.a = 0.0
	add_child(_banner)
	_floor_label = _make_label(24, NeonPalette.YELLOW)
	add_child(_floor_label)
	_objective = _make_label(16, NeonPalette.CREAM)
	add_child(_objective)

	_shards.scored.connect(_on_scored)
	_shards.combo_dropped.connect(_on_combo_dropped)
	_player.damaged.connect(_on_damaged)
	_player.fired.connect(func(hit: bool):
		if hit:
			_hitmarker = 0.18)


func _make_label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", NeonPalette.NIGHT)
	l.add_theme_constant_override("outline_size", maxi(6, size / 4))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Top-left floor title: "FLOOR n/N  <NAME>".
func set_floor_label(text: String) -> void:
	_floor_label.text = text


## Line under the floor title (exit lock state).
func set_objective(text: String, color: Color) -> void:
	_objective.text = text
	_objective.add_theme_color_override("font_color", color)


## Jump the rolling score to the real value (a new floor starts with the run's score).
func snap_score() -> void:
	_shown_score = _shards.score


func show_banner(text: String, color: Color) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	_banner.size = Vector2(size.x, 60)
	_banner.position = Vector2(0, size.y * 0.3)
	_banner.modulate.a = 1.0
	_banner.scale = Vector2.ONE * 1.4
	_banner.pivot_offset = Vector2(size.x * 0.5, 30)
	var tw := _banner.create_tween()
	tw.tween_property(_banner, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_BACK)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.6).set_delay(0.9)


func _process(delta: float) -> void:
	if _shards == null:
		return
	_time += delta
	# Score rolls up instead of jumping.
	_shown_score = move_toward(_shown_score, _shards.score, maxf(60.0, absf(_shards.score - _shown_score) * 8.0) * delta)
	_score_punch = move_toward(_score_punch, 0.0, delta * 4.0)
	_combo_punch = move_toward(_combo_punch, 0.0, delta * 4.0)
	_rank_punch = move_toward(_rank_punch, 0.0, delta * 3.0)
	_hurt_shake = move_toward(_hurt_shake, 0.0, delta * 3.0)
	_hitmarker = maxf(_hitmarker - delta, 0.0)
	_ghost_hp = move_toward(_ghost_hp, _player.health, delta * (25.0 if _ghost_hp - _player.health < 30.0 else 60.0))
	if _player.health > _ghost_hp:
		_ghost_hp = _player.health
	_style = maxf(0.0, _style - delta * (6.0 + _style * 0.05))

	var right := size.x - 24.0
	_score_label.size = Vector2(320, 56)
	_score_label.position = Vector2(right - 320, 10)
	_score_label.pivot_offset = Vector2(320, 28)
	_score_label.text = "%07d" % int(_shown_score)
	_score_label.scale = Vector2.ONE * (1.0 + _score_punch * 0.25)
	var combo: int = _shards.combo
	_combo_label.size = Vector2(320, 30)
	_combo_label.position = Vector2(right - 320, 64)
	_combo_label.pivot_offset = Vector2(320, 15)
	_combo_label.visible = combo >= 2
	_combo_label.text = "COMBO x%d" % combo
	_combo_label.scale = Vector2.ONE * (1.0 + _combo_punch * 0.4)
	_combo_label.add_theme_color_override("font_color", NeonPalette.LOOT[combo % NeonPalette.LOOT.size()])

	# Rank panel.
	var new_idx := 0
	for i in RANKS.size():
		if _style >= RANKS[i][0]:
			new_idx = i
	if new_idx > _rank_idx:
		_rank_punch = 1.0
	_rank_idx = new_idx
	var rank: Array = RANKS[_rank_idx]
	var panel_top := 128.0
	_rank_letter.text = rank[1]
	_rank_letter.add_theme_color_override("font_color", rank[3])
	_rank_letter.position = Vector2(right - 236, panel_top - 6)
	_rank_letter.pivot_offset = Vector2(24, 36)
	_rank_letter.scale = Vector2.ONE * (1.0 + _rank_punch * 0.6)
	_rank_name.text = rank[2]
	_rank_name.add_theme_color_override("font_color", rank[3])
	_rank_name.position = Vector2(right - 180, panel_top + 16)
	_feed.position = Vector2(right - 236, panel_top + 84)
	_feed.size = Vector2(228, 160)

	_floor_label.position = Vector2(16, 12)
	_objective.position = Vector2(16, 46)

	var bottom := size.y - 24.0
	_hp_text.text = "%d" % int(ceil(_player.health))
	_hp_text.position = Vector2(24 + 84 * PX, bottom - 20 * PX)

	_status.text = "%s  |  GFX %s  |  FPS %d  |  BEST x%d\nWASD MOVE  SPACE JUMP  SHIFT DASH  CLICK SHOOT  V CAMERA  ESC MENU" % [
		"3RD PERSON" if _player.third_person else "1ST PERSON", Graphics.preset.to_upper(),
		Engine.get_frames_per_second(), _shards.best_combo]
	queue_redraw()


# ------------------------------------------------------------------ drawing

func _px(origin: Vector2, x: float, y: float, w: float, h: float, col: Color) -> void:
	draw_rect(Rect2(origin + Vector2(x, y) * PX, Vector2(w, h) * PX), col)


func _draw() -> void:
	if _player == null:
		return
	_draw_crosshair()
	_draw_vitals()
	_draw_rank_panel()


func _draw_crosshair() -> void:
	var c := (size * 0.5).floor()
	var col := NeonPalette.HOT_PINK if _hitmarker > 0.0 else NeonPalette.CREAM
	var gap := 10.0 + (6.0 if _hitmarker > 0.0 else 0.0)
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		draw_rect(Rect2(c + d * gap - Vector2(3, 3), Vector2(6, 6)), NeonPalette.NIGHT)
		draw_rect(Rect2(c + d * gap - Vector2(2, 2), Vector2(4, 4)), col)
	draw_rect(Rect2(c - Vector2(2, 2), Vector2(4, 4)), NeonPalette.HOT_PINK)
	if _hitmarker > 0.0:
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_rect(Rect2(c + d * 18.0 - Vector2(3, 3), Vector2(6, 6)), NeonPalette.YELLOW)

	# Segmented dash meter.
	var ratio: float = _player.dash_ready_ratio()
	var segs := 10
	var w := 12.0
	var start := c + Vector2(-segs * (w + 3) * 0.5, 34)
	for i in segs:
		var filled := float(i + 1) / segs <= ratio + 0.001
		var dc: Color = NeonPalette.MINT if ratio >= 1.0 else (NeonPalette.CYAN if filled else Color(NeonPalette.NIGHT, 0.7))
		draw_rect(Rect2(start + Vector2(i * (w + 3), 0), Vector2(w, 6)), dc)


## Pixel heart, 9x8 art pixels.
const HEART := [
	".XX...XX.",
	"XHHX.XXXX",
	"XHXXXXXXX",
	"XXXXXXXXX",
	".XXXXXXX.",
	"..XXXXX..",
	"...XXX...",
	"....X....",
]


func _draw_vitals() -> void:
	var shake := Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _hurt_shake * 6.0
	var o := Vector2(24, size.y - 24 - 22 * PX).floor() + shake
	var low: bool = _player.health / _player.MAX_HEALTH < 0.3
	var pulse := 0.5 + 0.5 * sin(_time * (10.0 if low else 3.0))

	# Diamond badge behind the heart.
	var badge_col := NeonPalette.HOT_PINK if low and pulse > 0.5 else Color("#4b1d7a")
	for r in 11:
		var half := 5 - absi(r - 5)
		_px(o, 6 - half - 1, r, half * 2 + 3, 1, NeonPalette.NIGHT)
		_px(o, 6 - half, r, half * 2 + 1, 1, badge_col)
	# Heart (beats faster when low).
	var beat := 1 if pulse > 0.8 else 0
	for y in HEART.size():
		for x in HEART[y].length():
			var ch: String = HEART[y][x]
			if ch == ".":
				continue
			var hc := NeonPalette.CREAM if ch == "H" else NeonPalette.HOT_PINK
			_px(o, 2 + x - beat * 0, 1.5 + y - beat * 0.0, 1, 1, hc)

	# HP bar: slanted, segmented every 10 HP, chip trail in cream.
	var bx := 15.0
	var bw := 60
	var rows := 5
	var hp_f: float = _player.health / _player.MAX_HEALTH
	var ghost_f: float = _ghost_hp / _player.MAX_HEALTH
	var fill_col := NeonPalette.HOT_PINK
	var top_col := Color("#ff6b6b")
	var bot_col := Color("#8a1f5c")
	if low and pulse > 0.6:
		fill_col = fill_col.lightened(0.25)
		top_col = top_col.lightened(0.25)
		bot_col = bot_col.lightened(0.25)
	UiKit.draw_segmented_bar(self, o + Vector2(bx, 2) * PX, PX, bw, rows, hp_f, ghost_f,
		fill_col, NeonPalette.CREAM, Color("#2a0f45"), 6, true, top_col, bot_col)
	# Arrow cap on the right end.
	for r in rows:
		var slant := rows - 1 - r
		var cap := 2 - absi(r - 2)
		_px(o, bx + slant + bw, 2 + r, cap + 1, 1, NeonPalette.HOT_PINK if hp_f >= 0.999 else Color("#4b1d7a"))

	# Shield: 6 slanted cyan cells under the HP bar.
	var sh_f: float = _player.shield / _player.MAX_SHIELD
	var cells := 6
	var cw := 8
	for i in cells:
		var cell_fill := clampf(sh_f * cells - i, 0.0, 1.0)
		for r in 3:
			var slant := 2 - r
			var x0 := bx + 2 + i * (cw + 1) + slant
			_px(o, x0 - 0.0, 9 + r, cw, 1, Color("#123a6b"))
			if cell_fill > 0.0:
				_px(o, x0, 9 + r, cw * cell_fill, 1, NeonPalette.CYAN if r < 2 else Color("#3a6bff"))

	# Weapon chip: "PING-1" pixel blaster icon in a cyan outline box.
	var wo := o + Vector2(0, -16 * PX)
	_px(wo, 0, 0, 26, 12, NeonPalette.NIGHT)
	_px(wo, 0, 0, 26, 1, NeonPalette.CYAN)
	_px(wo, 0, 11, 26, 1, NeonPalette.CYAN)
	_px(wo, 0, 0, 1, 12, NeonPalette.CYAN)
	_px(wo, 25, 0, 1, 12, NeonPalette.CYAN)
	_px(wo, 4, 3, 16, 3, NeonPalette.CYAN) # barrel + body
	_px(wo, 20, 4, 2, 1, NeonPalette.YELLOW) # muzzle
	_px(wo, 6, 6, 4, 4, NeonPalette.CYAN) # grip
	_px(wo, 11, 6, 2, 2, NeonPalette.CYAN) # trigger guard
	_px(wo, 8, 4, 8, 1, NeonPalette.HOT_PINK) # energy line


func _draw_rank_panel() -> void:
	var right := size.x - 24.0
	var top := 128.0
	var w := 236.0
	var rect := Rect2(Vector2(right - w - 8, top - 8), Vector2(w + 8, 280))
	draw_rect(rect, Color(NeonPalette.NIGHT, 0.75))
	var rank_col: Color = RANKS[_rank_idx][3]
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 4)), rank_col)
	draw_rect(Rect2(rect.position + Vector2(0, rect.size.y - 4), Vector2(rect.size.x, 4)), rank_col)
	# Style meter toward the next rank.
	var lo: float = RANKS[_rank_idx][0]
	var hi: float = RANKS[mini(_rank_idx + 1, RANKS.size() - 1)][0]
	var f := 1.0 if hi <= lo else clampf((_style - lo) / (hi - lo), 0.0, 1.0)
	var mb := Rect2(Vector2(right - 180, top + 44), Vector2(172, 8))
	draw_rect(mb, Color("#2a0f45"))
	draw_rect(Rect2(mb.position, Vector2(mb.size.x * f, mb.size.y)), rank_col)
	if _shards.combo >= 2:
		var cr: float = _shards.combo_ratio()
		var cb := Rect2(Vector2(right - 180, top + 58), Vector2(172, 4))
		draw_rect(Rect2(cb.position, Vector2(cb.size.x * cr, cb.size.y)), NeonPalette.HOT_PINK if cr < 0.3 else NeonPalette.YELLOW)


# ------------------------------------------------------------------ events

func _on_scored(label: String, combo: int, points: int, color: Color, pos: Vector3) -> void:
	_score_punch = 1.0
	_combo_punch = 1.0
	_style += (10.0 if label == "SHARD" else 18.0) + combo * 2.0
	_push_feed("+ %s" % label, color)
	if combo >= 2 and combo % 3 == 0:
		_push_feed("COMBO x%d" % combo, NeonPalette.YELLOW)
	# Floating "+points" popup at the world position.
	var cam := get_viewport().get_camera_3d()
	var at := size * 0.5 + Vector2(0, -40)
	if cam and not cam.is_position_behind(pos):
		at = cam.unproject_position(pos)
	var pop := _make_label(24 if combo < 5 else 32, color)
	pop.text = "+%d" % points + ("  x%d!" % combo if combo >= 2 else "")
	pop.position = at - Vector2(40, 20)
	add_child(pop)
	var tw := pop.create_tween().set_parallel(true)
	tw.tween_property(pop, "position:y", pop.position.y - 70, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(pop, "modulate:a", 0.0, 0.8).set_delay(0.35)
	tw.chain().tween_callback(pop.queue_free)


func _push_feed(text: String, color: Color) -> void:
	var l := _make_label(16, color)
	l.text = text
	_feed.add_child(l)
	_feed.move_child(l, 0)
	while _feed.get_child_count() > 7:
		_feed.get_child(_feed.get_child_count() - 1).free()
	var tw := l.create_tween()
	tw.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(3.0)
	tw.tween_callback(l.queue_free)


func _on_combo_dropped(final_combo: int) -> void:
	if final_combo >= 3:
		_push_feed("CHAIN x%d END" % final_combo, NeonPalette.CYAN)


func _on_damaged(amount: int) -> void:
	_hurt_shake = 1.0
	_style = maxf(0.0, _style - amount * 1.5)
	_push_feed("- %d INTEGRITY" % amount, NeonPalette.HOT_PINK)
