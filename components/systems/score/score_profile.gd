class_name ScoreProfile
extends RefCounted
## Regras de pontuação serializáveis da fase. A fase carrega sua própria
## configuração para que o resultado não dependa da banda atual no futuro.

var profile_id: StringName = &"hybrid"
var ricochet_points: Dictionary = {&"floor": 50, &"stone": 75, &"metal": 100, &"boundary": 100}
var destroy_points: Dictionary = {&"glass": 100, &"stone": 300}
var remaining_ammo_bonus: int = 1000
var star_1_score: int = 1000
var star_2_score: int = 2000
var star_3_score: int = 3000
var has_stars: bool = true


func points_for_ricochet(surface_kind: StringName) -> int:
	return maxi(0, int(ricochet_points.get(surface_kind, 0)))


func points_for_destroy(kind: StringName) -> int:
	return maxi(0, int(destroy_points.get(kind, 0)))


func stars_for(total: int) -> int:
	if not has_stars:
		return -1
	var stars := 0
	if total >= star_1_score:
		stars = 1
	if total >= star_2_score:
		stars = 2
	if total >= star_3_score:
		stars = 3
	return stars


func to_dict() -> Dictionary:
	return {
		"profile_id": String(profile_id),
		"ricochet_points": ricochet_points.duplicate(),
		"destroy_points": destroy_points.duplicate(),
		"remaining_ammo_bonus": remaining_ammo_bonus,
		"star_1_score": star_1_score,
		"star_2_score": star_2_score,
		"star_3_score": star_3_score,
		"has_stars": has_stars,
	}


static func from_dict(data: Dictionary):
	var out = load("res://components/systems/score/score_profile.gd").new()
	out.profile_id = StringName(str(data.get("profile_id", out.profile_id)))
	out.ricochet_points = Dictionary(data.get("ricochet_points", out.ricochet_points)).duplicate()
	out.destroy_points = Dictionary(data.get("destroy_points", out.destroy_points)).duplicate()
	out.remaining_ammo_bonus = maxi(0, int(data.get("remaining_ammo_bonus", out.remaining_ammo_bonus)))
	out.star_1_score = maxi(0, int(data.get("star_1_score", out.star_1_score)))
	out.star_2_score = maxi(out.star_1_score, int(data.get("star_2_score", out.star_2_score)))
	out.star_3_score = maxi(out.star_2_score, int(data.get("star_3_score", out.star_3_score)))
	out.has_stars = bool(data.get("has_stars", out.has_stars))
	return out
