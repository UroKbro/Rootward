extends Control
## LOCKER: pick a skin, a weapon tint and a crosshair. The big preview is the rotating third-person body in a
## SubViewport, run through the game's pixel filter (shaders/pixel_palette.gdshader). Cards equip what you own,
## buy what you can afford with bits and say plainly what is still locked. Pad: d-pad + A, B = back.
##   var l = Control.new(); l.set_script(Locker); parent.add_child(l); l.setup(); await l.closed

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Backdrop := preload("res://scripts/ui/backdrop.gd")
const Skins := preload("res://scripts/meta/skins.gd")
const SkinBody := preload("res://scripts/meta/skin_body.gd")
const Crosshairs := preload("res://scripts/meta/crosshairs.gd")
const PixelShader := preload("res://shaders/pixel_palette.gdshader")

signal closed

const TABS := [["skin", "SKINS"], ["tint", "WEAPON TINT"], ["crosshair", "CROSSHAIR"]]
const COLUMNS := 4
const CARD := Vector2(188, 112)
const PREVIEW := Vector2(320, 360)

var _kind := "skin"
var _tab_btns: Array[Button] = []
var _grid: GridContainer
var _cards: Array = [] ## {btn, kind, id, status}
var _bits_chip: HBoxContainer
var _msg: Label
var _name: Label
var _line: Label
var _sample: Control
var _viewport: SubViewport
var _pivot: Node3D
var _body: Node3D
var _spin := 0.4
var _previewing := {} ## kind -> id shown in the preview/sample
var _first_focus: Control
var _back: Button


func setup() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(Backdrop.new())
	var sel: Dictionary = Profile.core.selected
	_previewing = sel.duplicate()
	_build_viewport()
	_build_layout()
	_show_tab("skin")
	_show_preview("skin", sel["skin"])
	var isetup := get_node_or_null("/root/InputSetup")
	if isetup != null:
		isetup.device_changed.connect(func(_d): _back.text = "BACK  %s" % UiKit.prompt_badge("ui_cancel"))
	_focus_selected.call_deferred()


# ------------------------------------------------------------------ preview (SubViewport + pixel filter)

func _build_viewport() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(PREVIEW)
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#9a7ac8")
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -30, 0)
	sun.light_energy = 1.1
	_viewport.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 40.0
	cam.position = Vector3(0, 1.1, 4.2)
	cam.rotation_degrees = Vector3(-3, 0, 0)
	_viewport.add_child(cam)
	_pivot = Node3D.new()
	_viewport.add_child(_pivot)


func _set_body(skin_id: String) -> void:
	if _body != null:
		_body.queue_free()
	_body = SkinBody.build(skin_id)
	_pivot.add_child(_body)


func _process(delta: float) -> void:
	if _pivot != null:
		if Game.shots_dir == "":
			_spin += delta * 0.9 # screenshots freeze the turn for a stable 3/4 view
		_pivot.rotation.y = _spin


# ------------------------------------------------------------------ layout

func _build_layout() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	margin.add_theme_constant_override("margin_top", 32)
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	var title := UiKit.label("LOCKER", 48, NeonPalette.CYAN)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(UiKit.label("BITS", 24, NeonPalette.VIOLET))
	_bits_chip = UiKit.bits_chip(Profile.bits(), 32)
	top.add_child(_bits_chip)

	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 24)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(main)

	# Left: preview panel.
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.VIOLET))
	main.add_child(panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 6)
	panel.add_child(pv)
	var tex := TextureRect.new()
	tex.texture = _viewport.get_texture()
	tex.custom_minimum_size = Vector2(PREVIEW.x, 360)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var stage := ColorRect.new() # a lighter plate behind the body so dark skins still read
	stage.color = UiKit.DEEP
	stage.custom_minimum_size = Vector2(PREVIEW.x, 360)
	pv.add_child(stage)
	stage.add_child(tex)
	tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Same pass the game uses: snaps this rect to the pixel grid and maps it to the palette.
	var filter := ColorRect.new()
	filter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = PixelShader
	mat.set_shader_parameter("palette", NeonPalette.as_vec3_array())
	mat.set_shader_parameter("palette_size", NeonPalette.COLORS.size())
	mat.set_shader_parameter("pixel_res", Vector2(480, 270))
	filter.material = mat
	tex.add_child(filter)
	_name = UiKit.label("", 24, NeonPalette.YELLOW)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_name)
	_line = UiKit.label("", 16, NeonPalette.CREAM)
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_line)
	_sample = Control.new()
	_sample.custom_minimum_size = Vector2(PREVIEW.x, 44)
	_sample.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sample.draw.connect(_draw_sample)
	pv.add_child(_sample)

	# Right: tabs + cards.
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(right)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	right.add_child(tabs)
	for t in TABS:
		var b := UiKit.button(t[1], NeonPalette.CYAN)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_show_tab.bind(t[0]))
		tabs.add_child(b)
		_tab_btns.append(b)
	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	right.add_child(_grid)
	_msg = UiKit.label("", 24, NeonPalette.CREAM)
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.custom_minimum_size = Vector2(0, 32)
	right.add_child(_msg)

	_back = UiKit.button("BACK  %s" % UiKit.prompt_badge("ui_cancel"), NeonPalette.CYAN)
	_back.custom_minimum_size = Vector2(240, 48)
	_back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_back.pressed.connect(close)
	root.add_child(_back)


