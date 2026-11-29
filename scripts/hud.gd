extends Control

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Crosshairs := preload("res://scripts/meta/crosshairs.gd")
const HD := preload("res://scripts/ui/hud/hud_draw.gd")
const HudInfo := preload("res://scripts/world/hud_info.gd")
const Story := preload("res://scripts/world/story.gd")
const StagePanel := preload("res://scripts/ui/hud/stage_panel.gd")
const ItemsBar := preload("res://scripts/ui/hud/items_bar.gd")
const ScorePanel := preload("res://scripts/ui/hud/score_panel.gd")
const WeaponPanel := preload("res://scripts/ui/hud/weapon_panel.gd")
const VitalsPanel := preload("res://scripts/ui/hud/vitals_panel.gd")
const SkillsPanel := preload("res://scripts/ui/hud/skills_panel.gd")
## Crisp, borderless HUD drawn above the pixel filter in the Silkscreen pixel font, laid out after NK's
## slim v2 reference (docs/reference/hud_reference_v2.png): text and bars sit on the view with a dark
## pixel outline, no panel boxes. Each block is its own Control under scripts/ui/hud/ and redraws only
## when the values it shows change:
## - top left: STAGE tag, folder, run timer + PAR, threat // mood + LVL, floor progress, one objective
## - top centre: "[TAB] ITEMS (n)" chip (dot = something new); boss bar under it on boss floors
## - top right: $ / shards / score on one line, then the compact style rank
## - bottom left: weapon line + chips, HP line with one HP+shield bar and dash pips
## - bottom right: "[G] LOOT · [H] HIDE HUD" hint and the F / Q / E skill slots (R once it exists)
## - centre: crosshair with HP (left) and dash (right) arcs, hit marker, banners and score popups
## HIDE HUD (H / pad Select) leaves only the crosshair and the HP block. FPS shows only with --fps.

const MARGIN := 16.0
const BOSS_BAR_W := 100
const BOSS_BAR_ROWS := 5
const PX := 4.0

var player: Node
var shards: Node
var enemies: Node
var weapons: Node
var abilities: Node
var world: Node
var hud_hidden := false
var show_fps := "--fps" in OS.get_cmdline_user_args() ## debug toggle: FPS after the par time

var _stage: Control
var _items: Control
var _score: Control
var _weapon: Control
var _vitals: Control
var _skills: Control
var _panels: Array[Control] = []

var _banner: Label
var _hitmarker := 0.0
var _boss: Node = null
var _boss_ghost := 1.0
var _draw_sig: Array = []
var _boss_label: Label
var _boss_card: Control
var _beat_card: Control


func setup(p: Node, s: Node, e: Node) -> void:
	player = p
	shards = s
	enemies = e
	_stage = _add_panel(StagePanel)
	_items = _add_panel(ItemsBar)
	_score = _add_panel(ScorePanel)
	_weapon = _add_panel(WeaponPanel)
	_vitals = _add_panel(VitalsPanel)
	_skills = _add_panel(SkillsPanel)
	_banner = UiKit.label("", 48, NeonPalette.HOT_PINK)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.modulate.a = 0.0
	add_child(_banner)
	_boss_label = UiKit.label("", 24, NeonPalette.CREAM)
	_boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_label.visible = false
	add_child(_boss_label)
	shards.scored.connect(_on_scored)
	player.damaged.connect(func(_a): _vitals.hurt())
	player.fired.connect(func(hit: bool):
		if hit:
			_hitmarker = 0.18)
	var isetup := get_node_or_null("/root/InputSetup")
	if isetup != null:
		isetup.device_changed.connect(func(_d):
			for pn in _panels:
				pn.force())
	set_hidden(Game.hud_hidden)
	_layout()
	# Stretch keeps the virtual size when the window scales, so RESIZED alone misses it.
	get_window().size_changed.connect(_layout)


func _add_panel(script: Script) -> Control:
	var c := Control.new()
	c.set_script(script)
	add_child(c)
	c.setup(self)
	_panels.append(c)
	return c


func set_weapons(w: Node) -> void:
	weapons = w


func set_abilities(a: Node) -> void:
	abilities = a


