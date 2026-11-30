extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var sub := SubViewport.new()
	sub.size = Vector2i(1280, 720)
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sub.gui_disable_input = false
	root.add_child(sub)
	await process_frame
	var packed: PackedScene = ResourceLoader.load("res://screens/sandbox_editor.tscn")
	var editor = packed.instantiate()
	sub.add_child(editor)
	for i in 20:
		await process_frame
	var gv = editor.get_node_or_null("WorldArea/World/GridView")
	var cam = editor.get_node_or_null("WorldArea/World/GameCamera")
	print("PROBE6 root mf=", editor.mouse_filter)
	# pick an empty cell near center
	var target := Vector2i(5, 5)
	print("PROBE6 before cell(5,5)=", gv.grid.get_cell(5, 5), " tool=", editor._tool)
	var lc: Vector2 = (Vector2(target) + Vector2(0.5, 0.5)) * GridState.CELL_SIZE
	var ts: Vector2 = gv.get_global_transform_with_canvas() * lc
	print("PROBE6 true_screen of (5,5)=", ts)
	# 1) mouse motion via real viewport pipeline
	gv.set_hover(Vector2i(-1, -1))
	var mm := InputEventMouseMotion.new()
	mm.position = ts
	mm.global_position = ts
	sub.push_input(mm)
	for i in 5:
		await process_frame
	print("PROBE6 after push motion hover=", gv.hover_cell, " (esperado (5,5) se evento chega)")
	# 2) mouse button press via real pipeline
	var mb := InputEventMouseButton.new()
	mb.position = ts
	mb.global_position = ts
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	sub.push_input(mb)
	for i in 5:
		await process_frame
	print("PROBE6 after push click cell(5,5)=", gv.grid.get_cell(5, 5), " painting=", editor._painting, " (esperado 1=FLOOR se evento chega)")
	# 3) direct call bypassing GUI (prova que a matematica esta certa)
	editor._hover_at(ts)
	print("PROBE6 direct _hover_at hover=", gv.hover_cell)
	editor._paint_at(ts)
	print("PROBE6 direct _paint_at cell(5,5)=", gv.grid.get_cell(5, 5))
	# 4) agora libera o root e repete via pipeline
	editor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gv.grid.set_cell(5, 5, GridState.Cell.EMPTY)
	gv.set_hover(Vector2i(-1, -1))
	for i in 3:
		await process_frame
	var mm2 := InputEventMouseMotion.new()
	mm2.position = ts
	mm2.global_position = ts
	sub.push_input(mm2)
	for i in 5:
		await process_frame
	print("PROBE6 root=IGNORE motion hover=", gv.hover_cell)
	var mb2 := InputEventMouseButton.new()
	mb2.position = ts
	mb2.global_position = ts
	mb2.button_index = MOUSE_BUTTON_LEFT
	mb2.pressed = true
	sub.push_input(mb2)
	for i in 5:
		await process_frame
	print("PROBE6 root=IGNORE click cell(5,5)=", gv.grid.get_cell(5, 5), " painting=", editor._painting)
	print("PROBE6_DONE")
	quit(0)
