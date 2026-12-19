class_name ScoreProfileFactory
extends RefCounted

const ScoreProfileScript := preload("res://components/systems/score/score_profile.gd")

static func for_level(archetype: StringName, ammo: int, is_sandbox: bool = false):
	var p = ScoreProfileScript.new()
	if is_sandbox:
		p.profile_id = &"sandbox"
		p.has_stars = false
		return p
	match archetype:
		&"open_shot":
			p.profile_id = &"precision"
			p.ricochet_points[&"floor"] = 25
			p.ricochet_points[&"stone"] = 50
			p.ricochet_points[&"metal"] = 50
			p.ricochet_points[&"boundary"] = 50
		&"glass_barrier":
			p.profile_id = &"destruction"
			p.ricochet_points[&"floor"] = 50
			p.ricochet_points[&"stone"] = 75
			p.ricochet_points[&"metal"] = 75
			p.ricochet_points[&"boundary"] = 75
		&"stone_gate":
			p.profile_id = &"destruction"
			p.ricochet_points[&"floor"] = 50
			p.ricochet_points[&"stone"] = 75
			p.ricochet_points[&"metal"] = 75
			p.ricochet_points[&"boundary"] = 75
		&"blocked_direct":
			p.profile_id = &"ricochet"
			p.ricochet_points[&"floor"] = 100
			p.ricochet_points[&"stone"] = 125
			p.ricochet_points[&"metal"] = 150
			p.ricochet_points[&"boundary"] = 150
		&"combo_order":
			p.profile_id = &"ricochet"
			p.ricochet_points[&"floor"] = 100
			p.ricochet_points[&"stone"] = 125
			p.ricochet_points[&"metal"] = 150
			p.ricochet_points[&"boundary"] = 150
		&"bunker":
			p.profile_id = &"hybrid"
	_derive_thresholds(p, ammo)
	return p


static func _derive_thresholds(p, ammo: int) -> void:
	# Os limites são determinísticos e deixam a economia de munição ser a
	# principal via de estrelas em tiros abertos; destruções/ricochetes elevam
	# o teto em fases que os incentivam.
	var reserve = maxi(ammo - 1, 0) * p.remaining_ammo_bonus
	p.star_1_score = 0 if reserve == 0 else maxi(500, reserve / 3)
	p.star_2_score = 0 if reserve == 0 else maxi(p.star_1_score, reserve * 2 / 3)
	p.star_3_score = reserve
