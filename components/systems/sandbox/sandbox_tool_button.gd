class_name SandboxToolButton extends PanelContainer
## Botão da paleta do editor Sandbox: sprite real do elemento + contorno
## de seleção. Sem deformação (aspecto preservado), área de toque ampla
## (mínimo 64x64), destaque só no selecionado.

signal chosen(cell: int)

const MIN_SIZE := Vector2(180, 68)

var cell: int = GridState.Cell.FLOOR
var _icon: TextureRect = null
var _name_label: Label = null
var _normal_style: StyleBoxFlat = null
var _selected_style: StyleBoxFlat = null

static var _tex_cache := {}


static func texture_for(cell_value: int) -> Texture2D:
	if _tex_cache.has(cell_value):
		return _tex_cache[cell_value] as Texture2D
	var path := ""
	match cell_value:
		GridState.Cell.CANNON:
			path = "res://assets/sprite/cannon/complete.png"
		GridState.Cell.TARGET:
			path = "res://assets/sprite/target/complete.png"
		GridState.Cell.FLOOR:
			path = "res://assets/sprite/floor/floor.png"
		GridState.Cell.GLASS:
			path = "res://assets/sprite/obstacles/glass/glass_square.jpg"
		GridState.Cell.STONE:
			path = "res://assets/sprite/obstacles/stone/stone_square.jpg"
		GridState.Cell.METAL:
			path = "res://assets/sprite/obstacles/metal/metal_square.jpg"
		GridState.Cell.STRUCTURE:
			path = "res://assets/sprite/structure/structure.png"
		_:
			path = ""
	var tex: Texture2D = null
	if not path.is_empty() and ResourceLoader.exists(path):
		tex = ResourceLoader.load(path) as Texture2D
	_tex_cache[cell_value] = tex
	return tex


static func display_name(cell_value: int) -> String:
	match cell_value:
		GridState.Cell.CANNON:
			return "Canhão"
		GridState.Cell.TARGET:
			return "Alvo"
		GridState.Cell.FLOOR:
			return "Floor"
		GridState.Cell.GLASS:
			return "Vidro"
		GridState.Cell.STONE:
			return "Pedra"
		GridState.Cell.METAL:
			return "Metal"
		GridState.Cell.STRUCTURE:
			return "Viga"
	return "?"


func setup(p_cell: int) -> void:
	cell = p_cell
	custom_minimum_size = MIN_SIZE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# PASS e não STOP: o arrasto do dedo precisa propagar deste botão até o
	# ToolScroll ancestral. O ScrollContainer só inicia o touch-scroll se
	# receber o press+motion EMULADO do toque (emulate_mouse_from_touch); com
	# STOP, o toque era capturado aqui (foco real e emulado) e a lista não
	# rolava no celular — medido em tests/probes/_probe_sandbox_scroll_zoom.gd. A seleção não
	# muda: o botão continua sendo o controle encontrado sob o ponto (só
	# IGNORE é pulado) e `accept_event()` no press interrompe a propagação
	# quando o clique/toque dispara `chosen`.
	mouse_filter = Control.MOUSE_FILTER_PASS
	_normal_style = StyleBoxFlat.new()
	_normal_style.bg_color = Color(0.09, 0.06, 0.14, 1.0)
	_normal_style.border_color = Color(1, 1, 1, 0.16)
	_normal_style.set_border_width_all(2)
	_normal_style.set_corner_radius_all(8)
	_normal_style.content_margin_left = 8.0
	_normal_style.content_margin_right = 8.0
	_normal_style.content_margin_top = 6.0
	_normal_style.content_margin_bottom = 6.0
	_selected_style = _normal_style.duplicate() as StyleBoxFlat
	_selected_style.border_color = Color(0.13, 0.83, 0.93, 1.0)
	_selected_style.set_border_width_all(3)
	add_theme_stylebox_override("panel", _normal_style)
	gui_input.connect(_on_gui_input)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(52, 52)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.texture = SandboxToolButton.texture_for(cell)
	row.add_child(_icon)
	_name_label = Label.new()
	_name_label.text = SandboxToolButton.display_name(cell)
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_label.add_theme_font_size_override("font_size", 16)
	row.add_child(_name_label)
	tooltip_text = _name_label.text


func set_selected(selected: bool) -> void:
	add_theme_stylebox_override("panel", _selected_style if selected else _normal_style)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# O toque real no Android também gera um MouseButton EMULADO
		# (emulate_mouse_from_touch, device == DEVICE_ID_EMULATION):
		# sem este filtro, um toque emitiria `chosen` duas vezes
		# (som duplo). Só o mouse físico emite por aqui.
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			chosen.emit(cell)
			accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		# O clique físico no desktop também gera um ScreenTouch EMULADO
		# (emulate_touch_from_mouse, device == DEVICE_ID_EMULATION):
		# sem este filtro, um clique abriria dois traços (pintar+apagar).
		# Só o toque real (hardware, device >= 0) pinta por aqui.
		if st.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if st.pressed:
			chosen.emit(cell)
			accept_event()
