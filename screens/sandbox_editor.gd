extends Control
## Editor de fases Sandbox (Etapa 6, docs/PLAN.md §4/§5.2).
## Grade interativa sobre GridState + paleta lateral 200px.
## Sem física, sem Nodes de jogo — só `SandboxGridView` (draw_rect).
## Salva no `CustomLevelStore` (autosave com debounce + botão Salvar);
## Testar valida hard e entrega a def pronta à Game em modo sandbox.

const GAME_SCRIPT := preload("res://screens/game.gd")

const GAME_SCENE := "res://screens/game.tscn"
const EDITOR_SCENE := "res://screens/sandbox_editor.tscn"
const AUTOSAVE_DELAY := 0.6
## Debounce do validate COMPLETO (que roda sample_arcs, ~19ms no desktop e
## bem mais no Android): o sufixo "(N aviso(s))" do status só depende dos
## erros soft e nunca afeta o botão Testar, então não precisa rodar por
## célula — só após a última mudança (mesma filosofia do autosave).
const SOFT_REVALIDATE_DELAY := 0.5

@onready var grid_view: Node2D = $WorldArea/World/GridView
@onready var game_camera: GameCamera = $WorldArea/World/GameCamera
@onready var world_hit_area: Control = $UILayer/WorldHitArea
@onready var name_edit: LineEdit = $UILayer/Header/NameEdit
@onready var status_label: Label = $UILayer/PaletteArea/PaletteMargin/VBox/Status
@onready var test_button: Button = $UILayer/PaletteArea/PaletteMargin/VBox/TestButton
@onready var hint: Label = $UILayer/Hint
@onready var tool_bar: Container = $UILayer/PaletteArea/PaletteMargin/VBox/ToolScroll/Tools
@onready var ammo_bar: Container = $UILayer/PaletteArea/PaletteMargin/VBox/AmmoRow

var _lv: CustomLevel = null
var _grid: GridState = null
var _tool: int = GridState.Cell.FLOOR
var _painting := false
var _paint_erasing := false
var _paint_stroke_sound_played := false
var _panning := false
var _touch_points: Dictionary = {}
var _has_touch_centroid := false
var _last_touch_centroid := Vector2.ZERO
var _last_pinch_distance := 0.0
var _dirty := false
var _save_timer := 0.0
var _soft_timer := 0.0
var _hint_timer := 0.0
var _tool_buttons: Dictionary = {}
var _ammo_buttons: Dictionary = {}


func _ready() -> void:
	_defer_layout()
	_load_level()
	_build_tool_buttons()
	_build_ammo_buttons()
	name_edit.text_changed.connect(_on_name_changed)
	test_button.pressed.connect(_on_test_pressed)
	$UILayer/PaletteArea/PaletteMargin/VBox/SaveButton.pressed.connect(_on_save_pressed)
	$UILayer/PaletteArea/PaletteMargin/VBox/ExportButton.pressed.connect(_on_export_pressed)
	$UILayer/PaletteArea/PaletteMargin/VBox/FillBaseButton.pressed.connect(_on_fill_base)
	$UILayer/Header/Back/Home.pressed.connect(_on_back_pressed)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	_refresh_all()
	call_deferred("_fit_camera_to_world")


func _defer_layout() -> void:
	# Garante que WorldHitArea/PaletteArea tenham tamanho real antes de
	# enquadrar a câmera: sem isso view_rect() volta à viewport cheia e
	# a fase nasce deslocada/escondida atrás da paleta.
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(game_camera):
		game_camera.set_view_area(world_hit_area)
		game_camera.refresh()
		_fit_camera_to_world()


func _load_level() -> void:
	_lv = CustomLevelStore.get_level(SandboxEditorState.editing_id)
	if _lv == null:
		var all := CustomLevelStore.list_levels()
		if all.is_empty():
			_lv = CustomLevel.create_named("Minha fase 1", 3)
			CustomLevelStore.save_level(_lv)
		else:
			_lv = all[0]
		SandboxEditorState.editing_id = _lv.id
	_grid = _lv.to_grid()
	# Rascunho em memória do teste (sem autosave antes do Testar): a grade
	# volta exatamente como estava editada.
	if SandboxEditorState.has_draft(_lv.id):
		var d := SandboxEditorState.draft_cells
		if d.size() == _lv.cols * _lv.rows:
			_grid.cells = d.duplicate()
		_lv.cells = d.duplicate()
		_lv.name = SandboxEditorState.draft_name
		_lv.ammo = SandboxEditorState.draft_ammo
	grid_view.set_grid(_grid)
	name_edit.text = _lv.name
	game_camera.set_view_area(world_hit_area)
	game_camera.set_bounds(_grid.phase_bounds())
	_fit_camera_to_world()


