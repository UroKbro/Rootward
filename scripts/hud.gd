extends Control

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const Weapons := preload("res://scripts/weapons.gd")
const W := preload("res://scripts/world/weapon_math.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")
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
var _boss: Node = null
var _boss_ghost := 1.0
var _boss_label: Label
var _boss_card: Control
var _weapons: Node
var _abilities: Node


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
	_boss_label = _make_label(24, NeonPalette.CREAM)
	_boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_label.visible = false
	add_child(_boss_label)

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
func set_weapons(w: Node) -> void:
	_weapons = w


func set_abilities(a: Node) -> void:
	_abilities = a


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


## Boss bar at the top center (null hides it). Reads boss.hp_ratio(), intro_ratio(), boss_name, color.
func set_boss(boss: Node, ghost := 0.0) -> void:
	_boss = boss
	_boss_ghost = ghost
	_boss_label.visible = boss != null
	if boss:
		_boss_label.text = boss.boss_name
		_boss_label.add_theme_color_override("font_color", boss.color)


## Intro card: a full-width pixel banner (UiKit panel) with the boss name and title, for `secs`.
func show_boss_intro(boss_name: String, boss_title: String, color: Color, secs := 2.0) -> void:
	if is_instance_valid(_boss_card):
		_boss_card.queue_free()
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiKit.panel_style(color))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.position = Vector2(-16, size.y * 0.26)
	card.size = Vector2(size.x + 32, 0)
	card.custom_minimum_size = Vector2(size.x + 32, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)
	var warn := UiKit.label("WARNING  BOSS SIGNAL", 16, NeonPalette.HOT_PINK)
	warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(warn)
	var n := UiKit.label(boss_name, 64, color)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(n)
	var t := UiKit.label(boss_title, 24, NeonPalette.CREAM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	add_child(card)
	_boss_card = card
	card.modulate.a = 0.0
	var tw := card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.12)
	tw.tween_property(card, "modulate:a", 0.0, 0.35).set_delay(maxf(0.0, secs - 0.47))
	tw.tween_callback(card.queue_free)


func hide_boss_intro() -> void:
	if is_instance_valid(_boss_card):
		_boss_card.queue_free()
		_boss_card = null


func _process(delta: float) -> void:
	if _shards == null:
		return
	_time += delta
	if _boss and is_instance_valid(_boss):
		var f: float = minf(_boss.hp_ratio(), _boss.intro_ratio())
		_boss_ghost = move_toward(_boss_ghost, f, delta * (0.25 if _boss_ghost - f < 0.15 else 0.6))
		if f > _boss_ghost:
			_boss_ghost = f
		_boss_label.size = Vector2(size.x, 30)
		_boss_label.position = Vector2(0, 8)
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

	_status.text = "%s  |  GFX %s  |  FPS %d  |  BEST x%d\n%s" % [
		"3RD PERSON" if _player.third_person else "1ST PERSON", Graphics.preset.to_upper(),
		Engine.get_frames_per_second(), _shards.best_combo, Inputs.hint_text(Inputs.last_device, Inputs.pad_ps)]
	queue_redraw()


# ------------------------------------------------------------------ drawing

func _px(origin: Vector2, x: float, y: float, w: float, h: float, col: Color) -> void:
	draw_rect(Rect2(origin + Vector2(x, y) * PX, Vector2(w, h) * PX), col)


func _draw() -> void:
	if _player == null:
		return
	_draw_crosshair()
	_draw_vitals()
	_draw_slots()
	_draw_rank_panel()
	_draw_boss_bar()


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
	# THREADS: one pip per dash charge under the meter.
	if _player.max_dash > 1:
		var pw: float = _player.max_dash * 12.0 - 4.0
		for i in _player.max_dash:
			var pc: Color = NeonPalette.MINT if i < _player.dash_charges() else Color(NeonPalette.NIGHT, 0.7)
			draw_rect(Rect2(c + Vector2(-pw * 0.5 + i * 12.0, 46), Vector2(8, 8)), pc)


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
	var low: bool = _player.health / _player.max_health < 0.3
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
	var hp_f: float = _player.health / _player.max_health
	var ghost_f: float = _ghost_hp / _player.max_health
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
	var sh_f: float = _player.shield / _player.max_shield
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

	_draw_weapons(o + Vector2(0, -16 * PX))