## game_world: floor state for the stage panel (objective, exit distance, par, mood).
func set_world(w: Node) -> void:
	world = w


## Jump the rolling score to the real value (a new floor starts with the run's score).
func snap_score() -> void:
	_vitals.ghost = player.health
	_score.snap()


func toggle_hidden() -> void:
	set_hidden(not hud_hidden)


## HIDE HUD: only the crosshair and the HP panel stay.
func set_hidden(on: bool) -> void:
	hud_hidden = on
	Game.hud_hidden = on
	for pn in _panels:
		pn.visible = not on or pn == _vitals
		pn.force()
	_boss_label.visible = _boss != null and not hud_hidden


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _stage != null:
		_layout()


func _layout() -> void:
	var m := MARGIN
	# Window pixels per HUD pixel: under 0.9 (below 1280x720) the 8 px lines would render at ~6 px.
	var vh := get_viewport_rect().size.y
	var win_h := float(get_window().size.y) if get_window() != null else vh
	HD.large_small = vh > 0.0 and win_h / vh < 0.9
	_stage.size = _stage.panel_size()
	_score.size = _score.panel_size()
	_stage.position = Vector2(m, m)
	_score.position = Vector2(size.x - m - _score.size.x, m)
	_vitals.position = Vector2(m, size.y - m - _vitals.size.y)
	_weapon.position = Vector2(m, _vitals.position.y - 10.0 - _weapon.size.y)
	_skills.position = Vector2(size.x - m - _skills.size.x, size.y - m - _skills.size.y)
	# Items chip: centred in the gap between the stage block and the score line.
	var left := _stage.position.x + _stage.size.x
	var right: float = _score.position.x + _score.size.x - _score.line_width()
	_items.position.y = m
	_items.center_x = roundf((left + right) * 0.5)
	_items.max_w = right - left - 24.0
	for pn in _panels:
		pn.force()


# ------------------------------------------------------------------ floor state for the panels

## Boss name on boss floors, else the floor's folder name.
func threat_name() -> String:
	if world != null and world.is_boss_floor:
		if world.boss != null and is_instance_valid(world.boss):
			return world.boss.boss_name
		return Game.boss_info(Game.floor_index)["name"]
	return Game.floor_name(Game.floor_index)


## 0..1 through the current floor's objective.
func floor_progress() -> float:
	if world == null:
		return 0.0
	if world.unlocked or world.boss_down:
		return 1.0
	if world.is_boss_floor:
		if world.boss != null and is_instance_valid(world.boss):
			return 1.0 - clampf(world.boss.hp_ratio(), 0.0, 1.0)
		return 0.0
	return clampf(float(world.enemies.quota_kills()) / maxf(1.0, world.kills_needed), 0.0, 1.0)


## The one objective line: [text, exit open, distance text]. Exit open -> "EXIT OPEN: ENTER PORTAL"
## with "^ 64M" (Silkscreen has no triangle glyph); else "SLAY GUARDIANS k/n" or "DEFEAT <BOSS>".
func objective_line() -> Array:
	if world == null:
		return ["", false, ""]
	if world.unlocked:
		return ["EXIT OPEN: ENTER PORTAL", true, "^ %dM" % exit_distance()]
	if world.is_boss_floor:
		return ["DEFEAT %s" % threat_name(), false, ""]
	var k: int = mini(world.enemies.quota_kills(), world.kills_needed)
	return ["SLAY GUARDIANS %d/%d" % [k, world.kills_needed], false, ""]


## Floor par "m:ss": 45 s + 6 s per enemy in the kill quota (scripts/world/hud_info.gd).
func par_text() -> String:
	return HudInfo.format_par(HudInfo.par_seconds(world.kills_needed if world != null else 0))


## Mood word for the floor's palette theme, shown after the threat.
func mood_name() -> String:
	if world == null:
		return HudInfo.mood_name(0)
	return HudInfo.mood_name(int(world.floor_data.get("theme", 0)))


## Metres to the exit portal, flat.
func exit_distance() -> int:
	if world == null:
		return 0
	var d := Vector2(player.global_position.x - world.exit_pos.x, player.global_position.z - world.exit_pos.z)
	return int(round(d.length()))