func _fit_camera_to_world() -> void:
	if not is_instance_valid(game_camera) or _grid == null:
		return
	game_camera.set_view_area(world_hit_area)
	game_camera.set_bounds(_grid.phase_bounds())
	# Enquadra a fase INTEIRA na área jogável (viewport menos header e
	# paleta): sem isso reset_view() usa zoom 1.0 e a grade de 1664x1024
	# nasce maior que a área visível — impossível ver/selecionar tudo.
	var want := game_camera.fit_to_bounds()
	game_camera.zoom_to_fit(world_hit_area.get_global_rect().size, want)
	# Recentraliza após o layout real (view_rect muda no 1º frame).
	call_deferred("_recenter_camera")


func _recenter_camera() -> void:
	if is_instance_valid(game_camera):
		game_camera.refresh()


func _build_tool_buttons() -> void:
	var cells: Array = [
		GridState.Cell.CANNON,
		GridState.Cell.TARGET,
		GridState.Cell.FLOOR,
		GridState.Cell.GLASS,
		GridState.Cell.STONE,
		GridState.Cell.METAL,
		GridState.Cell.STRUCTURE,
		# Espinho: 4 ferramentas, uma por orientação (mesma arte girada).
		GridState.Cell.SPIKE_UP,
		GridState.Cell.SPIKE_RIGHT,
		GridState.Cell.SPIKE_DOWN,
		GridState.Cell.SPIKE_LEFT,
	]
	for cell in cells:
		var b := SandboxToolButton.new()
		tool_bar.add_child(b)
		b.setup(int(cell))
		b.chosen.connect(_on_tool_chosen)
		_tool_buttons[int(cell)] = b
	_update_tool_highlight()


func _build_ammo_buttons() -> void:
	for i in range(CustomLevel.MIN_AMMO, CustomLevel.MAX_AMMO + 1):
		var b := Button.new()
		b.text = str(i)
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(44, 36)
		b.pressed.connect(_on_ammo_chosen.bind(i))
		ammo_bar.add_child(b)
		_ammo_buttons[i] = b
	_update_ammo_highlight()


func _on_tool_chosen(cell: int) -> void:
	_tool = cell
	_update_tool_highlight()
	InterfaceSoundManager.pluck()


func _on_ammo_chosen(value: int) -> void:
	_lv.ammo = clampi(value, CustomLevel.MIN_AMMO, CustomLevel.MAX_AMMO)
	_update_ammo_highlight()
	_mark_dirty()
	_revalidate()


func _update_tool_highlight() -> void:
	for cell in _tool_buttons:
		(_tool_buttons[cell] as SandboxToolButton).set_selected(int(cell) == _tool)


func _update_ammo_highlight() -> void:
	for value in _ammo_buttons:
		(_ammo_buttons[value] as Button).button_pressed = (int(value) == _lv.ammo)


func _refresh_all() -> void:
	_update_tool_highlight()
	_update_ammo_highlight()
	grid_view.queue_redraw()
	_revalidate()


## Imediato (a cada célula pintada): só as checagens estruturais baratas —
## ok e mensagem do status/TESTAR saem na hora. NUNCA roda sample_arcs aqui:
## a simulação balística (~19ms no desktop, várias vezes mais no Android)
## rodava dentro do handler de toque a CADA célula e, em arrastos, várias
## vezes por frame (gargalo medido em components/systems/sandbox/tests/sandbox_perf_probe.gd).
func _revalidate() -> void:
	var res := SandboxValidator.validate_hard(_grid)
	_apply_status(res)
	# Avisos soft (conectividade/desafio/balística) exigem o validate()
	# completo: agenda 1 execução por pausa, e só quando o hard passa —
	# o sufixo de avisos só aparece em status "ok" (soft nunca bloqueia).
	if bool(res.get("ok", false)):
		_soft_timer = SOFT_REVALIDATE_DELAY
	else:
		_soft_timer = 0.0


