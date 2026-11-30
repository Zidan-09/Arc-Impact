extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var failures := 0
	for path in ["res://screens/sandbox_editor.tscn", "res://screens/custom_levels.tscn", "res://screens/levels.tscn", "res://screens/game.tscn"]:
		var res = ResourceLoader.load(path)
		if res == null:
			printerr("  [load] FALHOU: %s" % path)
			failures += 1
		else:
			print("  [load] ok: %s" % path)
	if failures == 0:
		var packed: PackedScene = ResourceLoader.load("res://screens/sandbox_editor.tscn")
		var inst = packed.instantiate()
		root.add_child(inst)
		await process_frame
		await process_frame
		print("  [inst] editor válido: %s" % str(is_instance_valid(inst)))
		if inst.has_node("WorldArea/World/GridView"):
			print("  [inst] GridView presente")
		else:
			printerr("  [editor] GridView ausente")
			failures += 1
		if inst.has_node("UILayer/PaletteArea/PaletteMargin/VBox/TestButton"):
			print("  [inst] TestButton presente, disabled=%s" % str(inst.get_node("UILayer/PaletteArea/PaletteMargin/VBox/TestButton").disabled))
		else:
			printerr("  [editor] TestButton ausente")
			failures += 1
		# Caminho lista -> nova -> editor
		var custom_packed: PackedScene = ResourceLoader.load("res://screens/custom_levels.tscn")
		var custom = custom_packed.instantiate()
		root.add_child(custom)
		await process_frame
		await process_frame
		var cards = custom.get_node("ListArea/Scroll/Cards").get_child_count()
		print("  [inst] cards=%d" % cards)
		custom._on_new_pressed()
		for _i in 120:
			if current_scene != null and String(current_scene.scene_file_path) == "res://screens/sandbox_editor.tscn":
				break
			await process_frame
		if current_scene != null and String(current_scene.scene_file_path) == "res://screens/sandbox_editor.tscn":
			print("  [nav] nova -> editor ok")
			var tb = current_scene.get_node_or_null("UILayer/PaletteArea/PaletteMargin/VBox/TestButton")
			print("  [nav] editor TestButton disabled=%s" % str(tb.disabled if tb != null else "NULO"))
		else:
			printerr("  [nav] nova -> editor FALHOU (cena=%s)" % str(current_scene.scene_file_path if current_scene != null else "nula"))
			failures += 1
		# Caminho voltar do editor para a lista
		if current_scene != null and current_scene.has_method("_on_back_pressed"):
			current_scene._on_back_pressed()
			for _i in 120:
				if current_scene != null and String(current_scene.scene_file_path) == "res://screens/custom_levels.tscn":
					break
				await process_frame
			if current_scene != null and String(current_scene.scene_file_path) == "res://screens/custom_levels.tscn":
				print("  [nav] editor -> lista ok")
			else:
				printerr("  [nav] editor -> lista FALHOU")
				failures += 1
	if failures == 0:
		print("SANDBOX_EDITOR_TEST: PASS")
	else:
		printerr("SANDBOX_EDITOR_TEST: FAIL (%d)" % failures)
	quit(failures)
