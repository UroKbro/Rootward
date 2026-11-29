extends Node3D
## A mob's 3D body, built from the pure part list in scripts/world/mob_mesh.gd: chunky toon
## primitives (boxes, prisms, an octahedron, low-poly rings) plus flat pixel-eye quads.
## Meshes and materials are shared through static caches (per shape+size and per color), so 30
## mobs cost 30 node trees but only a handful of resources. Hit flash swaps in one shared white
## material; a scribe shield adds one shared cyan inverted-hull overlay.
##
## Lighting: mob parts also sit on render layer MOB_LAYER, which only the spawner's camera-following
## key light (scripts/enemies.gd) reaches, so the side you see is lit and the far side drops to the
## lavender ambient: toon two-tone like the boss, never flat-black.
##
## Layout: this node sits on the mob's feet. `visual` is the bobbing, facing, voxel-scaled root
## centered on the hitscan center; `plate` is the health bar billboard above the head.

const NeonPalette := preload("res://scripts/palette.gd")
const MobMesh := preload("res://scripts/world/mob_mesh.gd")

const MOB_LAYER := 1 << 10 ## render layer 11

static var _meshes := {}
static var _mats := {}
static var _flash_mat: StandardMaterial3D
static var _shield_mat: StandardMaterial3D

var family := "glitch"
var visual: Node3D
var plate: Sprite3D
var base_y := 0.6
var height := 1.0
var bob := 1.0
var px := 0.11
var _main := Color.WHITE
var _accent := Color.WHITE
enum Role { NONE, WOBBLE, SPIN, WAVE, ANTENNA, LID, ARM, WING, ORBIT, BUZZ, CROWN, JITTER, EYE }
const ROLE_IDS := {"wobble": Role.WOBBLE, "spin": Role.SPIN, "wave": Role.WAVE, "antenna": Role.ANTENNA,
	"lid": Role.LID, "arm": Role.ARM, "wing": Role.WING, "orbit": Role.ORBIT, "buzz": Role.BUZZ,
	"crown": Role.CROWN, "jitter": Role.JITTER, "eye": Role.EYE}
const ANIM_RANGE := 40.0 ## m: mobs farther than this from the camera are not animated
## Animated items, precomputed in _add_part as parallel arrays (no Dictionary lookups per frame).
var _a_node: Array[Node3D] = []
var _a_role := PackedInt32Array()
var _a_k := PackedFloat32Array()
var _a_pos := PackedVector3Array() ## base position (pivot for rotating parts)
var _a_roty := PackedFloat32Array() ## base rotation.y
var _a_step := PackedInt32Array() ## jitter: last step computed
var _a_jit := PackedVector3Array() ## jitter: cached offset for that step
var _holders := {} ## "role|pivot|k" -> shared pivot node
var _meshes_all: Array[MeshInstance3D] = []
var _mats_all: Array[Material] = []
var _detail: Array[Node3D] = []
var _flashing := false
var _shield := false
var _squash := 0.0
var _yaw := 0.0
var _plate_key := Vector2i(-1, -1)


func build(fam: String, color: Color, seed: int, scale_f: float, low: bool) -> void:
	family = fam
	_main = color
	_accent = MobMesh.accent_for(fam, seed)
	var mx := MobMesh.metrics(fam, scale_f)
	base_y = mx["base_y"]
	height = mx["height"]
	px = mx["px"]
	bob = float(MobMesh.BOB.get(fam, 1.0)) * px
	visual = Node3D.new()
	visual.position.y = base_y
	visual.scale = Vector3.ONE * px
	add_child(visual)
	for part in MobMesh.parts(fam, seed):
		_add_part(part)
	set_low(low)
	plate = Sprite3D.new()
	plate.pixel_size = 0.03
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	plate.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	plate.shaded = false
	plate.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	# Above the head; the hoarder's lid swings up in front of it, so its plate sits higher.
	plate.position.y = base_y + height * 0.5 + (0.6 if fam == "hoarder" else 0.22)
	plate.visible = false
	add_child(plate)


