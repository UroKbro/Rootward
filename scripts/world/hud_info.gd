extends RefCounted
## Pure HUD text helpers (no scene tree): the floor par time, the floor mood name shown after the
## threat, and the item count for the [TAB] ITEMS chip.
## Loaded with: const HudInfo := preload("res://scripts/world/hud_info.gd")

const PAR_BASE := 45.0 ## s per floor
const PAR_PER_ENEMY := 6.0 ## s per enemy in the floor's kill quota
## Floor theme 0..3 (floorgen "theme", shaders/raycast_world.gdshader swatches) -> mood word.
const MOODS := ["SYNTHWAVE", "MONSOON", "EMBER", "STATIC"]


## Floor par: 45 s + 6 s per enemy in the kill quota.
static func par_seconds(quota: int) -> float:
	return PAR_BASE + PAR_PER_ENEMY * maxi(quota, 0)


## "m:ss" (whole seconds, rounded up).
static func format_par(secs: float) -> String:
	var s := maxi(int(ceil(secs - 0.0001)), 0)
	return "%d:%02d" % [floori(s / 60.0), s % 60]


static func mood_name(theme: int) -> String:
	return MOODS[posmod(theme, MOODS.size())]


## Items for the ITEMS chip: every item stack plus every equipped charm.
static func item_total(items: Dictionary, charms: Array) -> int:
	var n := charms.size()
	for id in items:
		n += maxi(int(items[id]), 0)
	return n
