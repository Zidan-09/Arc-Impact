extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var failures := 0
	# 1) Levels abre (entrada sandbox presente)
	change_scene_to_file("res://screens/levels.tscn")
	var levels = await _wait_scene("res://screens/levels.tscn")
	if levels == null:
		printerr("  [nav] levels não abriu")
		quit(1)
		return
	if not levels.has_node("CustomEntry/Custom"):
		printerr("  [nav] botão Personalizados ausente")
		failures += 1
	# 2) Clique no botão => custom_levels abre
	var btn = levels.get_node_or_null("CustomEntry/Custom")
	if btn != null:
		btn.pressed.emit()
		var custom = await _wait_scene("res://screens/custom_levels.tscn")
		if custom == null:
			printerr("  [nav] custom_levels não abriu")
			failures += 1
		else:
			print("  cards=%d" % custom.get_node("ListArea/Scroll/Cards").get_child_count())
			# 3) Volta para levels
			custom._on_back_pressed()
			var back = await _wait_scene("res://screens/levels.tscn")
			if back == null:
				printerr("  [nav] voltar p/ levels falhou")
				failures += 1
	if failures == 0:
		print("SANDBOX_NAV_TEST: PASS")
	else:
		printerr("SANDBOX_NAV_TEST: FAIL (%d)" % failures)
	quit(failures)

func _wait_scene(path: String) -> Node:
	for _i in 120:
		if current_scene != null and String(current_scene.scene_file_path) == path:
			return current_scene
		await process_frame
	return null
