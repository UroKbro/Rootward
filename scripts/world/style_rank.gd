extends RefCounted
## Style rank (pure, no scene tree). Kills and other events add style points to a meter; the meter
## picks the rank (D .. ROOTKILL), the rank multiplies score, and the meter drains when you idle.
## Freshness: using the same weapon / event over and over decays its multiplier (1.0 -> 0.5, "STALE");
## using something else restores the others.
## Loaded with: const StyleRank := preload("res://scripts/world/style_rank.gd")

const IM := preload("res://scripts/world/item_math.gd")

## id = the letter tile, name = the line beside it, at = meter threshold, mult = score multiplier.
const RANKS := [
	{"id": "D", "name": "DORMANT", "at": 0.0, "mult": 1.0, "color": Color("#7b2cbf")},
	{"id": "C", "name": "CACHED", "at": 25.0, "mult": 1.1, "color": Color("#19d3ff")},
	{"id": "B", "name": "BUFFERED", "at": 60.0, "mult": 1.2, "color": Color("#2ef2a8")},
	{"id": "A", "name": "ANARCHIC", "at": 100.0, "mult": 1.35, "color": Color("#b8ff3c")},
	{"id": "S", "name": "SUPERUSER", "at": 150.0, "mult": 1.5, "color": Color("#ffd23f")},
	{"id": "SS", "name": "SYSADMIN", "at": 210.0, "mult": 1.75, "color": Color("#ff9f1c")},
	{"id": "SSS", "name": "SUPERSCALAR", "at": 280.0, "mult": 2.0, "color": Color("#ff6b6b")},
	{"id": "R", "name": "ROOTKILL", "at": 360.0, "mult": 2.5, "color": Color("#ff2e88")},
]
const METER_MAX := 400.0

## Base style points per event kind.
const EVENT_POINTS := {
	"kill": 20, "melee_kill": 30, "airborne_kill": 30, "dash_kill": 30, "ability_kill": 35,
	"parry": 40, "boss": 120, "shard": 4, "pickup": 8,
}
const EVENT_NAMES := {
	"kill": "KILL", "melee_kill": "MELEE KILL", "airborne_kill": "AIRSHOT", "dash_kill": "DASH KILL",
	"ability_kill": "ABILITY KILL", "parry": "PARRY", "boss": "BOSS DOWN", "shard": "SHARD", "pickup": "PICKUP",
}
const MULTI_POINTS := 15 ## per extra kill in a multikill
const MULTI_WINDOW := 0.4 ## seconds between kills that still count as one multikill

const FREE_USES := 3.0 ## uses of one source before it starts going stale
const FRESH_STEP := 0.1 ## multiplier lost per use past FREE_USES
const FRESH_MIN := 0.5
const SWITCH_RESTORE := 2.0 ## uses forgiven on every other source when you switch
const FRESH_REGEN := 0.5 ## uses forgiven per second on every source

const IDLE_GRACE := 1.5 ## seconds after an event before the meter drains
const DECAY_BASE := 8.0 ## meter per second
const DECAY_RATE := 0.05 ## extra drain per meter point (high ranks fall faster)
const HURT_LOSS := 1.5 ## meter lost per point of damage taken
const COMBO_BONUS := 0.1 ## +10% per combo step past 1 (shards.gd combo) ...
const COMBO_BONUS_MAX := 1.0 ## ... up to +100%
const FEED_SIZE := 4

var meter := 0.0
var total := 0 ## style points earned (shown as PTS)
var idle := 0.0
var feed: Array = [] ## newest first: {"text", "pts", "kind"}
var version := 0 ## bumps on every change the HUD shows (feed, total)
var _uses := {} ## source -> use count (drives freshness)
var _last_source := ""
var _multi_n := 0
var _since_kill := 99.0
var _since_swap := 99.0 ## OVERHEATED BARREL: seconds since the last weapon swap
var _barrel := false


static func rank_for(m: float) -> int:
	var idx := 0
	for i in RANKS.size():
		if m >= float(RANKS[i]["at"]):
			idx = i
	return idx


func rank() -> int:
	return rank_for(meter)


func rank_id() -> String:
	return RANKS[rank()]["id"]


func rank_name() -> String:
	return RANKS[rank()]["name"]


func rank_color() -> Color:
	return RANKS[rank()]["color"]


func score_mult() -> float:
	return float(RANKS[rank()]["mult"])


