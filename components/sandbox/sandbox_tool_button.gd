class_name SandboxToolButton extends PanelContainer
## Botão da paleta do editor Sandbox: sprite real do elemento + contorno
## de seleção. Sem deformação (aspecto preservado), área de toque ampla
## (mínimo 64x64), destaque só no selecionado.

signal chosen(cell: int)

const MIN_SIZE := Vector2(180, 68)

var cell: int = GridState.Cell.EMPTY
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
		GridState.Cell.EMPTY:
			return "Borracha"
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
	mouse_filter = Control.MOUSE_FILTER_STOP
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
	if cell == GridState.Cell.EMPTY:
		_draw_eraser_icon()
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


func _draw_eraser_icon() -> void:
	# Borracha não tem sprite no jogo: "X" neon desenhado via Label
	# sobre fundo transparente (sem asset genérico, sem deformação).
	var x := Label.new()
	x.text = "X"
	x.add_theme_font_size_override("font_size", 30)
	x.add_theme_color_override("font_color", Color(1.0, 0.45, 0.55, 1.0))
	x.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	x.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	x.mouse_filter = Control.MOUSE_FILTER_IGNORE
	x.set_anchors_preset(Control.PRESET_FULL_RECT)
	_icon.add_child(x)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			chosen.emit(cell)
			accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			chosen.emit(cell)
			accept_event()
