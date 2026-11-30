extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	# try to force 1280x720 window
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await process_frame
	await process_frame
	print("PROBE3 window=", DisplayServer.window_get_size(), " root=", root.size)
	change_scene_to_file("res://screens/sandbox_editor.tscn")
	var editor = null
	for i in 120:
		await process_frame
		if current_scene != null and String(current_scene.scene_file_path) == "res://screens/sandbox_editor.tscn":
			editor = current_scene
			break
	if editor == null:
		printerr("PROBE3 editor did not open")
		quit(1)
		return
	for i in 10:
		await process_frame
	var gv = editor.get_node_or_null("WorldArea/World/GridView")
	var cam = editor.get_node_or_null("WorldArea/World/GameCamera")
	var wha = editor.get_node_or_null("UILayer/WorldHitArea")
	print("PROBE3 window=", DisplayServer.window_get_size(), " visible=", root.get_visible_rect())
	print("PROBE3 wha_rect=", wha.get_global_rect(), " size=", wha.size)
	print("PROBE3 cam pos=", cam.position, " zoom=", cam.zoom, " bounds=", cam.bounds)
	print("PROBE3 cam view_rect=", cam.view_rect())
	print("PROBE3 grid pos=", gv.position, " dims=", gv.grid.cols, "x", gv.grid.rows)
	# grid screen rect via corners
	var corners = [Vector2.ZERO, Vector2(gv.grid.cols, 0) * GridState.CELL_SIZE, Vector2(0, gv.grid.rows) * GridState.CELL_SIZE, Vector2(gv.grid.cols, gv.grid.rows) * GridState.CELL_SIZE]
	var gmin = Vector2.INF
	var gmax = Vector2(-INF, -INF)
	for lc in corners:
		var s: Vector2 = gv.get_global_transform_with_canvas() * lc
		gmin.x = minf(gmin.x, s.x)
		gmin.y = minf(gmin.y, s.y)
		gmax.x = maxf(gmax.x, s.x)
		gmax.y = maxf(gmax.y, s.y)
	print("PROBE3 grid_screen_rect=[P:", gmin, " S:", gmax - gmin, "]")
	# sweep over WorldHitArea calling the real _hover_at
	var r: Rect2 = wha.get_global_rect()
	var inside := 0
	var total := 0
	var min_col := 999
	var max_col := -999
	var min_row := 999
	var max_row := -999
	for iy in 11:
		for ix in 11:
			var p := Vector2(r.position.x + r.size.x * ix / 10.0, r.position.y + r.size.y * iy / 10.0)
			total += 1
			editor._hover_at(p)
			var h: Vector2i = gv.hover_cell
			if h.x >= 0:
				inside += 1
				min_col = mini(min_col, h.x)
				max_col = maxi(max_col, h.x)
				min_row = mini(min_row, h.y)
				max_row = maxi(max_row, h.y)
	print("PROBE3 hover sweep: ", inside, "/", total, " in-bounds; cols[", min_col, "..", max_col, "] rows[", min_row, "..", max_row, "] grid=26x16")
	# per-row detail: which screen y maps to which row at center-x
	for iy in 13:
		var p := Vector2(r.get_center().x, r.position.y + r.size.y * iy / 12.0)
		editor._hover_at(p)
		print("PROBE3 y=", snappedf(p.y, 1.0), " -> hover=", gv.hover_cell)
	print("PROBE3_DONE")
	quit(0)