## 0..1 toward the next rank (1.0 at the top rank).
func progress() -> float:
	var r := rank()
	if r >= RANKS.size() - 1:
		return 1.0
	var lo: float = RANKS[r]["at"]
	var hi: float = RANKS[r + 1]["at"]
	return clampf((meter - lo) / (hi - lo), 0.0, 1.0)


## Multiplier the next event from `source` would get (1.0 fresh .. 0.5 stale).
func freshness(source: String) -> float:
	var u: float = _uses.get(source, 0.0)
	return maxf(clampf(1.0 - FRESH_STEP * maxf(0.0, u - FREE_USES), FRESH_MIN, 1.0), freshness_floor())


## OVERHEATED BARREL: while weapons were swapped within the last 3 s, freshness never drops below 1.25x.
func note_swap(barrel_charm: bool) -> void:
	_since_swap = 0.0
	_barrel = barrel_charm


func freshness_floor() -> float:
	return IM.barrel_floor(_barrel, _since_swap)


func is_stale(source: String) -> bool:
	return freshness(source) < 0.999


const PASSIVE_KINDS := ["shard", "pickup", "boss"]


func _use(source: String) -> float:
	var f := freshness(source)
	if source != _last_source:
		for k in _uses:
			if k != source:
				_uses[k] = maxf(0.0, float(_uses[k]) - SWITCH_RESTORE)
	_uses[source] = float(_uses.get(source, 0.0)) + 1.0
	_last_source = source
	return f


func _combo_factor(combo: int) -> float:
	return 1.0 + minf(COMBO_BONUS * maxi(combo - 1, 0), COMBO_BONUS_MAX)


func _gain(pts: int, text: String, kind: String) -> void:
	meter = minf(METER_MAX, meter + pts)
	total += pts
	idle = 0.0
	_push(text, pts, kind)


func _push(text: String, pts: int, kind: String) -> void:
	feed.push_front({"text": text, "pts": pts, "kind": kind})
	while feed.size() > FEED_SIZE:
		feed.pop_back()
	version += 1


## A style event. source = what did it (weapon id, ability id, "shard"...); "" uses the kind.
## combo = the shards.gd combo at the time. Returns the style points gained.
func add_event(kind: String, source := "", combo := 1, text := "") -> int:
	var key := source if source != "" else kind
	# Passive events (shards, pickups, boss kills) score but are not a weapon switch: they neither
	# restore other sources nor wear their own freshness.
	var f := 1.0 if kind in PASSIVE_KINDS else _use(key)
	var pts := int(round(float(EVENT_POINTS.get(kind, 10)) * f * _combo_factor(combo)))
	_gain(pts, text if text != "" else String(EVENT_NAMES.get(kind, kind.to_upper())), kind)
	return pts


## Which kill kind a set of flags makes. Precedence: ability > melee > dash > airborne > plain.
static func kill_kind(melee: bool, airborne: bool, dash: bool, ability: bool) -> String:
	if ability:
		return "ability_kill"
	if melee:
		return "melee_kill"
	if dash:
		return "dash_kill"
	if airborne:
		return "airborne_kill"
	return "kill"


## A kill (plus a MULTIKILL xN bonus when kills land within MULTI_WINDOW). Returns points gained.
func add_kill(kind: String, source: String, combo := 1, text := "") -> int:
	var pts := add_event(kind, source, combo, text)
	_multi_n = _multi_n + 1 if _since_kill <= MULTI_WINDOW else 1
	_since_kill = 0.0
	if _multi_n >= 2:
		var bonus := MULTI_POINTS * (_multi_n - 1)
		_gain(bonus, "MULTIKILL X%d" % _multi_n, "multikill")
		pts += bonus
	return pts


## Damage taken drops the meter.
func hurt(amount: int) -> void:
	var loss := mini(int(round(amount * HURT_LOSS)), int(ceil(meter)))
	meter = maxf(0.0, meter - amount * HURT_LOSS)
	if loss > 0:
		_push("HIT TAKEN", -loss, "hurt")


func tick(delta: float) -> void:
	idle += delta
	_since_swap += delta
	_since_kill += delta
	if idle > IDLE_GRACE and meter > 0.0:
		meter = maxf(0.0, meter - (DECAY_BASE + meter * DECAY_RATE) * delta)
	for k in _uses:
		_uses[k] = maxf(0.0, float(_uses[k]) - FRESH_REGEN * delta)


func reset() -> void:
	meter = 0.0
	total = 0
	idle = 0.0
	feed = []
	_uses = {}
	_last_source = ""
	_multi_n = 0
	_since_kill = 99.0
	_since_swap = 99.0
	_barrel = false
	version += 1
