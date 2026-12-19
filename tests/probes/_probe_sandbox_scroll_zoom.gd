extends SceneTree
## Sonda temporária de diagnóstio (tests/probes/, padrão _probe_*.gd).
## Mede o roteamento de entrada na lista do editor Sandbox:
##   1) filtros de mouse na cadeia PaletteArea -> ToolScroll -> Tools -> botão;
##   2) wheel sobre botão / folga / mundo / header: quem recebe, scroll da
##      lista e zoom da câmera (sintoma do problema 2);
##   3) toque real (ScreenTouch/ScreenDrag) e mouse emulado (como o Android
##      gera a partir do toque): quem recebe e scroll da lista (problema 1);
##   4) seleção de ferramenta por toque/clique físico (não pode regredir).
## Não altera o projeto — só imprime medições.

const TS_PATH := "UILayer/PaletteArea/PaletteMargin/VBox/ToolScroll"

var _log: Array[String] = []
var _ft := Transform2D.IDENTITY


func _init() -> void:
	_run()


func _on_gui(event: InputEvent, tag: String) -> void:
	_log.append("%s:%s(dev=%d)" % [tag, event.get_class(), event.device])


func _connect_log(node: Node, tag: String) -> void:
	if node != null and not node.gui_input.is_connected(_on_gui.bind(tag)):
		node.gui_input.connect(_on_gui.bind(tag))


func _push(ev: InputEvent) -> void:
	# push_input aplica o inverso do final_transform no evento; pré-multiplica
	# para o evento chegar exatamente no ponto em coordenadas de canvas.
	var me := ev as InputEventMouse
	if me != null:
		me.position = (_ft * me.position)
		me.global_position = me.position
	else:
		var st := ev as InputEventScreenTouch
		if st != null:
			st.position = (_ft * st.position)
	root.push_input(ev)