func _add_part(part: Dictionary) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh(part["shape"], part["size"])
	var slot: String = part["slot"]
	var mat := _mat(MobMesh.slot_color(slot, _main, _accent), slot == "eye" or slot == "pupil")
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = 1 | MOB_LAYER
	var role: String = part["role"]
	var pos: Vector3 = part["pos"]
	var rot: Vector3 = part["rot"]
	if part["shape"] == "quad":
		rot.y += PI # quads face +Z; faces look down -Z
	var k := float(part["k"])
	var rid: int = ROLE_IDS.get(role, Role.NONE)
	if role in ["antenna", "lid", "arm", "wing"]:
		# Rotating parts hang off a pivot node; parts sharing a pivot share the node.
		var pivot: Vector3 = part["pivot"]
		var hkey := "%s|%s|%s" % [role, pivot, part["k"]]
		var holder: Node3D = _holders.get(hkey)
		if holder == null:
			holder = Node3D.new()
			holder.position = pivot
			visual.add_child(holder)
			_holders[hkey] = holder
			_track(holder, rid, k, pivot, 0.0)
		mi.position = pos - pivot
		mi.rotation = rot
		holder.add_child(mi)
	else:
		mi.position = pos
		mi.rotation = rot
		visual.add_child(mi)
		_track(mi, rid, k, pos, rot.y)
	if int(part["lod"]) > 0:
		_detail.append(mi)
	_meshes_all.append(mi)
	_mats_all.append(mat)


func _track(node: Node3D, rid: int, k: float, pos: Vector3, roty: float) -> void:
	if rid == Role.NONE:
		return
	_a_node.append(node)
	_a_role.append(rid)
	_a_k.append(k)
	_a_pos.append(pos)
	_a_roty.append(roty)
	_a_step.append(-999999)
	_a_jit.append(Vector3.ZERO)


## Low preset: hide the detail parts (they stay built, so switching presets is instant).
func set_low(low: bool) -> void:
	for d in _detail:
		d.visible = not low


func part_count() -> int:
	return _meshes_all.size()


func visible_part_count() -> int:
	var n := 0
	for m in _meshes_all:
		if m.visible:
			n += 1
	return n


## Flat colors of this mob (for the death shatter).
func slot_color(slot: String) -> Color:
	return MobMesh.slot_color(slot, _main, _accent)


func hit() -> void:
	_squash = 1.0


## True when no hit squash is decaying and the hit-flash material has been restored.
func is_settled() -> bool:
	return _squash <= 0.0 and not _flashing


func set_shield(on: bool) -> void:
	_shield = on
	for i in _meshes_all.size():
		var flat := (_mats_all[i] as StandardMaterial3D).shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
		_meshes_all[i].material_overlay = _shield_material() if on and not flat else null


func set_health(hp: int, max_hp: int, n: int, filled: int) -> void:
	if hp >= max_hp or hp <= 0:
		plate.visible = false
		return
	var key := Vector2i(filled, n)
	if key != _plate_key:
		_plate_key = key
		plate.texture = ImageTexture.create_from_image(MobMesh.plate_image(filled, n, _main))
	plate.visible = true


## Per-frame pose. yaw: where the face should point (radians, world). flash: white hit flash.
func animate(delta: float, t: float, phase: float, flash: bool, yaw: float) -> void:
	_yaw = lerp_angle(_yaw, yaw, 1.0 - exp(-10.0 * delta)) if delta > 0.0 else yaw
	visual.rotation.y = _yaw
	_squash = move_toward(_squash, 0.0, delta * 7.0)
	var sq := _squash * _squash
	var s := px
	var bounce := absf(sin(t * 8.0 + phase)) if family != "glint" else (sin(t * 2.6 + phase) * 0.5 + 0.5)
	visual.position.y = base_y + bounce * bob
	# Hit squash: wide and short for a moment.
	visual.scale = Vector3(s * (1.0 + 0.22 * sq), s * (1.0 - 0.18 * sq), s * (1.0 + 0.22 * sq))
	var blink := fmod(t + phase * 0.7, 3.3) < 0.12
	var scribe := family == "scribe"
	for i in _a_node.size():
		var node := _a_node[i]
		var k := _a_k[i]
		var p := _a_pos[i]
		match _a_role[i]:
			Role.WOBBLE:
				node.rotation.y = _a_roty[i] + sin(t * 1.7 + phase) * 0.35
			Role.SPIN:
				node.rotation.y = t * 1.5
			Role.WAVE:
				node.rotation.y = t * (1.4 if int(k) % 2 == 0 else -1.8)
				node.position.y = p.y + sin(t * 6.0 - k * 1.1 + phase) * 0.35
			Role.ANTENNA:
				node.rotation.z = sin(t * 5.0 + phase + k * 1.7) * 0.22
			Role.LID:
				var open := clampf(sin(t * 2.2 + phase) * 1.6 - 0.4, 0.0, 1.0)
				node.rotation.x = open * 0.55
			Role.ARM:
				if scribe:
					node.rotation.x = -0.5 + sin(t * 6.5 + phase) * 0.45
					node.rotation.z = sin(t * 3.2 + phase) * 0.15
				else:
					node.position.y = p.y + sin(t * 8.0 + phase + k * PI) * 0.35
			Role.WING:
				node.rotation.z = (1.0 if k < 0.5 else -1.0) * sin(t * 40.0 + phase) * 0.5
			Role.ORBIT:
				var a := t * 2.4 + phase
				node.position = Vector3(p.x * cos(a) - p.z * sin(a), p.y + sin(t * 3.0 + k) * 0.4, p.x * sin(a) + p.z * cos(a))
			Role.BUZZ:
				node.position = p + Vector3(sin(t * 31.0 + phase), cos(t * 27.0 + phase), 0) * 0.12
			Role.CROWN:
				node.position.y = p.y + absf(sin(t * 8.0 + phase + 0.6)) * 0.3
			Role.JITTER:
				var step := int(t * 9.0 + phase * 3.0)
				if step != _a_step[i]:
					_a_step[i] = step
					var h := hash([step, int(k)])
					var j := Vector3.ZERO
					if h % 3 == 0:
						j = Vector3(float(h % 5 - 2) * 0.5, 0, 0) * (1.0 if k < 0.5 else -1.0)
					_a_jit[i] = j
				node.position = p + _a_jit[i]
			Role.EYE:
				node.scale.y = 0.15 if blink else 1.0
	if flash != _flashing:
		_flashing = flash
		for i in _meshes_all.size():
			_meshes_all[i].material_override = _flash_material() if flash else _mats_all[i]


