extends SceneTree

const Profile := preload("res://components/systems/score/score_profile.gd")
const Tracker := preload("res://components/systems/score/score_tracker.gd")

func _init() -> void:
	var failures := 0
	var profile = Profile.new()
	profile.star_1_score = 100
	profile.star_2_score = 200
	profile.star_3_score = 300
	profile.remaining_ammo_bonus = 100
	var tracker = Tracker.new(profile)
	tracker.record_ricochet(1, 9, &"metal", 10)
	tracker.record_ricochet(1, 9, &"metal", 11) # contato contínuo: ignora
	tracker.record_ricochet(1, 9, &"metal", 13) # retorno real: aceita
	tracker.record_destroyed("obs_1", &"glass")
	tracker.record_destroyed("obs_1", &"glass")
	tracker.record_destroyed("obs_2", &"stone")
	if tracker.result.ricochet_score != 200 or tracker.result.obstacle_score != 400:
		failures += 1
		printerr("[events] subtotais incorretos: %s" % str(tracker.result.to_dict()))
	var result = tracker.close_victory(3, 2)
	if result.ammo_bonus != 200 or result.total_score != 800 or result.stars != 3:
		failures += 1
		printerr("[victory] resultado incorreto: %s" % str(result.to_dict()))
	if failures == 0:
		print("SCORE_TRACKER_TEST: PASS")
	quit(failures)