# ------------------------------------------------------------------ banner, boss

func show_banner(text: String, color: Color) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	_banner.size = Vector2(size.x, 60)
	_banner.position = Vector2(0, roundf(size.y * 0.36))
	_banner.modulate.a = 1.0
	_banner.scale = Vector2.ONE * 1.4
	_banner.pivot_offset = Vector2(size.x * 0.5, 30)
	var tw := _banner.create_tween()
	tw.tween_property(_banner, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_BACK)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.6).set_delay(0.9)


## Floor-start story banner: 1-2 short lines for about 3 s under the floor name. Never takes input.
func show_story_beat(text: String, secs := 3.0) -> void:
	if is_instance_valid(_beat_card):
		_beat_card.queue_free()
	var lines := Story.split_lines(text)
	if lines.is_empty():
		return
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.VIOLET))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	card.add_child(box)
	for ln in lines:
		var l := UiKit.label(String(ln), 24, NeonPalette.CREAM)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var row := CenterContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.position = Vector2(0, roundf(size.y * 0.36 + 76.0))
	row.size = Vector2(size.x, 120)
	row.add_child(card)
	add_child(row)
	_beat_card = row
	row.modulate.a = 0.0
	var tw := row.create_tween()
	tw.tween_property(row, "modulate:a", 1.0, 0.25)
	tw.tween_property(row, "modulate:a", 0.0, 0.45).set_delay(maxf(0.0, secs - 0.7))
	tw.tween_callback(row.queue_free)


## Boss bar under the items bar (null hides it). Reads boss.hp_ratio(), intro_ratio(), boss_name, color.
func set_boss(boss: Node, ghost := 0.0) -> void:
	_boss = boss
	_boss_ghost = ghost
	_boss_label.visible = boss != null and not hud_hidden
	if boss:
		_boss_label.text = boss.boss_name
		_boss_label.add_theme_color_override("font_color", boss.color)


## Intro card: a full-width pixel banner (UiKit panel) with the boss name and title, for `secs`.
func show_boss_intro(boss_name: String, boss_title: String, color: Color, secs := 2.0, intro := "", taunt := "") -> void:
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
	if intro != "":
		var il := UiKit.label(intro, 16, NeonPalette.MINT)
		il.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		il.autowrap_mode = TextServer.AUTOWRAP_WORD
		box.add_child(il)
	if taunt != "":
		var tl := UiKit.label("\"%s\"" % taunt, 24, NeonPalette.YELLOW)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD
		box.add_child(tl)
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
	if shards == null:
		return
	_hitmarker = maxf(_hitmarker - delta, 0.0)
	if _boss and is_instance_valid(_boss):
		var f: float = minf(_boss.hp_ratio(), _boss.intro_ratio())
		_boss_ghost = move_toward(_boss_ghost, f, delta * (0.25 if _boss_ghost - f < 0.15 else 0.6))
		if f > _boss_ghost:
			_boss_ghost = f
		_boss_label.size = Vector2(size.x, 30)
		_boss_label.position = Vector2(0, 80)
	for pn in _panels:
		pn.tick(delta)
	var sig := _draw_signature()
	if sig != _draw_sig:
		_draw_sig = sig
		queue_redraw()


## What _draw() paints (crosshair, arcs, boss bar); it redraws only when this changes.
func _draw_signature() -> Array:
	if player == null:
		return []
	var dash_f := 1.0
	if player.max_dash > 0:
		var partial: float = player.dash_refill_ratio() if player.dash_charges() < player.max_dash else 0.0
		dash_f = (player.dash_charges() + partial) / float(player.max_dash)
	var boss_sig := [0.0, 0.0]
	if _boss != null and is_instance_valid(_boss):
		boss_sig = [int(minf(_boss.hp_ratio(), _boss.intro_ratio()) * 200.0), int(_boss_ghost * 200.0), _boss.get_instance_id()]
	return [_hitmarker > 0.0, int(clampf(player.health / player.max_health, 0.0, 1.0) * 60.0),
		int(dash_f * 60.0), hud_hidden, boss_sig, size, Game.cosmetics.get("crosshair", "cross")]


# ------------------------------------------------------------------ drawing (crosshair, boss bar)