## Owned weapons as small pixel chips (icon + key number); the current one is lit in its color,
## with its name, ammo and a charge / energy bar above the row.
func _draw_weapons(wo: Vector2) -> void:
	if _weapons == null:
		return
	var font := UiKit.PixelFont
	var cur: String = _weapons.current
	var cw := 14.0
	var x := 0.0
	for i in Weapons.ORDER.size():
		var id: String = Weapons.ORDER[i]
		if not _weapons.owns(id):
			continue
		var col: Color = Weapons.DEFS[id]["color"]
		var lit := id == cur
		var edge := col if lit else Color("#4b1d7a")
		var bg := Color("#2a0f45") if lit else NeonPalette.NIGHT
		_px(wo, x, 0, cw, 12, bg)
		_px(wo, x, 0, cw, 1, edge)
		_px(wo, x, 11, cw, 1, edge)
		_px(wo, x, 0, 1, 12, edge)
		_px(wo, x + cw - 1, 0, 1, 12, edge)
		var rows: Array = Weapons.ICONS[id]
		for ry in 6:
			for rx in 11:
				var ch: String = rows[ry][rx]
				if ch == ".":
					continue
				var pc: Color = Weapons.icon_color(ch, id)
				if not lit:
					pc = pc.darkened(0.55)
				_px(wo, x + 1.5 + rx, 1.0 + ry, 1, 1, pc)
		draw_string(font, wo + Vector2(x * PX + 6, 11 * PX - 4), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 16,
			NeonPalette.CREAM if lit else Color("#7b2cbf"))
		x += cw + 1
	# Current weapon: name + ammo, then the bar.
	var def: Dictionary = Weapons.DEFS[cur]
	var col: Color = def["color"]
	var label: String = def["name"]
	var fill := 1.0
	match cur:
		"scatter":
			label += "  x%d" % int(_weapons.ammo(cur))
			fill = _weapons.ammo(cur) / float(def["cap"])
		"pipe":
			label += "  %d%%" % int(round(_weapons.ammo(cur)))
			fill = _weapons.ammo(cur) / float(def["cap"])
		"compress":
			label += "  x%d" % int(_weapons.ammo(cur))
			fill = W.charge_ratio(_weapons.charge_t)
		_:
			label += "  INF"
	var lp := wo + Vector2(0, -5 * PX - 2)
	for d in [Vector2(2, 0), Vector2(-2, 0), Vector2(0, 2), Vector2(0, -2)]:
		draw_string(font, lp + d, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, NeonPalette.NIGHT)
	draw_string(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)
	if cur != "ping":
		var cells := 20
		var full: bool = cur == "compress" and fill >= 0.999
		for i in cells:
			var on := float(i + 1) / cells <= fill + 0.001
			var cc: Color = NeonPalette.YELLOW if full and fmod(_time * 8.0, 2.0) < 1.0 else col
			_px(wo, i * 1.35, -3.5, 1.0, 2, cc if on else Color("#2a0f45"))


# ------------------------------------------------------------------ melee + ability slots

const SLOT := 64.0
const SLOT_PITCH := 124.0


## Bottom right: the melee slot (F) and the two ability slots (Q, E): square pixel frames, icon,
## a dark cooldown wipe that drains downward with the seconds left, and the key badge + name below.
func _draw_slots() -> void:
	if _weapons == null:
		return
	var y := size.y - 24.0 - 28.0 - SLOT
	var x := size.x - 24.0 - 158.0 - SLOT_PITCH * 2.0 # room for the longest name (READ-ONLY) under the last slot
	var mdef: Dictionary = Defs.MELEE[Game.loadout.melee]
	_draw_slot(Vector2(x, y), UiKit.prompt_key("melee"), mdef["name"], mdef["icon"], mdef["color"], _weapons.melee_ratio(), 0.0, false, false)
	for i in 2:
		var id: String = Game.loadout.abilities[i]
		var o := Vector2(x + SLOT_PITCH * (i + 1), y)
		var key := UiKit.prompt_key("ability_1" if i == 0 else "ability_2")
		if id == "":
			_draw_slot(o, key, "EMPTY", [], Color("#7b2cbf"), 0.0, 0.0, true, false)
		elif _abilities == null:
			continue
		else:
			var d: Dictionary = Defs.DEFS[id]
			_draw_slot(o, key, d["name"], d["icon"], d["color"], _abilities.cooldown_ratio(i),
				_abilities.cooldown_left(i), false, _abilities.is_running(i))


