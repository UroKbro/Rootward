extends RefCounted
## What the player owns this run: items (stack), up to 3 charms, 2 ability slots, one melee weapon.
## Computes every final stat. No scene tree: lives in Game.loadout and resets with the run.

const Defs := preload("res://scripts/upgrades/defs.gd")

const MAX_CHARMS := 3
const ABILITY_SLOTS := 2
const BASE_HEALTH := 100
const BASE_SHIELD := 60
const BASE_COMBO_WINDOW := 2.5

var items := {} ## id -> stack count
var charms: Array = []
var abilities: Array = ["", ""]
var melee := "slice"
var backup_used := false


func count(id: String) -> int:
	return int(items.get(id, 0))


func has_charm(id: String) -> bool:
	return charms.has(id)


func add_item(id: String) -> void:
	items[id] = count(id) + 1


## True when this card needs the player to choose what to replace first.
func needs_replace(id: String) -> bool:
	match Defs.kind_of(id):
		"charm": return charms.size() >= MAX_CHARMS and not charms.has(id)
		"ability": return first_free_slot() < 0
	return false


func first_free_slot() -> int:
	return abilities.find("")


## Equips a charm. When full, `replace_index` (0-2) swaps that charm out; -1 refuses.
func equip_charm(id: String, replace_index := -1) -> bool:
	if charms.has(id):
		return false
	if charms.size() < MAX_CHARMS:
		charms.append(id)
		return true
	if replace_index < 0 or replace_index >= charms.size():
		return false
	charms[replace_index] = id
	return true


## Puts an ability in a slot (-1 = first free slot). False if no slot was chosen and none is free.
func set_ability(id: String, slot := -1) -> bool:
	if slot < 0:
		slot = first_free_slot()
	if slot < 0 or slot >= ABILITY_SLOTS:
		return false
	var other := abilities.find(id)
	if other >= 0 and other != slot:
		abilities[other] = ""
	abilities[slot] = id
	return true


## Applies a picked card by id. `replace_index` is the charm index or ability slot to overwrite.
func apply(id: String, replace_index := -1) -> bool:
	match Defs.kind_of(id):
		"item":
			add_item(id)
			return true
		"charm":
			return equip_charm(id, replace_index)
		"ability":
			return set_ability(id, replace_index)
	return false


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

func max_health() -> int:
	var hp := BASE_HEALTH + 15 * count("cache")
	if has_charm("glass"):
		hp -= 30
	return maxi(hp, 10)


func max_shield() -> int:
	return BASE_SHIELD + 20 * count("firewall")


func fire_rate_mult() -> float:
	return 1.0 + 0.10 * count("overclock")


func move_speed_mult() -> float:
	return 1.0 + 0.08 * count("ssd")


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


func damage_mult() -> float:
	return 1.5 if has_charm("glass") else 1.0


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
