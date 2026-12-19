extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var failures := 0
	for path in ["res://components/ui/buttons/custom-button/CustomButton.tscn", "res://screens/levels.tscn", "res://screens/custom_levels.tscn"]:
		var res = ResourceLoader.load(path)
		if res == null:
			printerr("  [load] FALHOU: %s" % path)
			failures += 1
		else:
			print("  [load] ok: %s" % path)
	if failures == 0:
		var packed: PackedScene = ResourceLoader.load("res://screens/custom_levels.tscn")
		var inst = packed.instantiate()
		root.add_child(inst)
		await process_frame
		await process_frame
		print("  [inst] CustomLevels instanciada: %s" % str(is_instance_valid(inst)))
		if inst.has_node("ListArea/Scroll/Cards"):
			print("  [inst] cards=%d" % inst.get_node("ListArea/Scroll/Cards").get_child_count())
		# Simula o clique do botão Personalizados via levels.gd
		var lvpacked: PackedScene = ResourceLoader.load("res://screens/levels.tscn")
		var lv = lvpacked.instantiate()
		root.add_child(lv)
		await process_frame
		await process_frame
		var btn = lv.get_node_or_null("CustomEntry/Custom")
		print("  [inst] botao Personalizados: %s" % str(btn))
		if btn == null:
			printerr("  [levels] CustomEntry/Custom ausente")
			failures += 1
	if failures == 0:
		print("SANDBOX_LOAD_TEST: PASS")
	else:
		printerr("SANDBOX_LOAD_TEST: FAIL (%d)" % failures)
	quit(failures)
