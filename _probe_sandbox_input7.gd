extends SceneTree

var _log: FileAccess

func _plog(s: String) -> void:
	print(s)
	if _log != null:
		_log.store_line(s)

func _init() -> void:
	_log = FileAccess.open("user://probe_sandbox.txt", FileAccess.WRITE)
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
	_plog("PROBE root mf=%d (0=STOP,1=PASS,2=IGNORE)" % editor.mouse_filter)
	_plog("PROBE cam pos=%s zoom=%s" % [str(cam.position), str(cam.zoom)])
	# 1) dump control tree rects
	_dump(editor, "")
	# 2) manual hit test: topmost control under several points
	var pts = [
		Vector2(524, 414), Vector2(100, 200), Vector2(100, 650),
		Vector2(900, 200), Vector2(900, 650), Vector2(1200, 400),
		Vector2(640, 50), Vector2(30, 690),
	]
	for p in pts:
		_plog("PROBE hit %s -> %s" % [str(p), _top_hit(editor, p)])
	# 3) math check for some cells
	for c in [Vector2i(0, 0), Vector2i(25, 0), Vector2i(0, 15), Vector2i(25, 15), Vector2i(13, 8), Vector2i(2, 13)]:
		var lc: Vector2 = (Vector2(c) + Vector2(0.5, 0.5)) * GridState.CELL_SIZE
		var ts: Vector2 = gv.get_global_transform_with_canvas() * lc
		editor._hover_at(ts)
		_plog("PROBE cell %s screen=%s hover=%s hit=%s" % [str(c), str(ts), str(gv.hover_cell), _top_hit(editor, ts)])
	# 4) synthetic input through the real pipeline
	var target := Vector2i(5, 5)
	var lc2: Vector2 = (Vector2(target) + Vector2(0.5, 0.5)) * GridState.CELL_SIZE
	var ts2: Vector2 = gv.get_global_transform_with_canvas() * lc2
	gv.grid.set_cell(5, 5, GridState.Cell.EMPTY)
	gv.set_hover(Vector2i(-1, -1))
	for i in 3:
		await process_frame
	_plog("PROBE push test at %s (cell 5,5 before=%d)" % [str(ts2), gv.grid.get_cell(5, 5)])
	var mm := InputEventMouseMotion.new()
	mm.position = ts2
	sub.push_input(mm)
	for i in 5:
		await process_frame
	_plog("PROBE after motion hover=%s (want (5,5))" % str(gv.hover_cell))
	var mb := InputEventMouseButton.new()
	mb.position = ts2
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	sub.push_input(mb)
	for i in 5:
		await process_frame
	_plog("PROBE after click cell(5,5)=%d painting=%s (want 1/FLOOR)" % [gv.grid.get_cell(5, 5), str(editor._painting)])
	var mb_up := InputEventMouseButton.new()
	mb_up.position = ts2
	mb_up.button_index = MOUSE_BUTTON_LEFT
	mb_up.pressed = false
	sub.push_input(mb_up)
	for i in 3:
		await process_frame
	# 5) retry with root IGNORE
	editor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gv.grid.set_cell(5, 5, GridState.Cell.EMPTY)
	gv.set_hover(Vector2i(-1, -1))
	for i in 3:
		await process_frame
	var mm2 := InputEventMouseMotion.new()
	mm2.position = ts2
	sub.push_input(mm2)
	for i in 5:
		await process_frame
	_plog("PROBE root=IGNORE motion hover=%s" % str(gv.hover_cell))
	var mb2 := InputEventMouseButton.new()
	mb2.position = ts2
	mb2.button_index = MOUSE_BUTTON_LEFT
	mb2.pressed = true
	sub.push_input(mb2)
	for i in 5:
		await process_frame
	_plog("PROBE root=IGNORE click cell(5,5)=%d painting=%s" % [gv.grid.get_cell(5, 5), str(editor._painting)])
	_plog("PROBE_DONE")
	if _log != null:
		_log.close()
	quit(0)

func _dump(n: Node, indent: String) -> void:
	if n is Control:
		var c := n as Control
		_plog("PROBE tree %s%s mf=%d vis=%s rect=%s" % [indent, n.get_path(), c.mouse_filter, str(c.visible), str(c.get_global_rect())])
	for ch in n.get_children():
		_dump(ch, indent + "  ")

func _top_hit(editor: Node, p: Vector2) -> String:
	var best := ""
	var best_layer := -1000
	var best_order := -1
	var order := 0
	var stack: Array = [editor]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		order += 1
		if n is Control:
			var c := n as Control
			if c.visible and c.mouse_filter != Control.MOUSE_FILTER_IGNORE and c.get_global_rect().has_point(p):
				var layer := 0
				var cl := c.get_canvas_layer_node()
				if cl != null:
					layer = (cl as CanvasLayer).layer
				if layer > best_layer or (layer == best_layer and order > best_order):
					best_layer = layer
					best_order = order
					best = "%s mf=%d" % [str(n.get_path()), c.mouse_filter]
		for ch in n.get_children():
			stack.push_back(ch)
	if best == "":
		return "(nenhum)"
	return best
