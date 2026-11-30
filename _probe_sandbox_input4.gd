extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var sub := SubViewport.new()
	sub.size = Vector2i(1280, 720)
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(sub)
	await process_frame
	var packed: PackedScene = ResourceLoader.load("res://screens/sandbox_editor.tscn")
	var editor = packed.instantiate()
	sub.add_child(editor)
	for i in 20:
		await process_frame
	var gv = editor.get_node_or_null("WorldArea/World/GridView")
	var cam = editor.get_node_or_null("WorldArea/World/GameCamera")
	var wha = editor.get_node_or_null("UILayer/WorldHitArea")
	print("PROBE4 sub=", sub.size, " visible=", sub.get_visible_rect())
	print("PROBE4 wha_rect=", wha.get_global_rect(), " size=", wha.size)
	print("PROBE4 cam pos=", cam.position, " zoom=", cam.zoom, " bounds=", cam.bounds)
	print("PROBE4 view_rect=", cam.view_rect())
	print("PROBE4 grid pos=", gv.position)
	var corners = [Vector2.ZERO, Vector2(gv.grid.cols, 0) * GridState.CELL_SIZE, Vector2(0, gv.grid.rows) * GridState.CELL_SIZE, Vector2(gv.grid.cols, gv.grid.rows) * GridState.CELL_SIZE]
	var gmin = Vector2.INF
	var gmax = Vector2(-INF, -INF)
	for lc in corners:
		var s: Vector2 = gv.get_global_transform_with_canvas() * lc
		gmin.x = minf(gmin.x, s.x)
		gmin.y = minf(gmin.y, s.y)
		gmax.x = maxf(gmax.x, s.x)
		gmax.y = maxf(gmax.y, s.y)
	print("PROBE4 grid_screen_rect=[P:", gmin, " S:", gmax - gmin, "]")
	var r: Rect2 = wha.get_global_rect()
	# sweep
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
	print("PROBE4 hover sweep: ", inside, "/", total, " cols[", min_col, "..", max_col, "] rows[", min_row, "..", max_row, "]")
	for iy in 13:
		var p := Vector2(r.get_center().x, r.position.y + r.size.y * iy / 12.0)
		editor._hover_at(p)
		print("PROBE4 y=", snappedf(p.y, 1.0), " -> ", gv.hover_cell)
	# also test all cells round-trip via true_screen
	var fails := 0
	for row in gv.grid.rows:
		for col in gv.grid.cols:
			var lc2: Vector2 = (Vector2(col, row) + Vector2(0.5, 0.5)) * GridState.CELL_SIZE
			var ts: Vector2 = gv.get_global_transform_with_canvas() * lc2
			editor._hover_at(ts)
			if gv.hover_cell != Vector2i(col, row):
				fails += 1
				if fails < 10:
					print("PROBE4 MISMATCH cell ", Vector2i(col,row), " screen ", ts, " hover ", gv.hover_cell)
	print("PROBE4 roundtrip fails=", fails)
	print("PROBE4_DONE")
	quit(0)
