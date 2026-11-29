extends Node3D
## Elemental chamber effects (Floor Forge): CRYO slows 40% for 2 s and shatters at 3 stacks, VOLT arcs to 2 near enemies
## (the arc-welder chain code in scripts/arsenal.gd, smaller), VOID burns 1 dmg / 0.5 s for 3 s and ignores shields.
## Numbers and pure rules: scripts/world/forge_math.gd. Every point of damage goes through game_world.apply_damage;
## the extra damage here never crits and never feeds item procs (arsenal.chaining is held while it lands).

const NeonPalette := preload("res://scripts/palette.gd")
const FM := preload("res://scripts/world/forge_math.gd")

var active := true

var _world: Node
var _st := {} ## instance id -> {node, stacks, cryo_t, last_stack, void_t, void_acc}
var _t := 0.0


func setup(world: Node) -> void:
	_world = world


func chilled_count() -> int:
	var n := 0
	for k in _st:
		if float(_st[k]["cryo_t"]) > 0.0:
			n += 1
	return n


func burning_count() -> int:
	var n := 0
	for k in _st:
		if float(_st[k]["void_t"]) > 0.0:
			n += 1
	return n


func stacks_of(target: Object) -> int:
	var e: Dictionary = _st.get(target.get_instance_id(), {})
	return int(e.get("stacks", 0))


func clear_all() -> void:
	for k in _st:
		var n: Object = _st[k]["node"]
		if is_instance_valid(n) and n.get("slow") != null:
			n.set("slow", 1.0)
	_st.clear()


func _entry(target: Object) -> Dictionary:
	var id := target.get_instance_id()
	if not _st.has(id):
		_st[id] = {"node": target, "stacks": 0, "cryo_t": 0.0, "last_stack": -9.0, "void_t": 0.0, "void_acc": 0.0, "fx_t": 0.0}
	return _st[id]


func _center(n: Object) -> Vector3:
	return (n as Node3D).call("center") if n.has_method("center") else (n as Node3D).global_position


## A gun fitted with `element` hit `target` for `amount`. Called by scripts/weapons.gd after a landed hit.
func on_hit(target: Object, element: String, amount: int, source_pos: Vector3) -> void:
	if element == "" or target == null or not is_instance_valid(target) or not active:
		return
	var pos := _center(target)
	Audio.sfx("element_" + element)
	match element:
		"cryo":
			if target == _world.boss: # CRYO never chills or shatters the boss
				return
			var e := _entry(target)
			e["cryo_t"] = FM.CRYO_TIME
			if _t - float(e["last_stack"]) >= FM.CRYO_STACK_GAP:
				e["last_stack"] = _t
				var r := FM.cryo_hit(int(e["stacks"]))
				e["stacks"] = r["stacks"]
				_world.arsenal.burst(pos, NeonPalette.CYAN, 6)
				if r["shatter"]:
					_shatter(target, source_pos)
		"volt":
			_world.arsenal.volt_hit(target, amount)
			_world.arsenal.burst(pos, NeonPalette.YELLOW, 4)
		"void":
			var e2 := _entry(target)
			if float(e2["void_t"]) <= 0.0:
				e2["void_acc"] = 0.0
			e2["void_t"] = FM.VOID_TIME
			_world.arsenal.burst(pos, NeonPalette.VIOLET, 6)


## Third stack: the ice breaks for bonus damage and a ring of shards.
func _shatter(target: Object, source_pos: Vector3) -> void:
	var pos := _center(target)
	_world.arsenal.ring(pos - Vector3(0, 0.3, 0), NeonPalette.CYAN, 1.6, 12)
	_world.arsenal.burst(pos, NeonPalette.CREAM, 10)
	_extra_damage(target, FM.CRYO_SHATTER_DAMAGE, source_pos, false)


## Elemental bonus damage: no crit, no item procs. `pierce` ignores shields (VOID).
func _extra_damage(target: Object, dmg: int, source_pos: Vector3, pierce: bool) -> void:
	var ars: Node = _world.arsenal
	var was: bool = ars.chaining
	ars.chaining = true
	_world.apply_damage(target, dmg, source_pos, 0, pierce)
	ars.chaining = was


func _physics_process(delta: float) -> void:
	if not active:
		return
	_t += delta
	for k in _st.keys():
		var e: Dictionary = _st[k]
		var n: Object = e["node"]
		if not is_instance_valid(n):
			_st.erase(k)
			continue
		var is_mob: bool = n.get("slow") != null
		if float(e["cryo_t"]) > 0.0:
			e["cryo_t"] = float(e["cryo_t"]) - delta
			e["fx_t"] = float(e["fx_t"]) + delta
			if float(e["fx_t"]) >= 0.3: # frost keeps flaking off a chilled mob
				e["fx_t"] = 0.0
				_world.arsenal.burst(_center(n) - Vector3(0, 0.3, 0), NeonPalette.CYAN, 3, 0.06)
			if is_mob:
				n.set("slow", FM.CRYO_SLOW if float(e["cryo_t"]) > 0.0 else 1.0)
			if float(e["cryo_t"]) <= 0.0:
				e["stacks"] = 0
		if float(e["void_t"]) > 0.0:
			e["void_t"] = float(e["void_t"]) - delta
			var r := FM.void_ticks(float(e["void_acc"]), delta)
			e["void_acc"] = r["acc"]
			for i in int(r["ticks"]):
				if is_instance_valid(n):
					_world.arsenal.burst(_center(n), NeonPalette.VIOLET, 3)
					_extra_damage(n, FM.VOID_DAMAGE, _center(n), true)
		if not is_instance_valid(n):
			_st.erase(k)
		elif float(e["cryo_t"]) <= 0.0 and float(e["void_t"]) <= 0.0:
			_st.erase(k)
