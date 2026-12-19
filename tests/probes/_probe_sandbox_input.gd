extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	await process_frame
	await process_frame
	var packed: PackedScene = ResourceLoader.load("res://screens/sandbox_editor.tscn")
	if packed == null:
		printerr("PROBE load failed")
		quit(1)
		return
	var inst = packed.instantiate()
	root.add_child(inst)
	for i in 12:
		await process_frame
	if current_scene == null:
		# instantiated manually, use inst
		pass
	var editor = inst
	print("PROBE viewport=", root.size if root.has_method("get") else get_root().size)
	print("PROBE viewport_rect=", get_root().get_visible_rect())
	var gv = editor.get_node_or_null("WorldArea/World/GridView")
	var cam = editor.get_node_or_null("WorldArea/World/GameCamera")
	var wha = editor.get_node_or_null("UILayer/WorldHitArea")
	var world = editor.get_node_or_null("WorldArea/World")
	print("PROBE grid pos=", gv.position, " grid=", gv.grid.cols if gv.grid != null else -1, "x", gv.grid.rows if gv.grid != null else -1)
	print("PROBE origin_for=", GridState.origin_for(gv.grid.cols, gv.grid.rows) if gv.grid != null else Vector2.ZERO)
	print("PROBE phase_bounds=", gv.grid.phase_bounds() if gv.grid != null else Rect2())
	print("PROBE cam pos=", cam.position, " zoom=", cam.zoom, " bounds=", cam.bounds)
	print("PROBE cam view_rect=", cam.view_rect(), " wha_rect=", wha.get_global_rect(), " wha_size=", wha.size)
	print("PROBE cam canvas_xform=", cam.get_canvas_transform())
	print("PROBE world global=", world.get_global_transform(), " gv global=", gv.get_global_transform(), " gv global_canvas=", gv.get_global_transform_with_canvas())
	# round-trip cells
	var cells = [Vector2i(0,0), Vector2i(13,8), Vector2i(25,0), Vector2i(0,15), Vector2i(25,15), Vector2i(12,7)]
	for c in cells:
		var w: Vector2 = gv.grid.world_pos(c.x, c.y)
		var screen: Vector2 = cam.get_canvas_transform() * w
		var back_w: Vector2 = cam.screen_to_world(screen)
		var local: Vector2 = gv.to_local(back_w)
		var col := floori(local.x / GridState.CELL_SIZE)
		var row := floori(local.y / GridState.CELL_SIZE)
		print("PROBE cell ", c, " world=", w, " screen=", screen, " back_w=", back_w, " local=", local, " -> ", Vector2i(col,row), " in=", gv.grid.in_bounds(col,row))
	# sample screen points across WorldHitArea
	var r: Rect2 = wha.get_global_rect()
	var pts = [
		r.position + Vector2(10,10),
		r.position + r.size*Vector2(0.5,0.5),
		r.position + r.size - Vector2(10,10),
		r.position + Vector2(10, r.size.y-10),
		r.position + Vector2(r.size.x-10, 10),
	]
	for p in pts:
		var w2: Vector2 = cam.screen_to_world(p)
		var l2: Vector2 = gv.to_local(w2)
		var col2 := floori(l2.x / GridState.CELL_SIZE)
		var row2 := floori(l2.y / GridState.CELL_SIZE)
		var ok: bool = gv.grid.in_bounds(col2,row2) if gv.grid != null else false
		print("PROBE screen ", p, " -> world ", w2, " local ", l2, " cell ", Vector2i(col2,row2), " in=", ok)
	# also check make_canvas_position_local
	for p in pts:
		var l3: Vector2 = gv.make_canvas_position_local(p)
		var col3 := floori(l3.x / GridState.CELL_SIZE)
		var row3 := floori(l3.y / GridState.CELL_SIZE)
		print("PROBE via_make_canvas screen ", p, " local ", l3, " cell ", Vector2i(col3,row3))
	print("PROBE_DONE")
	quit(0)