func _draw_slot(o: Vector2, key: String, label: String, icon: Array, col: Color, wipe: float, secs: float,
		empty: bool, running: bool) -> void:
	var font := UiKit.PixelFont
	var box := Rect2(o, Vector2(SLOT, SLOT))
	var edge := Color("#4b1d7a") if empty else col
	if running and fmod(_time * 8.0, 2.0) < 1.0:
		edge = NeonPalette.CREAM
	draw_rect(Rect2(o + Vector2(4, 4), box.size), NeonPalette.NIGHT) # drop shadow
	draw_rect(box, Color("#2a0f45"))
	draw_rect(Rect2(o + Vector2(4, 4), box.size - Vector2(8, 8)), Color(NeonPalette.NIGHT, 0.55))
	if not icon.is_empty():
		var lit := wipe <= 0.0
		var ic := col if lit else col.darkened(0.45)
		Defs.draw_icon(self, icon, ic, Rect2(o, box.size), 6.0)
	if wipe > 0.0:
		var h := (SLOT - 8.0) * wipe
		draw_rect(Rect2(o + Vector2(4, 4), Vector2(SLOT - 8.0, h)), Color(NeonPalette.NIGHT, 0.72))
		if secs > 0.0:
			var t := "%d" % int(ceil(secs))
			var ts := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
			var tp := o + Vector2((SLOT - ts.x) * 0.5, SLOT * 0.5 + 9.0)
			for d in [Vector2(2, 0), Vector2(-2, 0), Vector2(0, 2), Vector2(0, -2)]:
				draw_string(font, tp + d, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, NeonPalette.NIGHT)
			draw_string(font, tp, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, NeonPalette.CREAM)
	# 4 px border.
	draw_rect(Rect2(o, Vector2(SLOT, 4)), edge)
	draw_rect(Rect2(o + Vector2(0, SLOT - 4), Vector2(SLOT, 4)), edge)
	draw_rect(Rect2(o, Vector2(4, SLOT)), edge)
	draw_rect(Rect2(o + Vector2(SLOT - 4, 0), Vector2(4, SLOT)), edge)
	# Key badge + name under the slot.
	var by := o.y + SLOT + 6.0
	var kw := maxf(24.0, font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 10.0)
	draw_rect(Rect2(Vector2(o.x, by), Vector2(kw, 24)), NeonPalette.CREAM if not empty else Color("#4b1d7a"))
	draw_string(font, Vector2(o.x + 5, by + 19), key, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, NeonPalette.NIGHT)
	var lp := Vector2(o.x + kw + 6.0, by + 19)
	for d in [Vector2(2, 0), Vector2(-2, 0), Vector2(0, 2), Vector2(0, -2)]:
		draw_string(font, lp + d, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, NeonPalette.NIGHT)
	draw_string(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col if not empty else Color("#7b2cbf"))


const BOSS_BAR_W := 120
const BOSS_BAR_ROWS := 5


## Same slanted segmented pixel bar as HP, in the boss's color, with phase notches at 66%/33%.
func _draw_boss_bar() -> void:
	if _boss == null or not is_instance_valid(_boss):
		return
	var f: float = minf(_boss.hp_ratio(), _boss.intro_ratio())
	var w := (BOSS_BAR_W + BOSS_BAR_ROWS) * PX
	var o := Vector2(floorf((size.x - w) * 0.5), 44.0)
	var col: Color = _boss.color
	UiKit.draw_segmented_bar(self, o, PX, BOSS_BAR_W, BOSS_BAR_ROWS, f, _boss_ghost,
		col, NeonPalette.CREAM, Color("#2a0f45"), 8, true, Color.WHITE, Color("#4b1d7a"))
	# Phase notches: a night gap through the bar and cream ticks above and below it.
	for th in [0.66, 0.33]:
		var x := floorf(BOSS_BAR_W * th)
		for r in BOSS_BAR_ROWS:
			var sl := BOSS_BAR_ROWS - 1 - r
			_px(o, sl + x, r, 1, 1, NeonPalette.NIGHT)
		_px(o, BOSS_BAR_ROWS - 1 + x, -2, 1, 2, NeonPalette.CREAM)
		_px(o, x, BOSS_BAR_ROWS, 1, 2, NeonPalette.CREAM)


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