func _draw_sample() -> void:
	# A tiny weapon-tint bar and the crosshair, so those tabs have something to look at.
	var tint := Skins.tint_color(_previewing["tint"])
	var base: Color = tint if tint.a > 0.0 else NeonPalette.CYAN
	for i in 10:
		_sample.draw_rect(Rect2(8 + i * 14, 6, 10, 10), base if tint.a > 0.0 or i % 3 != 1 else NeonPalette.MINT)
	_sample.draw_rect(Rect2(8, 6, 4, 10), NeonPalette.CREAM)
	Crosshairs.draw(_sample, Vector2(PREVIEW.x - 36, 22), _previewing["crosshair"], NeonPalette.CREAM, 8.0)


# ------------------------------------------------------------------ tabs and cards

func _show_tab(kind: String) -> void:
	_kind = kind
	for i in TABS.size():
		_tab_btns[i].modulate = Color.WHITE if TABS[i][0] == kind else Color(1, 1, 1, 0.6)
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	_cards.clear()
	for d in Skins.list(kind):
		_cards.append(_make_card(kind, d))
	_wire_focus()
	_msg.text = ""
	_show_preview(kind, Profile.core.selected[kind])


func _make_card(kind: String, d: Dictionary) -> Dictionary:
	var b := Button.new()
	b.custom_minimum_size = CARD
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", UiKit.card_style(UiKit.DEEP, NeonPalette.CYAN))
	b.add_theme_stylebox_override("hover", UiKit.card_style(UiKit.PURPLE, NeonPalette.CREAM))
	b.add_theme_stylebox_override("focus", UiKit.card_style(Color(UiKit.PURPLE, 0.55), NeonPalette.CREAM))
	b.add_theme_stylebox_override("pressed", UiKit.card_style(NeonPalette.YELLOW, NeonPalette.CREAM))
	b.mouse_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.focus_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.pressed.connect(UiKit.ui_sfx.bind("ui_click"))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var swatch := Control.new()
	swatch.custom_minimum_size = Vector2(0, 36)
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.draw.connect(_draw_swatch.bind(swatch, kind, d))
	v.add_child(swatch)
	var nm := UiKit.label(d["name"], 16, NeonPalette.CREAM)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(nm)
	var status := HBoxContainer.new()
	status.alignment = BoxContainer.ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(status)
	_grid.add_child(b)
	var card := {"btn": b, "kind": kind, "id": d["id"], "status": status}
	b.pressed.connect(_activate.bind(kind, d["id"]))
	b.focus_entered.connect(_show_preview.bind(kind, d["id"]))
	b.mouse_entered.connect(_show_preview.bind(kind, d["id"]))
	_fill_status(card)
	return card


func _draw_swatch(sw: Control, kind: String, d: Dictionary) -> void:
	var mid := sw.size * 0.5
	match kind:
		"skin":
			var cols: Array = [d["body"], d["head"], d["visor"], d["pack"]]
			for i in 4:
				var r := Rect2(mid.x - 56 + i * 30, 4, 26, 26)
				sw.draw_rect(Rect2(r.position - Vector2(2, 2), r.size + Vector2(4, 4)), NeonPalette.NIGHT)
				sw.draw_rect(r, cols[i])
		"tint":
			var t: Color = d["color"]
			for i in 6:
				var col: Color = t if t.a > 0.0 else [NeonPalette.CYAN, NeonPalette.YELLOW, NeonPalette.MINT, NeonPalette.HOT_PINK, NeonPalette.CYAN, NeonPalette.YELLOW][i]
				sw.draw_rect(Rect2(mid.x - 66 + i * 22, 10, 18, 14), NeonPalette.NIGHT)
				sw.draw_rect(Rect2(mid.x - 64 + i * 22, 12, 14, 10), col)
		"crosshair":
			Crosshairs.draw(sw, Vector2(mid.x, 18), d["id"], NeonPalette.CREAM, 9.0)


