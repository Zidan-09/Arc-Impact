extends Control
## Tela Personalizados: lista as fases do Sandbox (Etapa 5, docs/PLAN.md §4).
## Só lê/escreve `CustomLevelStore` — nunca toca em save.json/settings.json.
## Cards simples em VBox (sem dependência do LevelMap procedural).

const GAME_SCRIPT := preload("res://screens/game.gd")

const GAME_SCENE := "res://screens/game.tscn"
const LEVELS_SCENE := "res://screens/levels.tscn"
const EDITOR_SCENE := "res://screens/sandbox_editor.tscn"
const DELETE_NORMAL := preload("res://assets/sprite/buttons/custom/inactive_delete.png")
const DELETE_PRESSED := preload("res://assets/sprite/buttons/custom/active_delete.png")
const EDIT_NORMAL := preload("res://assets/sprite/buttons/custom/inactive_big_edit.png")
const EDIT_PRESSED := preload("res://assets/sprite/buttons/custom/active_big_edit.png")
const TEST_NORMAL := preload("res://assets/sprite/buttons/custom/inactive_test.png")
const TEST_PRESSED := preload("res://assets/sprite/buttons/custom/active_test.png")
const SHARE_NORMAL := preload("res://assets/sprite/buttons/custom/inactive_share.png")
const SHARE_PRESSED := preload("res://assets/sprite/buttons/custom/active_share.png")
const HINT_DURATION := 1.6
const HINT_FADE := 0.4

@onready var subtitle: Label = $Header/Subtitle
@onready var back_button: TextureButton = $Header/Back/Home
@onready var home_button: TextureButton = $Header/HomeBtn
@onready var card_list: VBoxContainer = $ListArea/Scroll/Cards
@onready var new_button: TextureButton = $Footer/NewButton
@onready var import_button: TextureButton = $Footer/ImportButton
@onready var hint: Label = $Hint
@onready var seed_edit: LineEdit = $SeedEdit

var _hint_timer: float = 0.0
var _levels: Array = []
var _delete_armed := {}
var _delete_arm_time := {}


func _ready() -> void:
	back_button.pressed.connect(_on_back_pressed)
	home_button.pressed.connect(_on_home_pressed)
	new_button.pressed.connect(_on_new_pressed)
	import_button.pressed.connect(_on_import_pressed)
	seed_edit.text_submitted.connect(_on_import_submitted)
	seed_edit.focus_exited.connect(_on_import_focus_exited)
	seed_edit.editing_toggled.connect(_on_import_editing_toggled)
	seed_edit.gui_input.connect(_on_seed_edit_gui_input)
	_refresh()


func _refresh() -> void:
	_levels = CustomLevelStore.list_levels()
	subtitle.text = "Fases personalizadas: %d" % _levels.size()
	for child in card_list.get_children():
		child.queue_free()
	if _levels.is_empty():
		var empty := Label.new()
		empty.text = "Nenhuma fase ainda — toque em + NOVA."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card_list.add_child(empty)
		return
	for lv in _levels:
		card_list.add_child(_make_card(lv))


