extends Control
## Tela Personalizados: lista as fases do Sandbox (Etapa 5, docs/PLAN.md §4).
## Só lê/escreve `CustomLevelStore` — nunca toca em save.json/settings.json.
## Cards simples em VBox (sem dependência do LevelMap procedural).

const GAME_SCRIPT := preload("res://screens/game.gd")

const GAME_SCENE := "res://screens/game.tscn"
const LEVELS_SCENE := "res://screens/levels.tscn"
const EDITOR_SCENE := "res://screens/sandbox_editor.tscn"
const HINT_DURATION := 1.6
const HINT_FADE := 0.4

@onready var subtitle: Label = $Header/Subtitle
@onready var back_button: TextureButton = $Header/Back/Home
@onready var home_button: TextureButton = $Header/HomeBtn
@onready var card_list: VBoxContainer = $ListArea/Scroll/Cards
@onready var new_button: Button = $Footer/NewButton
@onready var import_button: Button = $Footer/ImportButton
@onready var hint: Label = $Hint
@onready var seed_dialog: AcceptDialog = $SeedDialog
@onready var seed_edit: TextEdit = $SeedDialog/VBox/SeedEdit
@onready var seed_copy: Button = $SeedDialog/VBox/CopyButton
@onready var seed_hint: Label = $SeedDialog/VBox/SeedHint
@onready var import_dialog: AcceptDialog = $ImportDialog
@onready var import_edit: TextEdit = $ImportDialog/VBox/ImportEdit
@onready var import_hint: Label = $ImportDialog/VBox/ImportHint
@onready var import_confirm: Button = $ImportDialog/VBox/ImportConfirm

var _hint_timer: float = 0.0
var _levels: Array = []


func _ready() -> void:
	back_button.pressed.connect(_on_back_pressed)
	home_button.pressed.connect(_on_home_pressed)
	new_button.pressed.connect(_on_new_pressed)
	import_button.pressed.connect(_on_import_pressed)
	seed_copy.pressed.connect(_on_seed_copy)
	import_confirm.pressed.connect(_on_import_confirm)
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
	for spec in [["Editar", "_on_edit"], ["Testar", "_on_test"], ["Seed", "_on_seed"], ["X", "_on_delete"]]:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		var cb := Callable(self, spec[1]).bind(lv.id)
		b.pressed.connect(cb)
		row.add_child(b)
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
	SandboxEditorState.editing_id = lv.id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	get_tree().change_scene_to_file(EDITOR_SCENE)


func _on_edit(level_id: String) -> void:
	InterfaceSoundManager.select_sound()
	SandboxEditorState.editing_id = level_id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	get_tree().change_scene_to_file(EDITOR_SCENE)


func _on_test(level_id: String) -> void:
	# Testar da lista abre o editor (mantém o rascunho/grade) e o jogador
	# confirma com o botão TESTAR do editor (fluxo único edição⇄teste).
	InterfaceSoundManager.select_sound()
	SandboxEditorState.editing_id = level_id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	get_tree().change_scene_to_file(EDITOR_SCENE)


func _on_seed(level_id: String) -> void:
	var lv := _find(level_id)
	if lv == null:
		return
	InterfaceSoundManager.select_sound()
	var seed := CustomSeedCodec.encode(lv)
	lv.seed_cache = seed
	CustomLevelStore.save_level(lv)
	seed_edit.text = seed
	seed_hint.text = "%d caracteres · offline, sem servidor" % seed.length()
	seed_dialog.popup_centered()


func _on_seed_copy() -> void:
	DisplayServer.clipboard_set(seed_edit.text)
	seed_hint.text = "Copiada! (%d caracteres)" % seed_edit.text.length()


func _on_import_pressed() -> void:
	InterfaceSoundManager.select_sound()
	import_edit.text = DisplayServer.clipboard_get()
	import_hint.text = "Cole a seed ARC1… e confirme."
	import_dialog.popup_centered()


func _on_import_confirm() -> void:
	var res: Dictionary = CustomSeedCodec.decode(import_edit.text)
	if not bool(res.get("ok", false)):
		InterfaceSoundManager.pluck()
		import_hint.text = String(res.get("error", "seed inválida"))
		return
	var lv: CustomLevel = res["level"]
	lv.name = "Importada %d" % (_levels.size() + 1)
	CustomLevelStore.save_level(lv)
	import_dialog.hide()
	_refresh()
	_show_hint("Fase importada: %s" % lv.name)


func _on_delete(level_id: String) -> void:
	InterfaceSoundManager.pluck()
	CustomLevelStore.delete_level(level_id)
	_refresh()
	_show_hint("Fase excluída")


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