# ---------------------------------------------------------------- shared resources

static func _mesh(shape: String, size: Vector3) -> Mesh:
	var key := "%s:%.2f:%.2f:%.2f" % [shape, size.x, size.y, size.z]
	if _meshes.has(key):
		return _meshes[key]
	var m: Mesh
	match shape:
		"prism":
			var pm := PrismMesh.new()
			pm.size = size
			m = pm
		"cyl":
			var cm := CylinderMesh.new()
			cm.top_radius = size.x * 0.5
			cm.bottom_radius = size.x * 0.5
			cm.height = size.y
			cm.radial_segments = 6
			cm.rings = 1
			m = cm
		"ring":
			var tm := TorusMesh.new()
			tm.outer_radius = size.x * 0.5
			tm.inner_radius = maxf(0.2, size.x * 0.5 - size.y)
			tm.rings = 8
			tm.ring_segments = 4
			m = tm
		"oct":
			m = _octahedron(size)
		"quad":
			var qm := QuadMesh.new()
			qm.size = Vector2(size.x, size.y)
			m = qm
		_:
			var bm := BoxMesh.new()
			bm.size = size
			m = bm
	_meshes[key] = m
	return m


## Flat-shaded octahedron (8 faces, own normals per face).
static func _octahedron(size: Vector3) -> ArrayMesh:
	var h := size * 0.5
	var v := [Vector3(h.x, 0, 0), Vector3(-h.x, 0, 0), Vector3(0, h.y, 0), Vector3(0, -h.y, 0),
		Vector3(0, 0, h.z), Vector3(0, 0, -h.z)]
	var faces := [[2, 4, 0], [2, 0, 5], [2, 5, 1], [2, 1, 4], [3, 0, 4], [3, 5, 0], [3, 1, 5], [3, 4, 1]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in faces:
		var a: Vector3 = v[f[0]]
		var b: Vector3 = v[f[1]]
		var c: Vector3 = v[f[2]]
		var n := (c - a).cross(b - a).normalized()
		if n.dot(a + b + c) < 0.0:
			n = -n
			var tmp := b
			b = c
			c = tmp
		for p in [a, c, b]:
			st.set_normal(n)
			st.add_vertex(p)
	return st.commit()


static func _mat(c: Color, flat: bool) -> StandardMaterial3D:
	var key := "%s:%s" % [c.to_html(false), flat]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if flat:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.roughness = 1.0
	m.metallic = 0.0
	_mats[key] = m
	return m


static func _flash_material() -> StandardMaterial3D:
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.albedo_color = Color.WHITE
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _flash_mat


## Inverted hull: back faces of a slightly grown copy, flat cyan.
static func _shield_material() -> StandardMaterial3D:
	if _shield_mat == null:
		_shield_mat = StandardMaterial3D.new()
		_shield_mat.albedo_color = NeonPalette.CYAN
		_shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shield_mat.cull_mode = BaseMaterial3D.CULL_FRONT
		_shield_mat.grow = true
		_shield_mat.grow_amount = 0.45
	return _shield_mat


## A shared unit cube and the cached toon material for death-shatter debris.
static func debris_mesh() -> Mesh:
	return _mesh("box", Vector3.ONE)


static func debris_material(c: Color) -> StandardMaterial3D:
	return _mat(c, false)


## Number of cached materials / meshes (tests and the report: sharing works).
static func cache_sizes() -> Vector2i:
	return Vector2i(_mats.size(), _meshes.size())