## Debounce do validate completo: mesma saída de antes (status com sufixo
## de avisos), porém 1x por pausa em vez de 1x por célula.
func _revalidate_full() -> void:
	_apply_status(SandboxValidator.validate(_grid, _lv.ammo))


func _apply_status(res: Dictionary) -> void:
	var ok := bool(res.get("ok", false))
	if ok:
		status_label.text = "Pronta para testar"
		status_label.add_theme_color_override("font_color", Color(0.13, 0.83, 0.93))
	else:
		status_label.text = String(res.get("message", "Fase inválida"))
		status_label.add_theme_color_override("font_color", Color(0.96, 0.62, 0.04))
	var soft: Array = res.get("soft", [])
	if ok and not soft.is_empty():
		status_label.text += " (%d aviso(s))" % soft.size()
	test_button.disabled = not ok


func _mark_dirty() -> void:
	_lv.cells = _grid.cells.duplicate()
	_dirty = true
	_save_timer = AUTOSAVE_DELAY


func _process(delta: float) -> void:
	if _dirty:
		_save_timer -= delta
		if _save_timer <= 0.0:
			_flush_save()
	if _soft_timer > 0.0:
		_soft_timer -= delta
		if _soft_timer <= 0.0:
			_revalidate_full()
	if _hint_timer > 0.0:
		_hint_timer -= delta
		var fade: Color = hint.modulate
		fade.a = clampf(_hint_timer / 0.4, 0.0, 1.0)
		hint.modulate = fade
		if _hint_timer <= 0.0:
			hint.visible = false


func _flush_save() -> void:
	if not _dirty or _lv == null:
		return
	_dirty = false
	_lv.touch()
	CustomLevelStore.save_level(_lv)


func _paint_at(screen_pos: Vector2) -> void:
	var cell := _cell_at(screen_pos)
	if cell.x < 0:
		return
	grid_view.set_hover(cell)
	_apply_tool(cell.x, cell.y)


func _cell_at(screen_pos: Vector2) -> Vector2i:
	var world: Vector2 = game_camera.screen_to_world(screen_pos)
	var local: Vector2 = grid_view.to_local(world)
	var col := floori(local.x / GridState.CELL_SIZE)
	var row := floori(local.y / GridState.CELL_SIZE)
	if not _grid.in_bounds(col, row):
		return Vector2i(-1, -1)
	return Vector2i(col, row)


func _begin_stroke_at(screen_pos: Vector2) -> void:
	# O modo do traço é decidido na primeira célula: se ela já tem a
	# ferramenta atual, o traço inteiro apaga; senão, o traço pinta.
	_painting = true
	_paint_stroke_sound_played = false
	_paint_erasing = false
	var cell := _cell_at(screen_pos)
	if cell.x >= 0:
		_paint_erasing = _grid.get_cell(cell.x, cell.y) == _tool
	_paint_at(screen_pos)


