extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	await process_frame
	await process_frame
	var packed: PackedScene = ResourceLoader.load("res://screens/sandbox_editor.tscn")
	var editor = packed.instantiate()
	root.add_child(editor)
	for i in 12:
		await process_frame
	var gv = editor.get_node_or_null("WorldArea/World/GridView")
	var cam = editor.get_node_or_null("WorldArea/World/GameCamera")
	print("PROBE2 cam pos=", cam.position, " zoom=", cam.zoom)
	print("PROBE2 gv global=", gv.get_global_transform(), " canvas=", gv.get_global_transform_with_canvas())
	print("PROBE2 cam canvas_xform=", cam.get_canvas_transform())
	var test_cells = [Vector2i(0,0), Vector2i(25,0), Vector2i(0,15), Vector2i(25,15), Vector2i(13,8), Vector2i(5,5)]
	for c in test_cells:
		var local_center: Vector2 = (Vector2(c) + Vector2(0.5,0.5)) * GridState.CELL_SIZE
		var true_screen: Vector2 = gv.get_global_transform_with_canvas() * local_center
		# old path
		var w_old: Vector2 = cam.screen_to_world(true_screen)
		var l_old: Vector2 = gv.to_local(w_old)
		var col_old := floori(l_old.x / GridState.CELL_SIZE)
		var row_old := floori(l_old.y / GridState.CELL_SIZE)
		# new path
		var l_new: Vector2 = gv.make_canvas_position_local(true_screen)
		var col_new := floori(l_new.x / GridState.CELL_SIZE)
		var row_new := floori(l_new.y / GridState.CELL_SIZE)
		print("PROBE2 cell ", c, " local=", local_center, " true_screen=", true_screen, " old->", Vector2i(col_old,row_old), " l_old=", l_old, " new->", Vector2i(col_new,row_new), " l_new=", l_new)
	print("PROBE2_DONE")
	quit(0)
