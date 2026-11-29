extends RefCounted
## Builds the chunky third-person runner from Skins.parts(): toon, flat, no glow, no specular.
## Shared by the player (scripts/player.gd) and the locker preview. GHOST uses alpha-hash (dither) transparency.

const Skins := preload("res://scripts/meta/skins.gd")

const GHOST_ALPHA := 0.55


static func build(skin_id: String) -> Node3D:
	var root := Node3D.new()
	var d := Skins.item("skin", skin_id)
	var ghost: bool = d.get("ghost", false)
	for part in Skins.parts(skin_id):
		var mi := MeshInstance3D.new()
		var s: Vector3 = part["s"]
		match String(part["m"]):
			"capsule":
				var cm := CapsuleMesh.new()
				cm.radius = s.x
				cm.height = s.y
				cm.radial_segments = 6
				cm.rings = 2
				mi.mesh = cm
			"sphere":
				var sm := SphereMesh.new()
				sm.radius = s.x
				sm.height = s.x * 2.0
				sm.radial_segments = 8
				sm.rings = 4
				mi.mesh = sm
			"cyl":
				var cy := CylinderMesh.new()
				cy.top_radius = s.x
				cy.bottom_radius = s.x
				cy.height = s.y
				cy.radial_segments = 6
				mi.mesh = cy
			"prism":
				var pm := PrismMesh.new()
				pm.size = s
				mi.mesh = pm
			_:
				var bm := BoxMesh.new()
				bm.size = s
				mi.mesh = bm
		mi.material_override = material(part["c"], ghost)
		mi.position = part["p"]
		root.add_child(mi)
	return root


static func material(color: Color, ghost: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.roughness = 1.0
	if ghost:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
		mat.albedo_color = Color(color, GHOST_ALPHA)
	return mat
