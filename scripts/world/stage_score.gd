extends RefCounted
## Stage scoring (pure, no scene tree): turns what happened on one floor into score lines, a total
## and a letter grade D/C/B/A/S. The same par function as the HUD (HudInfo.par_seconds) sets the time par.
## Loaded with: const StageScore := preload("res://scripts/world/stage_score.gd")

const HudInfo := preload("res://scripts/world/hud_info.gd")

const TIME_RATE := 20 ## points per second under par
const KILL_PTS := 10
const SHARD_PTS := 5
const NOHIT_BONUS := 500 ## taking no damage on the floor
const MELEE_PTS := 25 ## per melee kill
const SECRET_PTS := 250 ## per secret (no secrets exist yet; Game.add_secret is the hook)
const PAR_SCORE_BASE := 800
const PAR_SCORE_PER_ENEMY := 100
## Grade = total / floor par score: S at 150%, A at 110%, B at 80%, C at 50%, else D.
const GRADES := [["S", 1.5], ["A", 1.1], ["B", 0.8], ["C", 0.5], ["D", 0.0]]


## Par time for a floor with `quota` kills required (shared with the HUD).
static func par_time(quota: int) -> float:
	return HudInfo.par_seconds(quota)


## The score a decent run of the floor earns: the grade is measured against this.
static func par_score(quota: int) -> int:
	return PAR_SCORE_BASE + PAR_SCORE_PER_ENEMY * maxi(quota, 0)


static func time_bonus(time_s: float, par_s: float) -> int:
	return int(maxf(0.0, par_s - time_s) * TIME_RATE)


static func grade_for(total: int, par: int) -> String:
	var ratio := float(total) / float(maxi(par, 1))
	for g in GRADES:
		if ratio >= float(g[1]):
			return g[0]
	return "D"


static func grade_color(grade: String) -> Color:
	match grade:
		"S": return Color("#ffd23f")
		"A": return Color("#b8ff3c")
		"B": return Color("#2ef2a8")
		"C": return Color("#19d3ff")
	return Color("#ff6b6b")


## stats: {style, time, quota, kills, shards, damage, melee_kills, secrets}. Returns
## {"lines": [{id, label, value, detail}], "total", "par_score", "par_time", "grade", "ratio"}.
## Lines come in display order; SECRETS only appears when there is one.
static func compute(stats: Dictionary) -> Dictionary:
	var quota := int(stats.get("quota", 0))
	var time_s := float(stats.get("time", 0.0))
	var par_s := par_time(quota)
	var kills := maxi(int(stats.get("kills", 0)), 0)
	var shards := maxi(int(stats.get("shards", 0)), 0)
	var melee := maxi(int(stats.get("melee_kills", 0)), 0)
	var secrets := maxi(int(stats.get("secrets", 0)), 0)
	var damage := int(stats.get("damage", 0))
	var lines: Array = [
		{"id": "style", "label": "STYLE", "value": maxi(int(stats.get("style", 0)), 0), "detail": ""},
		{"id": "time", "label": "TIME", "value": time_bonus(time_s, par_s),
			"detail": "%s / PAR %s" % [HudInfo.format_par(time_s), HudInfo.format_par(par_s)]},
		{"id": "kills", "label": "KILLS", "value": kills * KILL_PTS, "detail": "x%d" % kills},
		{"id": "shards", "label": "SHARDS", "value": shards * SHARD_PTS, "detail": "x%d" % shards},
		{"id": "nohit", "label": "NO-HIT", "value": NOHIT_BONUS if damage <= 0 else 0,
			"detail": "CLEAN" if damage <= 0 else "-%d HP" % damage},
		{"id": "melee", "label": "MELEE", "value": melee * MELEE_PTS, "detail": "x%d" % melee},
	]
	if secrets > 0:
		lines.append({"id": "secrets", "label": "SECRETS", "value": secrets * SECRET_PTS, "detail": "x%d" % secrets})
	var total := 0
	for l in lines:
		total += int(l["value"])
	var par := par_score(quota)
	return {
		"lines": lines, "total": total, "par_score": par, "par_time": par_s, "time": time_s,
		"grade": grade_for(total, par), "ratio": float(total) / float(maxi(par, 1)),
	}


## Run total from a list of stage results (each has "total").
static func run_total(stages: Array) -> int:
	var t := 0
	for s in stages:
		t += int(s.get("total", 0))
	return t


## Overall grade for the run: the sum of floor totals against the sum of floor par scores.
static func run_grade(stages: Array) -> String:
	var par := 0
	for s in stages:
		par += int(s.get("par_score", 0))
	return grade_for(run_total(stages), par)
