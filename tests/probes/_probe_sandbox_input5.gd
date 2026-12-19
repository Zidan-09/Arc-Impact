extends SceneTree

var unhandled_count := 0

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	# Build minimal GUI: root Control STOP full-rect with _unhandled_input on self? SceneTree has _unhandled_input? Use a Node with callback via scene.
	# Simpler: instantiate two mini scenes and feed synthetic events through Viewport.push_input? Headless viewport gui hit test needs real layout.
	# Instead inspect: print mouse_filter defaults of key nodes in sandbox editor + game.
	var s_off := "res://screens/sandbox_editor.tscn"
	var g_off := "res://screens/game.tscn"
	var sp: PackedScene = ResourceLoader.load(s_off)
	var gp: PackedScene = ResourceLoader.load(g_off)
	var s = sp.instantiate()
	var g = gp.instantiate()
	root.add_child(s)
	root.add_child(g)
	await process_frame
	await process_frame
	print("PROBE5 sandbox root mf=", s.mouse_filter, " (0=STOP,1=PASS,2=IGNORE)")
	print("PROBE5 game root mf=", g.mouse_filter)
	for path in ["WorldArea", "UILayer/WorldHitArea", "UILayer/PaletteArea", "UILayer/PaletteArea/PaletteBg", "UILayer/PaletteArea/PaletteMargin", "UILayer/PaletteArea/PaletteMargin/VBox", "Header", "Hint"]:
		var n = s.get_node_or_null(path)
		print("PROBE5 sandbox ", path, " mf=", n.mouse_filter if n != null else "NULO", " visible=", n.visible if n != null else "?")
	for path in ["WorldArea", "UILayer/WorldHitArea", "UILayer/ControlsArea", "Header"]:
		var n2 = g.get_node_or_null(path)
		print("PROBE5 game ", path, " mf=", n2.mouse_filter if n2 != null else "NULO")
	print("PROBE5_DONE")
	quit(0)
