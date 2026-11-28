extends Control
## Crisp HUD drawn above the pixel filter: score, combo meter, dash meter,
## crosshair, floating "+points" popups and a small status line.

var _player: Node
var _shards: Node
var _score_label: Label
var _combo_label: Label
var _status: Label
var _shown_score := 0.0
var _score_punch := 0.0
var _combo_punch := 0.0


func setup(player: Node, shards: Node) -> void:
	_player = player
	_shards = shards
	_score_label = _make_label(44, NeonPalette.YELLOW)
	_score_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_label.position = Vector2(-320, 14)
	_score_label.size = Vector2(300, 60)
	_score_label.pivot_offset = Vector2(300, 30)
	add_child(_score_label)
	_combo_label = _make_label(30, NeonPalette.HOT_PINK)
	_combo_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_combo_label.position = Vector2(-320, 66)
	_combo_label.size = Vector2(300, 40)
	_combo_label.pivot_offset = Vector2(300, 20)
	add_child(_combo_label)
	_status = _make_label(15, NeonPalette.CREAM)
	_status.position = Vector2(14, 10)
	add_child(_status)
	_shards.collected.connect(_on_collected)
	_shards.combo_dropped.connect(_on_combo_dropped)


func _make_label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", NeonPalette.NIGHT)
	l.add_theme_constant_override("outline_size", maxi(6, size / 4))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _process(delta: float) -> void:
	if _shards == null:
		return
	# Score counts up quickly instead of jumping: a small, satisfying roll.
	_shown_score = move_toward(_shown_score, _shards.score, maxf(40.0, (_shards.score - _shown_score) * 8.0) * delta)
	_score_label.text = "%d" % int(_shown_score)
	_score_punch = move_toward(_score_punch, 0.0, delta * 4.0)
	_combo_punch = move_toward(_combo_punch, 0.0, delta * 4.0)
	_score_label.scale = Vector2.ONE * (1.0 + _score_punch * 0.35)
	var combo: int = _shards.combo
	_combo_label.visible = combo >= 2
	_combo_label.text = "COMBO x%d" % combo
	_combo_label.scale = Vector2.ONE * (1.0 + _combo_punch * 0.5)
	_combo_label.add_theme_color_override("font_color", NeonPalette.LOOT[combo % NeonPalette.LOOT.size()])
	_status.text = "%s view  |  Graphics %s  |  FPS %d  |  best combo x%d\nWASD move  Space jump  Shift dash  V camera  1/2/3 graphics  Esc menu" % [
		"3rd-person" if _player.third_person else "1st-person", Graphics.preset, Engine.get_frames_per_second(), _shards.best_combo]
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	# Crosshair: four pixel ticks and a dot, outlined so it reads on any wall.
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		draw_rect(Rect2(c + d * 10.0 - Vector2(3, 3) + d * 2.0, Vector2(6, 6)), NeonPalette.NIGHT)
		draw_rect(Rect2(c + d * 10.0 - Vector2(2, 2) + d * 2.0, Vector2(4, 4)), NeonPalette.CREAM)
	draw_rect(Rect2(c - Vector2(2, 2), Vector2(4, 4)), NeonPalette.HOT_PINK)

	# Dash meter under the crosshair: segmented, flashes mint when ready.
	if _player:
		var ratio: float = _player.dash_ready_ratio()
		var segs := 10
		var w := 14.0
		var start := c + Vector2(-segs * (w + 3) * 0.5, 34)
		for i in segs:
			var filled := float(i + 1) / segs <= ratio + 0.001
			var col: Color = NeonPalette.MINT if ratio >= 1.0 else (NeonPalette.CYAN if filled else Color(NeonPalette.NIGHT, 0.7))
			draw_rect(Rect2(start + Vector2(i * (w + 3), 0), Vector2(w, 6)), col)

	# Combo timer bar under the combo text.
	if _shards and _shards.combo >= 2:
		var r: float = _shards.combo_ratio()
		var bar := Rect2(Vector2(size.x - 220, 112), Vector2(200, 8))
		draw_rect(bar, Color(NeonPalette.NIGHT, 0.8))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * r, bar.size.y)), NeonPalette.HOT_PINK if r < 0.3 else NeonPalette.YELLOW)


func _on_collected(pos: Vector3, combo: int, points: int, color: Color) -> void:
	_score_punch = 1.0
	_combo_punch = 1.0
	var cam := get_viewport().get_camera_3d()
	var at := size * 0.5 + Vector2(0, -40)
	if cam and not cam.is_position_behind(pos):
		at = cam.unproject_position(pos)
	var pop := _make_label(26 + mini(combo, 10) * 2, color)
	pop.text = "+%d" % points + ("  x%d!" % combo if combo >= 2 else "")
	pop.position = at - Vector2(40, 20)
	add_child(pop)
	var tw := pop.create_tween().set_parallel(true)
	tw.tween_property(pop, "position:y", pop.position.y - 70, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(pop, "modulate:a", 0.0, 0.8).set_delay(0.35)
	tw.chain().tween_callback(pop.queue_free)


func _on_combo_dropped(final_combo: int) -> void:
	if final_combo < 3:
		return
	var l := _make_label(34, NeonPalette.CYAN)
	l.text = "CHAIN x%d!" % final_combo
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(400, 50)
	l.position = Vector2(size.x * 0.5 - 200, size.y * 0.28)
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "modulate:a", 0.0, 1.2).set_delay(0.5)
	tw.tween_callback(l.queue_free)
