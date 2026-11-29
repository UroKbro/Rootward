extends RefCounted
## What the player owns this run: items (stack), charms in a 6-notch grid (each costs 1-3), 3 ability
## slots (Q / E / R), one melee weapon.
## Computes every final stat. No scene tree: lives in Game.loadout and resets with the run.

const Defs := preload("res://scripts/upgrades/defs.gd")
const ItemMath := preload("res://scripts/world/item_math.gd")

const NOTCHES := 6
const ABILITY_SLOTS := 3
const BASE_HEALTH := 100
const BASE_SHIELD := 60
const BASE_COMBO_WINDOW := 2.5

var items := {} ## id -> stack count
var charms: Array = []
var abilities: Array = ["", "", ""]
var melee := "slice"
var backup_used := false
## Meta talents bought in the TALENTS menu (Talents.effects), set at run start by apply_talents.
var fx := {}
var bonus_rerolls := 0 ## RECYCLER: card rerolls left this run (on top of LUCKY's per-floor one)
var unseen := false ## something was picked up since BUILD (pause menu LOADOUT) was last opened: HUD dot


## Run start: reads the profile's talent effects (Talents.effects). Empty dict = no talents.
func apply_talents(effects: Dictionary) -> void:
	fx = effects.duplicate()
	bonus_rerolls = 1 if fx.get("recycler", false) else 0


## A pick screen finished having used `used` rerolls: LUCKY's free one goes first, RECYCLER pays the rest.
func consume_rerolls(used: int) -> void:
	bonus_rerolls = maxi(0, bonus_rerolls - maxi(0, used - rerolls_per_floor()))


func count(id: String) -> int:
	return int(items.get(id, 0))


func has_charm(id: String) -> bool:
	return charms.has(id)


func add_item(id: String) -> void:
	items[id] = count(id) + 1
	unseen = true


## Notches the equipped charms take.
func notches_used() -> int:
	var n := 0
	for c in charms:
		n += Defs.charm_cost(c)
	return n


func notches_free() -> int:
	return NOTCHES - notches_used()


## True if charm `id` fits once the charms in `drop` are taken off.
func charm_fits(id: String, drop: Array = []) -> bool:
	var used := 0
	for c in charms:
		if not drop.has(c):
			used += Defs.charm_cost(c)
	return used + Defs.charm_cost(id) <= NOTCHES


## True when this card needs the player to choose what to replace first.
func needs_replace(id: String) -> bool:
	id = Defs.canon(id)
	match Defs.kind_of(id):
		"charm": return not charms.has(id) and not charm_fits(id)
		"ability":
			var cur := String(abilities[Defs.slot_of(id)])
			return cur != "" and cur != id
	return false


func first_free_slot() -> int:
	return abilities.find("")


## Equips a charm if its notches fit. When they do not, `replace_index` (that charm) and `drop` (more
## charm ids) are taken off first; if it still does not fit, nothing changes and this returns false.
func equip_charm(id: String, replace_index := -1, drop: Array = []) -> bool:
	if charms.has(id):
		return false
	if charm_fits(id):
		charms.append(id)
		return true
	var drops: Array = drop.duplicate()
	if replace_index >= 0 and replace_index < charms.size() and not drops.has(charms[replace_index]):
		drops.append(charms[replace_index])
	if drops.is_empty() or not charm_fits(id, drops):
		return false
	if drops.size() == 1 and replace_index >= 0 and replace_index < charms.size() and charms[replace_index] == drops[0]:
		charms[replace_index] = id # a one-for-one swap keeps its place
		return true
	for d in drops:
		charms.erase(d)
	charms.append(id)
	return true


## Puts an ability in its own slot (Q / E / R); `slot` >= 0 forces another one. False if the slot is invalid.
func set_ability(id: String, slot := -1) -> bool:
	id = Defs.canon(id)
	if slot < 0:
		slot = Defs.slot_of(id)
	if slot >= ABILITY_SLOTS:
		return false
	var other := abilities.find(id)
	if other >= 0 and other != slot:
		abilities[other] = ""
	abilities[slot] = id
	return true