func _wheel(pos: Vector2, button: int, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = pressed
	ev.position = pos
	ev.factor = 1.0
	ev.device = 0
	_push(ev)


func _hover(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = Vector2.ZERO
	ev.device = 0
	_push(ev)


func _mouse_click(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.device = 0
	_push(ev)


func _touch_drag(pos: Vector2, delta: Vector2) -> void:
	var st := InputEventScreenTouch.new()
	st.index = 0
	st.pressed = true
	st.position = pos
	st.device = 0
	_push(st)
	var p := pos
	for _i in 6:
		p += delta
		var sd := InputEventScreenDrag.new()
		sd.index = 0
		sd.position = p
		sd.relative = delta
		sd.velocity = delta * 60.0
		sd.device = 0
		_push(sd)
	var st2 := InputEventScreenTouch.new()
	st2.index = 0
	st2.pressed = false
	st2.position = p
	st2.device = 0
	_push(st2)


func _emu_drag(pos: Vector2, delta: Vector2) -> void:
	# Replica o que `emulate_mouse_from_touch` enfileira no Android:
	# MouseButton EMULADO no início do toque + MouseMotion EMULADO no arrasto.
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.device = InputEvent.DEVICE_ID_EMULATION
	_push(mb)
	var p := pos
	for _i in 6:
		p += delta
		var mm := InputEventMouseMotion.new()
		mm.position = p
		mm.relative = delta
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		mm.device = InputEvent.DEVICE_ID_EMULATION
		_push(mm)
	var mb2 := InputEventMouseButton.new()
	mb2.button_index = MOUSE_BUTTON_LEFT
	mb2.pressed = false
	mb2.position = p
	mb2.device = InputEvent.DEVICE_ID_EMULATION
	_push(mb2)


func _wheel_test(label: String, pos: Vector2, cam: GameCamera, ts: ScrollContainer) -> void:
	for entry in [[MOUSE_BUTTON_WHEEL_DOWN, "down"], [MOUSE_BUTTON_WHEEL_UP, "up"]]:
		_log.clear()
		var z0: float = cam._target_zoom
		var s0: int = ts.scroll_vertical
		_wheel(pos, entry[0], true)
		_wheel(pos, entry[0], false)
		print("  wheel %-4s @%-7s zoom %.4f -> %.4f | scroll %d -> %d | log=[%s]" % [
			entry[1], label, z0, cam._target_zoom, s0, ts.scroll_vertical, ", ".join(_log)])


func _run() -> void:
	# Viewport 1280x720 real (headless nasce 64x64 -> 1280x1280 com aspect
	# expand, onde a lista nem precisaria rolar).
	root.size = Vector2(1280, 720)
	await process_frame
	await process_frame
	_ft = root.get_final_transform()
	print("window size=%s final_transform=%s" % [str(root.size), str(_ft)])

	var packed: PackedScene = load("res://screens/sandbox_editor.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	for _i in 10:
		await process_frame

	var ts: ScrollContainer = inst.get_node(TS_PATH)
	var tools: Container = ts.get_node("Tools")
	var btn0: Control = tools.get_child(0)
	var btn1: Control = tools.get_child(1)
	var world: Control = inst.get_node("UILayer/WorldHitArea")
	var cam: GameCamera = inst.get_node("WorldArea/World/GameCamera")

	# Headless não aceita redimensionar a janela (fica 64x64 -> viewport
	# 1280x1280 com aspect expand), onde a lista inteira caberia e não
	# rolaria. Encolhe o ToolScroll até o mínimo (140) — só na sonda — para
	# o conteúdo (512) transbordar e a rolagem ser mensurável, como na
	# janela real 1280x720.
	ts.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	await process_frame
	await process_frame

	_connect_log(inst, "root")
	_connect_log(inst.get_node("UILayer/PaletteArea/PaletteMargin/VBox"), "vb")
	_connect_log(ts, "TS")
	_connect_log(tools, "tools")
	_connect_log(btn0, "btn0")
	_connect_log(btn1, "btn1")
	_connect_log(inst.get_node("UILayer/Header"), "header")
	_connect_log(world, "world")

	print("== 1. filtros de mouse (0=STOP 1=PASS 2=IGNORE) ==")
	print("  %-58s filter=%d" % ["<root SandboxEditor>", inst.mouse_filter])
	for p in [
		"UILayer/WorldHitArea", "UILayer/PaletteArea",
		"UILayer/PaletteArea/PaletteBg", "UILayer/PaletteArea/PaletteMargin",
		"UILayer/PaletteArea/PaletteMargin/VBox", TS_PATH,
		TS_PATH + "/Tools", "UILayer/Header", "UILayer/Header/NameEdit",
	]:
		var n := inst.get_node_or_null(p) as Control
		if n == null:
			print("  %-58s NULO" % p)
			continue
		print("  %-58s filter=%d" % [p, n.mouse_filter])
	print("  btn0 filter=%d btn1 filter=%d" % [btn0.mouse_filter, btn1.mouse_filter])
	print("  touchscreen_available=%s" % str(DisplayServer.is_touchscreen_available()))
	print("  ToolScroll rect=%s scroll=%d max=%d page=%d" % [
		str(ts.get_global_rect()), ts.scroll_vertical,
		int(ts.get_v_scroll_bar().max_value), int(ts.get_v_scroll_bar().page)])
	print("  btn0 rect=%s world rect=%s" % [
		str(btn0.get_global_rect()), str(world.get_global_rect())])

	var gap := Vector2(
		btn0.get_global_rect().get_center().x,
		(btn0.get_global_rect().end.y + btn1.get_global_rect().position.y) * 0.5)
	var btn_c: Vector2 = btn0.get_global_rect().get_center()
	var world_c: Vector2 = world.get_global_rect().get_center()
	var header_c: Vector2 = inst.get_node("UILayer/Header/NameEdit").get_global_rect().get_center()

	print("== 2. WHEEL (roda) — sintoma: zoom da câmera fora do mundo ==")
	ts.scroll_vertical = 0
	_wheel_test("btn", btn_c, cam, ts)
	ts.scroll_vertical = 0
	_wheel_test("gap", gap, cam, ts)
	ts.scroll_vertical = 0
	_wheel_test("world", world_c, cam, ts)
	ts.scroll_vertical = 0
	_wheel_test("header", header_c, cam, ts)

	print("== 2c. RODA NO LIMITE DA LISTA + MUNDO (idempotência) ==")
	# No limite do scroll a ScrollContainer NÃO absorve o evento: era o
	# vazamento clássico para o zoom (problema 2).
	ts.scroll_vertical = 0
	_log.clear()
	var z0: float = cam._target_zoom
	var sl0: int = ts.scroll_vertical
	_wheel(btn_c, MOUSE_BUTTON_WHEEL_UP, true)
	_wheel(btn_c, MOUSE_BUTTON_WHEEL_UP, false)
	print("  up@topo       zoom %.4f -> %.4f | scroll %d -> %d | log=[%s]" % [
		z0, cam._target_zoom, sl0, ts.scroll_vertical, ", ".join(_log)])
	ts.scroll_vertical = int(ts.get_v_scroll_bar().max_value) - int(ts.get_v_scroll_bar().page)
	_log.clear()
	z0 = cam._target_zoom
	sl0 = ts.scroll_vertical
	_wheel(btn_c, MOUSE_BUTTON_WHEEL_DOWN, true)
	_wheel(btn_c, MOUSE_BUTTON_WHEEL_DOWN, false)
	print("  down@fim      zoom %.4f -> %.4f | scroll %d -> %d | log=[%s]" % [
		z0, cam._target_zoom, sl0, ts.scroll_vertical, ", ".join(_log)])
	# Mundo: zoom in e out funcionam (com folga no clamp).
	ts.scroll_vertical = 0
	_log.clear()
	z0 = cam._target_zoom
	_wheel(world_c, MOUSE_BUTTON_WHEEL_UP, true)
	_wheel(world_c, MOUSE_BUTTON_WHEEL_UP, false)
	var z_in: float = cam._target_zoom
	_wheel(world_c, MOUSE_BUTTON_WHEEL_DOWN, true)
	_wheel(world_c, MOUSE_BUTTON_WHEEL_DOWN, false)
	print("  mundo up/down zoom %.4f -> %.4f -> %.4f | log=[%s]" % [
		z0, z_in, cam._target_zoom, ", ".join(_log)])

	print("== 2b. HOVER (sem botão) — revela quem é o gui_find_control ==")
	for entry in [["btn", btn_c], ["gap", gap], ["world", world_c]]:
		_log.clear()
		_hover(entry[1])
		print("  hover@%-7s log=[%s]" % [entry[0], ", ".join(_log)])

	print("== 3. TOQUE REAL (ScreenTouch+ScreenDrag) — sintoma: não rola ==")
	ts.scroll_vertical = 0
	_log.clear()
	var s0: int = ts.scroll_vertical
	_touch_drag(btn_c, Vector2(0, -30))
	print("  touch@btn  scroll %d -> %d | log=[%s]" % [s0, ts.scroll_vertical, ", ".join(_log)])
	ts.scroll_vertical = 0
	_log.clear()
	s0 = ts.scroll_vertical
	_touch_drag(gap, Vector2(0, -30))
	print("  touch@gap  scroll %d -> %d | log=[%s]" % [s0, ts.scroll_vertical, ", ".join(_log)])

	print("== 4. MOUSE EMULADO (gerado pelo toque no Android) ==")
	ts.scroll_vertical = 0
	_log.clear()
	s0 = ts.scroll_vertical
	_emu_drag(btn_c, Vector2(0, -30))
	print("  emu@btn    scroll %d -> %d | log=[%s]" % [s0, ts.scroll_vertical, ", ".join(_log)])
	ts.scroll_vertical = 0
	_log.clear()
	s0 = ts.scroll_vertical
	_emu_drag(gap, Vector2(0, -30))
	print("  emu@gap    scroll %d -> %d | log=[%s]" % [s0, ts.scroll_vertical, ", ".join(_log)])

	print("== 5. SELEÇÃO (não pode regredir) ==")
	var t0: int = inst._tool
	_log.clear()
	var st := InputEventScreenTouch.new()
	st.index = 0
	st.pressed = true
	st.position = btn1.get_global_rect().get_center()
	st.device = 0
	_push(st)
	var st2 := InputEventScreenTouch.new()
	st2.index = 0
	st2.pressed = false
	st2.position = st.position
	st2.device = 0
	_push(st2)
	print("  toque físico em btn1: tool %d -> %d (esperado %d) | log=[%s]" % [
		t0, inst._tool, (tools.get_child(1) as SandboxToolButton).cell,
		", ".join(_log)])
	t0 = inst._tool
	_log.clear()
	_mouse_click(btn0.get_global_rect().get_center(), true)
	_mouse_click(btn0.get_global_rect().get_center(), false)
	print("  clique mouse em btn0: tool %d -> %d | log=[%s]" % [
		t0, inst._tool, ", ".join(_log)])

	print("PROBE_SANDBOX_INPUT: FIM")
	quit(0)
