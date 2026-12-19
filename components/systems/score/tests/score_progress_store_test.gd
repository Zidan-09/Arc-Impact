extends SceneTree

const Store := preload("res://components/systems/score/score_progress_store.gd")
const PATH := "user://score_progress_store_test.json"

func _init() -> void:
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(PATH + suffix):
			DirAccess.remove_absolute(PATH + suffix)
	var failures := 0
	Store.record_best(4, 1200, 1, PATH)
	Store.record_best(4, 900, 3, PATH)
	var best: Dictionary = Store.best_for(4, PATH)
	if int(best.get("best_score", 0)) != 1200 or int(best.get("best_stars", 0)) != 3:
		failures += 1
		printerr("[best] monotonicidade falhou: %s" % str(best))
	Store.reset(PATH)
	if not Store.load_all(PATH).is_empty():
		failures += 1
		printerr("[reset] resultados permaneceram")
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(PATH + suffix):
			DirAccess.remove_absolute(PATH + suffix)
	if failures == 0:
		print("SCORE_PROGRESS_STORE_TEST: PASS")
	quit(failures)