func _make_card(lv: CustomLevel) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.05, 0.13, 0.95)
	style.border_color = Color(0.851, 0.275, 0.937, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var title := Label.new()
	title.text = lv.name
	title.add_theme_font_size_override("font_size", 20)
	info.add_child(title)
	var detail := Label.new()
	detail.text = "munição %d · %dx%d" % [lv.ammo, lv.cols, lv.rows]
	detail.add_theme_font_size_override("font_size", 14)
	info.add_child(detail)
	# Edição usa o sprite próprio (inactive/active) com "EDITAR" desenhado,
	# no mesmo estilo do Testar — só nesta tela (game-popup mantém o lápis).
	var edit := TextureButton.new()
	edit.texture_normal = EDIT_NORMAL
	edit.texture_pressed = EDIT_PRESSED
	edit.ignore_texture_size = true
	edit.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	edit.custom_minimum_size = Vector2(96, 44)
	edit.focus_mode = Control.FOCUS_NONE
	edit.tooltip_text = "Editar fase"
	edit.pressed.connect(Callable(self, "_on_edit").bind(lv.id))
	row.add_child(edit)
	# Testar usa o sprite próprio (inactive/active) no mesmo estilo dos demais
	# botões da tela — o texto "TESTAR" já vem desenhado no sprite.
	var test := TextureButton.new()
	test.texture_normal = TEST_NORMAL
	test.texture_pressed = TEST_PRESSED
	test.ignore_texture_size = true
	test.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	test.custom_minimum_size = Vector2(96, 44)
	test.focus_mode = Control.FOCUS_NONE
	test.tooltip_text = "Testar fase"
	test.pressed.connect(Callable(self, "_on_test").bind(lv.id))
	row.add_child(test)
	# Compartilhar usa o sprite próprio (inactive/active) com "COMPARTILHAR"
	# desenhado: copia a seed e abre a Sharesheet nativa (SeedSharer), sem popup.
	var share := TextureButton.new()
	share.texture_normal = SHARE_NORMAL
	share.texture_pressed = SHARE_PRESSED
	share.ignore_texture_size = true
	share.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	share.custom_minimum_size = Vector2(96, 44)
	share.focus_mode = Control.FOCUS_NONE
	share.tooltip_text = "Compartilhar fase"
	share.pressed.connect(Callable(self, "_on_share").bind(lv.id))
	row.add_child(share)
	# Exclusão usa o sprite de lixeira (active/inactive) em vez do "X" texto.
	var del := TextureButton.new()
	del.texture_normal = DELETE_NORMAL
	del.texture_pressed = DELETE_PRESSED
	del.ignore_texture_size = true
	del.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	del.custom_minimum_size = Vector2(44, 44)
	del.focus_mode = Control.FOCUS_NONE
	del.tooltip_text = "Excluir fase"
	del.pressed.connect(Callable(self, "_on_delete").bind(lv.id))
	row.add_child(del)
	return panel


func _find(level_id: String) -> CustomLevel:
	for lv in _levels:
		if (lv as CustomLevel).id == level_id:
			return lv
	return null


func _on_back_pressed() -> void:
	InterfaceSoundManager.pluck()
	get_tree().change_scene_to_file(LEVELS_SCENE)


func _on_home_pressed() -> void:
	InterfaceSoundManager.pluck()
	get_tree().change_scene_to_file("res://screens/home.tscn")


func _on_new_pressed() -> void:
	InterfaceSoundManager.select_sound()
	var count := 1
	var base := "Minha fase"
	var names := {}
	for lv in _levels:
		names[(lv as CustomLevel).name] = true
	while names.has("%s %d" % [base, count]):
		count += 1
	var lv := CustomLevel.create_named("%s %d" % [base, count], 3)
	if not CustomLevelStore.save_level(lv):
		_show_hint("Limite de fases atingido")
		return
	# Fase nova nasce vazia: descarta qualquer rascunho de outra fase, senão
	# o editor restauraria a grade anterior por cima da nova.
	SandboxEditorState.clear_draft()
	SandboxEditorState.editing_id = lv.id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	get_tree().change_scene_to_file(EDITOR_SCENE)


func _on_edit(level_id: String) -> void:
	InterfaceSoundManager.select_sound()
	# Troca de fase: descarta rascunho de outra edição para não vazar a grade.
	if SandboxEditorState.editing_id != level_id:
		SandboxEditorState.clear_draft()
	SandboxEditorState.editing_id = level_id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	get_tree().change_scene_to_file(EDITOR_SCENE)


func _on_test(level_id: String) -> void:
	# Testar direto da lista: valida hard e entra na Game-sandbox sem
	# passar pelo editor (PLAN §4). Grade intacta no store/editor.
	var lv := _find(level_id)
	if lv == null:
		return
	var res: Dictionary = SandboxValidator.validate(lv.to_grid(), lv.ammo)
	if not bool(res.get("ok", false)):
		InterfaceSoundManager.pluck()
		_show_hint(String(res.get("message", "Fase inválida")))
		return
	InterfaceSoundManager.select_sound()
	SandboxEditorState.editing_id = level_id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	SandboxEditorState.set_draft(lv.cells, lv.name, lv.ammo)
	GAME_SCRIPT.sandbox_mode = true
	GAME_SCRIPT.sandbox_def = lv.to_level_definition()
	GAME_SCRIPT.sandbox_name = lv.name
	GAME_SCRIPT.sandbox_return_scene = EDITOR_SCENE
	GAME_SCRIPT.sandbox_editor_id = level_id
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_share(level_id: String) -> void:
	var lv := _find(level_id)
	if lv == null:
		return
	InterfaceSoundManager.select_sound()
	var seed := CustomSeedCodec.encode(lv)
	lv.seed_cache = seed
	CustomLevelStore.save_level(lv)
	# Sem popup: copia a seed e abre direto a Sharesheet nativa do Android.
	_show_hint(SeedSharer.hint_for(SeedSharer.share(seed)))


func _on_import_pressed() -> void:
	InterfaceSoundManager.select_sound()
	# Campo inline no topo (o teclado do Android cobre o rodapé, então o campo
	# precisa ficar na metade de cima da tela para continuar visível).
	# Só preenche com o clipboard se o campo estiver vazio: assim uma tentativa
	# rejeitada preserva o texto digitado para correção.
	if seed_edit.text.is_empty() and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		# Prefill com a seed extraída da área de transferência: se o clipboard
		# tiver a mensagem de desafio inteira, só a linha da seed interessa.
		var clip := DisplayServer.clipboard_get()
		var found := CustomSeedCodec.extract_seed(clip)
		seed_edit.text = found if not found.is_empty() else clip
	seed_edit.visible = true
	seed_edit.grab_focus()		# foco → teclado virtual (virtual_keyboard_show_on_focus)
	seed_edit.edit()			# edit mode → garante o IME no Android
	seed_edit.select_all()		# digitar/colar substitui o pré-preenchimento
	# Garantia explícita da abertura do IME ao tocar em Importar.
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_show(seed_edit.text)


func _on_import_submitted(new_text: String) -> void:
	# Enter no teclado: mesmo mecanismo do popup antigo — aceita a seed pura ou
	# a mensagem de desafio completa (extract_seed localiza o ARC1.…; decode
	# valida checksum/formato; SandboxValidator garante a composição).
	var seed_text := CustomSeedCodec.extract_seed(new_text)
	if seed_text.is_empty():
		seed_text = new_text
	var res: Dictionary = CustomSeedCodec.decode(seed_text)
	if not bool(res.get("ok", false)):
		InterfaceSoundManager.pluck()
		# Rejeição: só o Hint amarelo (padrão da casa). O teclado desce para a
		# mensagem não ficar coberta por ele; o campo fica aberto p/ correção.
		DisplayServer.virtual_keyboard_hide()
		_show_hint(String(res.get("error", "seed inválida")))
		return
	var lv: CustomLevel = res["level"]
	# Seed válida mas composição inválida não entra no store (PLAN §7.4/§13.4).
	var vres: Dictionary = SandboxValidator.validate(lv.to_grid(), lv.ammo)
	if not bool(vres.get("ok", false)):
		InterfaceSoundManager.pluck()
		DisplayServer.virtual_keyboard_hide()
		_show_hint("Seed válida, mas a fase é inválida: %s" % String(vres.get("message", "regras duras")))
		return
	lv.name = "Importada %d" % (_levels.size() + 1)
	if not CustomLevelStore.save_level(lv):
		InterfaceSoundManager.pluck()
		DisplayServer.virtual_keyboard_hide()
		_show_hint("Limite de fases atingido (%d)" % CustomLevel.MAX_LEVELS)
		return
	_close_import_editor(true)
	_refresh()
	if String(res.get("note", "")) == "dims":
		_show_hint("Fase importada: %s (%dx%d)" % [lv.name, lv.cols, lv.rows])
	else:
		_show_hint("Fase importada: %s" % lv.name)


func _on_import_focus_exited() -> void:
	# Toque fora do campo cancela a edição; o texto fica para a próxima tentativa.
	_close_import_editor()


func _on_import_editing_toggled(toggled_on: bool) -> void:
	# ui_cancel (Esc/volta) sai do edit mode → mesmo cancelamento do foco.
	if not toggled_on:
		_close_import_editor()


func _on_seed_edit_gui_input(event: InputEvent) -> void:
	# A seta do teclado nativo esconde o IME sem tirar o foco do campo; como o
	# foco não muda, o LineEdit não reabre sozinho — um toque reabre na hora.
	if event is InputEventMouseButton and event.pressed and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) and DisplayServer.virtual_keyboard_get_height() == 0:
		DisplayServer.virtual_keyboard_show(seed_edit.text)


