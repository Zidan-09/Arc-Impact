class_name ScoreResult
extends RefCounted

var ricochet_score := 0
var obstacle_score := 0
var ammo_bonus := 0
var total_score := 0
var stars := -1
var ammo_total := 0
var ammo_left := 0
var finalized := false


func refresh_total() -> void:
	total_score = ricochet_score + obstacle_score + ammo_bonus


func to_dict() -> Dictionary:
	return {
		"ricochet_score": ricochet_score,
		"obstacle_score": obstacle_score,
		"ammo_bonus": ammo_bonus,
		"total_score": total_score,
		"stars": stars,
		"ammo_total": ammo_total,
		"ammo_left": ammo_left,
		"finalized": finalized,
	}
