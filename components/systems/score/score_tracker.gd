class_name ScoreTracker
extends RefCounted

const ScoreProfileScript := preload("res://components/systems/score/score_profile.gd")
const ScoreResultScript := preload("res://components/systems/score/score_result.gd")

signal score_changed(score: int)

var profile
var result = ScoreResultScript.new()
var _destroyed_ids: Dictionary = {}
var _last_ricochet: Dictionary = {}


func _init(new_profile = null) -> void:
	profile = new_profile if new_profile != null else ScoreProfileScript.new()


func record_ricochet(bullet_id: int, surface_id: int, surface_kind: StringName, physics_frame: int) -> void:
	if result.finalized:
		return
	var points = profile.points_for_ricochet(surface_kind)
	if points <= 0:
		return
	var key := "%d:%d" % [bullet_id, surface_id]
	var previous := int(_last_ricochet.get(key, -1000))
	if physics_frame <= previous + 1:
		return
	_last_ricochet[key] = physics_frame
	result.ricochet_score += points
	result.refresh_total()
	score_changed.emit(result.total_score)


func record_destroyed(obstacle_id: String, kind: StringName) -> void:
	if result.finalized or obstacle_id.is_empty() or _destroyed_ids.has(obstacle_id):
		return
	var points = profile.points_for_destroy(kind)
	if points <= 0:
		return
	_destroyed_ids[obstacle_id] = true
	result.obstacle_score += points
	result.refresh_total()
	score_changed.emit(result.total_score)


func close_victory(total_ammo: int, left_ammo: int):
	if result.finalized:
		return result
	result.ammo_total = total_ammo
	result.ammo_left = clampi(left_ammo, 0, total_ammo)
	result.ammo_bonus = result.ammo_left * profile.remaining_ammo_bonus
	result.refresh_total()
	result.stars = profile.stars_for(result.total_score)
	result.finalized = true
	score_changed.emit(result.total_score)
	return result


func close_defeat(total_ammo: int, left_ammo: int):
	if result.finalized:
		return result
	result.ammo_total = total_ammo
	result.ammo_left = clampi(left_ammo, 0, total_ammo)
	result.refresh_total()
	result.stars = 0 if profile.has_stars else -1
	result.finalized = true
	return result