func _close_import_editor(clear_text: bool = false) -> void:
	# Esconde antes de soltar o foco: assim o focus_exited reentrante cai no
	# guard e não reexecuta. Desfocar/esconder fecha o teclado no Android.
	if not seed_edit.visible:
		return
	seed_edit.visible = false
	seed_edit.unedit()
	seed_edit.release_focus()
	DisplayServer.virtual_keyboard_hide()
	if clear_text:
		seed_edit.text = ""


func _on_delete(level_id: String) -> void:
	# Exclusão com confirmação em 2 toques (PLAN §8): o 1º arma por 4 s,
	# o 2º exclui de verdade. Sem popup novo, sem asset novo.
	var now := Time.get_ticks_msec()
	if bool(_delete_armed.get(level_id, false)) and now - int(_delete_arm_time.get(level_id, 0)) < 4000:
		_delete_armed.erase(level_id)
		_delete_arm_time.erase(level_id)
		InterfaceSoundManager.pluck()
		CustomLevelStore.delete_level(level_id)
		_refresh()
		_show_hint("Fase excluída")
	else:
		_delete_armed[level_id] = true
		_delete_arm_time[level_id] = now
		InterfaceSoundManager.pluck()
		_show_hint("Toque na lixeira de novo para excluir")


func _show_hint(text: String) -> void:
	hint.text = text
	hint.visible = true
	hint.modulate = Color.WHITE
	_hint_timer = HINT_DURATION


func _process(delta: float) -> void:
	if _hint_timer <= 0.0:
		return
	_hint_timer -= delta
	var fade: Color = hint.modulate
	fade.a = clampf(_hint_timer / HINT_FADE, 0.0, 1.0)
	hint.modulate = fade
	if _hint_timer <= 0.0:
		hint.visible = false