## Applies a picked card by id. `replace_index` is the charm index (or ability slot) to overwrite,
## `drop` more charm ids to take off when the new charm needs several notches.
func apply(id: String, replace_index := -1, drop: Array = []) -> bool:
	id = Defs.canon(id)
	var ok := false
	match Defs.kind_of(id):
		"item":
			add_item(id)
			ok = true
		"charm":
			ok = equip_charm(id, replace_index, drop)
		"ability":
			ok = set_ability(id, replace_index)
	if ok:
		unseen = true
	return ok


func set_melee(id: String) -> void:
	if Defs.MELEE.has(id):
		melee = id


## BACKUP: true once per run, when the charm is equipped.
func try_backup() -> bool:
	if has_charm("backup") and not backup_used:
		backup_used = true
		return true
	return false


# ------------------------------------------------------------------ final stats

func _hp_pool() -> int:
	var hp := BASE_HEALTH + 15 * count("cache") + int(fx.get("hp", 0))
	if has_charm("glass"):
		hp -= 30
	return maxi(hp, 10)


## GLASS OVERDRIVE turns half of the max HP into shield.
func max_health() -> int:
	return int(ItemMath.overdrive_split(_hp_pool(), count("overdrive"))["hp"])


func max_shield() -> int:
	return BASE_SHIELD + 20 * count("firewall") + int(ItemMath.overdrive_split(_hp_pool(), count("overdrive"))["shield"])


func fire_rate_mult() -> float:
	return 1.0 + 0.10 * count("overclock")


func move_speed_mult() -> float:
	return (1.0 + 0.08 * count("ssd")) * float(fx.get("speed", 1.0))


func heal_on_kill() -> int:
	return 3 * count("checksum")


func mirror_chance() -> float:
	return minf(0.10 * count("mirror"), 0.5)


func dash_charges() -> int:
	return 1 + count("threads")


func magnet_mult() -> float:
	return 1.0 + 0.6 * count("magnet")


func combo_window() -> float:
	return BASE_COMBO_WINDOW + (1.0 if has_charm("killstreak") else 0.0)


## GLASS x1.5 and GLASS OVERDRIVE +100% per stack.
func damage_mult() -> float:
	return (1.5 if has_charm("glass") else 1.0) * (1.0 + count("overdrive"))


## OVERCLOCK x KINETIC COIL (airborne / dashing) x OVERCLOCK STIM.
func fire_rate_now(kinetic_active: bool, stim: bool) -> float:
	return fire_rate_mult() * ItemMath.kinetic_mult(count("kinetic"), kinetic_active) * (1.5 if stim else 1.0)


func crit_chance() -> float:
	return ItemMath.crit_chance()


func arc_chance() -> float:
	return ItemMath.arc_chance(count("arcwelder"))


func singularity_chance() -> float:
	return ItemMath.singularity_chance(count("singularity"))


## RICOCHET COIN: one coin per stack on a weapon swap.
func coins_per_swap() -> int:
	return count("coin")


## VAMPIRE: melee kills drop a health orb. Its magnet grows 15% per MAGNET stack.
func drops_orbs() -> bool:
	return has_charm("vampire")


func orb_radius() -> float:
	return ItemMath.orb_magnet_radius(count("magnet"))


func melee_kill_heal() -> int:
	return 5 if has_charm("vampire") else 0


## Every Nth shot fires twice (0 = off).
func echo_every() -> int:
	return 5 if has_charm("echo") else 0


func has_static_trail() -> bool:
	return has_charm("static")


func rerolls_per_floor() -> int:
	return 1 if has_charm("lucky") else 0


func projectile_mult() -> float:
	return 1.25 if has_charm("zoom") else 1.0


## Short plain lines for the pause menu's LOADOUT tab: [name, line] rows per section.
func owned_item_rows() -> Array:
	var rows: Array = []
	for id in Defs.ITEM_IDS:
		if count(id) > 0:
			var d: Dictionary = Defs.DEFS[id]
			rows.append(["%s x%d" % [d["name"], count(id)], d["line"], d["color"]])
	return rows
