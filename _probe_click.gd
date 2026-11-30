extends SceneTree

# Diagnostico de entrega: GUI consome? _unhandled_input recebe? _paint_at resolve?
# Roda o mesmo ponto por 3 caminhos e compara.

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await process_frame
	await process_frame
	change_scene_to_file("res://screens/sandbox_editor.tscn")
	var editor = null
	for i in 240:
		if current_scene != null and String(current_scene.scene_file_path) == "res://screens/sandbox_editor.tscn":
			editor = current_scene
			break
		await process_frame
	if editor == null:
		printerr("PROBE editor did not open")
		quit(1)
		return
	for i in 20:
		await process_frame
	var gv = editor.get_node_or_null("WorldArea/World/GridView")
	print("PROBE root mf=", (editor as Control).mouse_filter, " tool=", editor._tool)
	print("PROBE win=", DisplayServer.window_get_size(), " viewport=", root.size)
	var target := Vector2i(10, 5)
	var lc: Vector2 = (Vector2(target) + Vector2(0.5, 0.5)) * GridState.CELL_SIZE
	var ts: Vector2 = gv.get_global_transform_with_canvas() * lc
	print("PROBE ts(10,5)=", ts)
	# caminho A: direto (matematica)
	gv.grid.set_cell(10, 5, GridState.Cell.EMPTY)
	editor._paint_at(ts)
	print("PROBE A direto _paint_at -> cell=", gv.grid.get_cell(10, 5), " (esperado 1)")
	# caminho B: _unhandled_input direto
	gv.grid.set_cell(10, 5, GridState.Cell.EMPTY)
	editor._painting = false
	var mb := InputEventMouseButton.new()
	mb.position = ts
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	editor._unhandled_input(mb)
	print("PROBE B _unhandled_input -> cell=", gv.grid.get_cell(10, 5), " painting=", editor._painting, " (esperado 1/true)")
	# caminho C: via viewport (GUI primeiro)
	gv.grid.set_cell(10, 5, GridState.Cell.EMPTY)
	editor._painting = false
	var mb2 := InputEventMouseButton.new()
	mb2.position = ts
	mb2.button_index = MOUSE_BUTTON_LEFT
	mb2.pressed = true
	# diagnostico: quem a GUI acha antes de entregar?
	var gui := root.gui_get_focus_owner()
	print("PROBE C focus=", gui)
	root.push_input(mb2)
	for i in 6:
		await process_frame
	print("PROBE C push_input -> cell=", gv.grid.get_cell(10, 5), " painting=", editor._painting, " (esperado 1/true)")
	# caminho D: notify _input no editor (ve se chega algo)
	gv.grid.set_cell(10, 5, GridState.Cell.EMPTY)
	editor._painting = false
	print("PROBE D viewport physics_object_picking=", root.physics_object_picking, " gui_snap=", root.gui_snap_controls_to_pixels)
	print("PROBE_DONE")
	quit(0)