func _draw() -> void:
	if player == null:
		return
	_draw_crosshair()
	if not hud_hidden:
		_draw_boss_bar()


func _draw_crosshair() -> void:
	var c := (size * 0.5).floor()
	var col := NeonPalette.HOT_PINK if _hitmarker > 0.0 else NeonPalette.CREAM
	var gap := 8.0 + (5.0 if _hitmarker > 0.0 else 0.0)
	Crosshairs.draw(self, c, String(Game.cosmetics.get("crosshair", "cross")), col, gap)
	if _hitmarker > 0.0:
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_rect(Rect2(c + d * 16.0 - Vector2(3, 3), Vector2(6, 6)), NeonPalette.YELLOW)
	# Arcs: HP on the left (fills upward), dash on the right (charges + the recharging one).
	var hp_f := clampf(player.health / player.max_health, 0.0, 1.0)
	var dash_f := 1.0
	if player.max_dash > 0:
		var partial: float = player.dash_refill_ratio() if player.dash_charges() < player.max_dash else 0.0
		dash_f = (player.dash_charges() + partial) / float(player.max_dash)
	_arc(c, 30.0, PI * 0.75, PI * 0.5, hp_f, NeonPalette.HOT_PINK)
	_arc(c, 30.0, PI * 0.25, -PI * 0.5, dash_f, NeonPalette.CYAN if dash_f >= 1.0 else Color("#3a6bff"))


func _arc(c: Vector2, r: float, start: float, span: float, f: float, col: Color) -> void:
	draw_arc(c, r, start, start + span, 12, Color(NeonPalette.NIGHT, 0.55), 6.0, false)
	if f > 0.0:
		draw_arc(c, r, start, start + span * f, maxi(2, int(12 * f)), col, 3.0, false)


## Same slanted segmented pixel bar as HP, in the boss's color, with phase notches at 66%/33%.
func _draw_boss_bar() -> void:
	if _boss == null or not is_instance_valid(_boss):
		return
	var f: float = minf(_boss.hp_ratio(), _boss.intro_ratio())
	var w := (BOSS_BAR_W + BOSS_BAR_ROWS) * PX
	var o := Vector2(floorf((size.x - w) * 0.5), 112.0)
	var col: Color = _boss.color
	UiKit.draw_segmented_bar(self, o, PX, BOSS_BAR_W, BOSS_BAR_ROWS, f, _boss_ghost,
		col, NeonPalette.CREAM, Color("#2a0f45"), 8, true, Color.WHITE, Color("#4b1d7a"))
	for th in [0.66, 0.33]:
		var x := floorf(BOSS_BAR_W * th)
		for row in BOSS_BAR_ROWS:
			var sl := BOSS_BAR_ROWS - 1 - row
			draw_rect(Rect2(o + Vector2(sl + x, row) * PX, Vector2(PX, PX)), NeonPalette.NIGHT)
		draw_rect(Rect2(o + Vector2(BOSS_BAR_ROWS - 1 + x, -2) * PX, Vector2(1, 2) * PX), NeonPalette.CREAM)
		draw_rect(Rect2(o + Vector2(x, BOSS_BAR_ROWS) * PX, Vector2(1, 2) * PX), NeonPalette.CREAM)


# ------------------------------------------------------------------ events

func _on_scored(_label: String, combo: int, points: int, color: Color, pos: Vector3) -> void:
	_score.punch()
	if hud_hidden:
		return
	# Floating "+points" popup at the world position.
	var cam := get_viewport().get_camera_3d()
	var at := size * 0.5 + Vector2(0, -40)
	if cam and not cam.is_position_behind(pos):
		at = cam.unproject_position(pos)
	var pop := UiKit.label("+%d" % points + ("  x%d!" % combo if combo >= 2 else ""), 24 if combo < 5 else 32, color)
	pop.position = at - Vector2(40, 20)
	add_child(pop)
	var tw := pop.create_tween().set_parallel(true)
	tw.tween_property(pop, "position:y", pop.position.y - 70, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(pop, "modulate:a", 0.0, 0.8).set_delay(0.35)
	tw.chain().tween_callback(pop.queue_free)