func _apply_tool(col: int, row: int) -> void:
	# Alternância pintar/apagar com a mesma ferramenta: o traço decide o modo
	# na primeira célula — célula vazia pinta, célula com a ferramenta atual
	# apaga (arrastar segue apagando as iguais). Células com outro elemento
	# são ignoradas. Exceção: espinho sobre espinho = GIRAR no lugar (as 4
	# ferramentas são orientações da mesma peça), para corrigir a orientação
	# sem apagar e repintar.
	var current := _grid.get_cell(col, row)
	if _paint_erasing:
		if current != _tool:
			return
		_grid.set_cell(col, row, GridState.Cell.EMPTY)
	else:
		if current != GridState.Cell.EMPTY and not (GridState.is_spike(_tool) and GridState.is_spike(current)):
			return
		if _tool == GridState.Cell.CANNON or _tool == GridState.Cell.TARGET:
			# Peças únicas: pintar remove a anterior (reposiciona) — invariante count==1.
			var prev := _grid.find_first(_tool)
			if prev.x >= 0 and (prev.x != col or prev.y != row):
				_grid.set_cell(prev.x, prev.y, GridState.Cell.EMPTY)
		_grid.set_cell(col, row, _tool)
	# Um traço (clique ou arrasto) emite o som uma única vez: repetir o pluck
	# por célula sobrepõe várias instâncias e soa como bug.
	if not _paint_stroke_sound_played:
		InterfaceSoundManager.pluck()
		_paint_stroke_sound_played = true
	_mark_dirty()
	grid_view.queue_redraw()
	_revalidate()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# O toque real no Android também gera um MouseButton EMULADO
		# (emulate_mouse_from_touch, device == DEVICE_ID_EMULATION):
		# processar os dois abriria dois traços por toque (inserir e logo
		# apagar a mesma célula) com som duplo. Só hardware real pinta.
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and _press_in_world(mb.position):
				_panning = false
				_begin_stroke_at(mb.position)
				get_viewport().set_input_as_handled()
			elif not mb.pressed:
				_painting = false
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			# Zoom só com o cursor sobre o MUNDO: a roda sobre a paleta ou o
			# cabeçalho pertence à UI (lista rolável, NameEdit...). Sem este
			# gate, qualquer evento de roda que nenhum Control absorveu (ex.:
			# lista já no limite da rolagem, cabeçalho) caía aqui e ampliava o
			# mapa — mesmo caso do pan/pintura, que já usam _press_in_world.
			if _press_in_world(mb.position):
				game_camera.zoom_step_in()
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if _press_in_world(mb.position):
				game_camera.zoom_step_out()
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed and _press_in_world(mb.position):
				if mb.double_click:
					game_camera.reset_view()
				else:
					_panning = true
					_painting = false
				get_viewport().set_input_as_handled()
			elif not mb.pressed:
				_panning = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		# Arrasto real do dedo chega via ScreenDrag (abaixo): o
		# MouseMotion EMULADO do mesmo arrasto só repetiria o _paint_at
		# na mesma célula (com risco de som/estado duplo).
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if _panning:
			game_camera.pan_by(-mm.relative)
		elif _painting:
			_paint_at(mm.position)
		else:
			_hover_at(mm.position)
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		# Espelho do filtro acima: toques EMULADOS a partir do mouse
		# (emulate_touch_from_mouse, device == DEVICE_ID_EMULATION) são
		# ignorados — o MouseButton físico já abriu o traço.
		if st.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if st.index == 0:
			if st.pressed:
				_touch_points[st.index] = st.position
				if _press_in_world(st.position):
					_begin_stroke_at(st.position)
			else:
				_touch_points.erase(st.index)
				_painting = false
				if _touch_points.size() < 2:
					_has_touch_centroid = false
		else:
			if st.pressed:
				_touch_points[st.index] = st.position
				_painting = false
				_begin_touch_camera()
			else:
				_touch_points.erase(st.index)
				if _touch_points.size() < 2:
					_has_touch_centroid = false
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if _touch_points.has(sd.index) and _touch_points.size() >= 2:
			_touch_points[sd.index] = sd.position
			_update_touch_camera()
		elif sd.index == 0 and _painting:
			_paint_at(sd.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			game_camera.reset_view()


func _hover_at(screen_pos: Vector2) -> void:
	var world: Vector2 = game_camera.screen_to_world(screen_pos)
	var local: Vector2 = grid_view.to_local(world)
	var col := floori(local.x / GridState.CELL_SIZE)
	var row := floori(local.y / GridState.CELL_SIZE)
	if _grid.in_bounds(col, row):
		grid_view.set_hover(Vector2i(col, row))
	else:
		grid_view.set_hover(Vector2i(-1, -1))


func _press_in_world(viewport_pos: Vector2) -> bool:
	var local: Vector2 = world_hit_area.get_global_transform_with_canvas().affine_inverse() * viewport_pos
	return Rect2(Vector2.ZERO, world_hit_area.size).has_point(local)


func _begin_touch_camera() -> void:
	if _touch_points.size() < 2:
		return
	_last_touch_centroid = _touch_centroid()
	_has_touch_centroid = true
	_last_pinch_distance = _touch_span()


func _touch_centroid() -> Vector2:
	var sum := Vector2.ZERO
	for key in _touch_points:
		sum += _touch_points[key] as Vector2
	return sum / float(maxi(_touch_points.size(), 1))


func _update_touch_camera() -> void:
	if _touch_points.size() < 2:
		return
	var centroid := _touch_centroid()
	if _has_touch_centroid:
		game_camera.pan_by(-(centroid - _last_touch_centroid))
	_last_touch_centroid = centroid
	_has_touch_centroid = true
	var span := _touch_span()
	if _last_pinch_distance > 0.0 and span > 0.0:
		game_camera.zoom_by_factor_at_screen_point(span / _last_pinch_distance, centroid)
	_last_pinch_distance = span


func _touch_span() -> float:
	var keys := _touch_points.keys()
	if keys.size() < 2:
		return 0.0
	return (_touch_points[keys[0]] as Vector2).distance_to(_touch_points[keys[1]] as Vector2)


func _on_name_changed(new_text: String) -> void:
	if _lv == null:
		return
	_lv.name = new_text
	_mark_dirty()


func _on_save_pressed() -> void:
	InterfaceSoundManager.select_sound()
	_lv.name = _sanitize_name(name_edit.text)
	name_edit.text = _lv.name
	_flush_save()
	_lv.touch()
	CustomLevelStore.save_level(_lv)
	_show_hint("Fase salva")


func _sanitize_name(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return "Minha fase 1"
	return s.left(CustomLevel.MAX_NAME_LEN)


func _on_fill_base() -> void:
	InterfaceSoundManager.select_sound()
	for col in _grid.cols:
		_grid.set_cell(col, _grid.rows - 1, GridState.Cell.FLOOR)
	_mark_dirty()
	grid_view.queue_redraw()
	_revalidate()
	_show_hint("Base preenchida")


func _on_test_pressed() -> void:
	# Só `ok` e `message` são consumidos aqui (ambos derivam só do hard, e o
	# hard é idêntico ao do validate completo): validate_hard evita ~19ms de
	# sample_arcs no toque, sem nenhuma mudança de comportamento.
	var res: Dictionary = SandboxValidator.validate_hard(_grid)
	if not bool(res.get("ok", false)):
		InterfaceSoundManager.pluck()
		_show_hint(String(res.get("message", "Fase inválida")))
		return
	_flush_save()
	_lv.name = _sanitize_name(name_edit.text)
	_lv.touch()
	CustomLevelStore.save_level(_lv)
	InterfaceSoundManager.select_sound()
	# Captura o rascunho ANTES da troca: no retorno, o editor restaura a
	# grade exatamente como estava (mesmo sem autosave).
	SandboxEditorState.set_draft(_grid.cells, _lv.name, _lv.ammo)
	SandboxEditorState.editing_id = _lv.id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	GAME_SCRIPT.sandbox_mode = true
	GAME_SCRIPT.sandbox_def = _lv.to_level_definition()
	GAME_SCRIPT.sandbox_name = _lv.name
	GAME_SCRIPT.sandbox_return_scene = EDITOR_SCENE
	GAME_SCRIPT.sandbox_editor_id = _lv.id
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_export_pressed() -> void:
	# Compartilhar: grava o estado atual, codifica a seed da fase EXIBIDA e
	# dispara o share nativo (cópia + Sharesheet) sem popup.
	InterfaceSoundManager.select_sound()
	_flush_save()
	_lv.name = _sanitize_name(name_edit.text)
	name_edit.text = _lv.name
	var seed := CustomSeedCodec.encode(_lv)
	_lv.seed_cache = seed
	_lv.touch()
	CustomLevelStore.save_level(_lv)
	_show_hint(SeedSharer.hint_for(SeedSharer.share(seed)))


func _on_back_pressed() -> void:
	InterfaceSoundManager.pluck()
	_flush_save()
	_lv.name = _sanitize_name(name_edit.text)
	_lv.touch()
	CustomLevelStore.save_level(_lv)
	var back := SandboxEditorState.return_scene
	if back.is_empty():
		back = "res://screens/custom_levels.tscn"
	get_tree().change_scene_to_file(back)


func _on_viewport_size_changed() -> void:
	if is_instance_valid(game_camera):
		game_camera.refresh()
		_fit_camera_to_world()


func _show_hint(text: String) -> void:
	hint.text = text
	hint.visible = true
	hint.modulate = Color.WHITE
	_hint_timer = 1.6


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_painting = false
		elif (event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE) and not event.pressed:
			_panning = false
	elif event is InputEventScreenTouch:
		if not event.pressed:
			_touch_points.erase(event.index)
			if _touch_points.size() < 2:
				_has_touch_centroid = false
			if event.index == 0:
				_painting = false
