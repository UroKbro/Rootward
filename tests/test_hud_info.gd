extends RefCounted

const T := preload("res://tests/t.gd")
const HudInfo := preload("res://scripts/world/hud_info.gd")


func test_par_seconds() -> void:
	T.near(HudInfo.par_seconds(0), 45.0, 0.0001, "empty floor par 45 s")
	T.near(HudInfo.par_seconds(6), 81.0, 0.0001, "6 enemies -> 45 + 36")
	T.near(HudInfo.par_seconds(-3), 45.0, 0.0001, "negative quota clamps")


func test_format_par() -> void:
	T.eq(HudInfo.format_par(81.0), "1:21", "1:21")
	T.eq(HudInfo.format_par(45.0), "0:45", "0:45")
	T.eq(HudInfo.format_par(600.0), "10:00", "10:00")
	T.eq(HudInfo.format_par(59.2), "1:00", "rounds up")


func test_mood_name() -> void:
	T.eq(HudInfo.mood_name(1), "MONSOON", "theme 1")
	T.eq(HudInfo.mood_name(5), "MONSOON", "wraps")
	T.eq(HudInfo.mood_name(-1), "STATIC", "negative wraps")


func test_item_total() -> void:
	T.eq(HudInfo.item_total({}, []), 0, "nothing")
	T.eq(HudInfo.item_total({"cache": 4, "ssd": 2}, ["zoom"]), 7, "stacks + charms")