## The card's bottom line: EQUIPPED / OWNED / a bits price / what to do to unlock it.
func _fill_status(card: Dictionary) -> void:
	var st: HBoxContainer = card["status"]
	for c in st.get_children():
		st.remove_child(c)
		c.queue_free()
	var kind: String = card["kind"]
	var id: String = card["id"]
	var u: Dictionary = Skins.item(kind, id)["unlock"]
	if Profile.core.selected[kind] == id:
		st.add_child(UiKit.label("EQUIPPED", 16, NeonPalette.MINT))
	elif Profile.core.is_unlocked(kind, id):
		st.add_child(UiKit.label("OWNED", 16, NeonPalette.CREAM))
	elif u["kind"] == "bits":
		st.add_child(UiKit.bits_chip(int(u["cost"]), 16, NeonPalette.YELLOW if Profile.bits() >= int(u["cost"]) else Color("#7b2cbf")))
	else:
		st.add_child(UiKit.label("LOCKED", 16, Color("#c43bff")))


func _refresh() -> void:
	for c in _cards:
		_fill_status(c)
	UiKit.set_bits(_bits_chip, Profile.bits())


func _activate(kind: String, id: String) -> void:
	var core = Profile.core
	var nm: String = Skins.item(kind, id)["name"]
	if core.is_unlocked(kind, id):
		core.select(kind, id)
		_say("%s EQUIPPED" % nm, NeonPalette.MINT)
	else:
		var r: Dictionary = core.buy(kind, id)
		if r["ok"]:
			core.select(kind, id)
			_say("%s BOUGHT AND EQUIPPED" % nm, NeonPalette.MINT)
		else:
			_say(String(r["reason"]), NeonPalette.HOT_PINK)
			return
	Profile.save()
	_refresh()


func _say(text: String, col: Color) -> void:
	_msg.text = text
	_msg.add_theme_color_override("font_color", col)


## Preview what a card holds (skin turns on the body, tint and crosshair show in the sample line).
func _show_preview(kind: String, id: String) -> void:
	_previewing[kind] = id
	var d := Skins.item(kind, id)
	if kind == "skin":
		_set_body(id)
	_name.text = d["name"]
	var u: Dictionary = d["unlock"]
	var how := Skins.unlock_line(u)
	if Profile.core.is_unlocked(kind, id):
		_line.text = "YOURS"
	elif u["kind"] == "ach":
		_line.text = "UNLOCK: %s" % how
	else:
		_line.text = "COSTS %s" % how
	_sample.queue_redraw()


func _focus_selected() -> void:
	if not is_inside_tree():
		return
	for c in _cards:
		if c["id"] == Profile.core.selected[_kind]:
			(c["btn"] as Button).grab_focus()
			return
	if not _cards.is_empty():
		(_cards[0]["btn"] as Button).grab_focus()


## Explicit d-pad routes: tabs left-right and down into the grid; grid by rows and columns; the bottom row to BACK.
func _wire_focus() -> void:
	var n := _cards.size()
	for i in n:
		var b: Button = _cards[i]["btn"]
		var col := i % COLUMNS
		var row := i / COLUMNS
		b.focus_neighbor_left = b.get_path_to(_cards[i - 1]["btn"]) if col > 0 else b.get_path_to(b)
		b.focus_neighbor_right = b.get_path_to(_cards[i + 1]["btn"]) if col < COLUMNS - 1 and i + 1 < n else b.get_path_to(b)
		if row > 0:
			b.focus_neighbor_top = b.get_path_to(_cards[i - COLUMNS]["btn"])
		else:
			b.focus_neighbor_top = b.get_path_to(_tab_btns[mini(col, _tab_btns.size() - 1)])
		if i + COLUMNS < n:
			b.focus_neighbor_bottom = b.get_path_to(_cards[i + COLUMNS]["btn"])
		else:
			b.focus_neighbor_bottom = b.get_path_to(_back)
	for j in _tab_btns.size():
		var t := _tab_btns[j]
		t.focus_neighbor_left = t.get_path_to(_tab_btns[maxi(j - 1, 0)])
		t.focus_neighbor_right = t.get_path_to(_tab_btns[mini(j + 1, _tab_btns.size() - 1)])
		t.focus_neighbor_top = t.get_path_to(t)
		if n > 0:
			t.focus_neighbor_bottom = t.get_path_to(_cards[mini(j, n - 1)]["btn"])
	if n > 0:
		_back.focus_neighbor_top = _back.get_path_to(_cards[n - 1]["btn"])
	_back.focus_neighbor_bottom = _back.get_path_to(_back)
	_back.focus_neighbor_left = _back.get_path_to(_back)
	_back.focus_neighbor_right = _back.get_path_to(_back)


func close() -> void:
	Audio.sfx("ui_back")
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
