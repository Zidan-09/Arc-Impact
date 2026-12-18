extends SceneTree
## Probe do fluxo de importação de seed inline (custom_levels).
## Cobre: popup antigo removido; campo no topo com foco/edit mode (IME no
## Android); Enter importa via text_submitted; erro só no Hint amarelo; sucesso
## fecha o campo e salva; cancelamento por perda de foco preserva o texto.

const SCENE := "res://screens/custom_levels.tscn"
const HINT_YELLOW := Color(0.961, 0.62, 0.043, 1)

var _failures := 0


func _init() -> void:
	_run()


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("  [import] " + msg)


func _run() -> void:
	await process_frame
	# Snapshot da store: o probe restaura no fim para não alterar dados reais.
	var before := {}
	for lv in CustomLevelStore.list_levels():
		before[(lv as CustomLevel).id] = true
	change_scene_to_file(SCENE)
	var screen = await _wait_scene(SCENE)
	if screen == null:
		printerr("  [import] custom_levels não abriu")
		quit(1)
		return

	# 1) Popup antigo fora; campo inline oculto e configurado p/ IME.
	_check(screen.get_node_or_null("ImportDialog") == null, "ImportDialog ainda existe")
	var seed_edit: LineEdit = screen.get_node_or_null("SeedEdit")
	_check(seed_edit != null, "SeedEdit ausente")
	if seed_edit == null:
		_finish(before)
		return
	_check(not seed_edit.visible, "SeedEdit deveria nascer oculto")
	_check(seed_edit.keep_editing_on_text_submit, "keep_editing_on_text_submit deveria ser true")
	_check(seed_edit.virtual_keyboard_enabled, "virtual_keyboard_enabled deveria ser true")
	_check(seed_edit.virtual_keyboard_show_on_focus, "virtual_keyboard_show_on_focus deveria ser true")
	_check(seed_edit.text_submitted.is_connected(screen._on_import_submitted), "text_submitted sem conexão")
	_check(seed_edit.focus_exited.is_connected(screen._on_import_focus_exited), "focus_exited sem conexão")
	_check(not seed_edit.get_parent().has_node("ImportDialog"), "diálogo ainda na árvore")

	# 2) Tocar em Importar: abre, foca e entra em edit mode (abre o IME).
	screen._on_import_pressed()
	_check(seed_edit.visible, "campo não abriu no Importar")
	_check(seed_edit.has_focus(), "campo sem foco no Importar")
	_check(seed_edit.is_editing(), "campo fora do edit mode no Importar")

	# 3) Enter com lixo: rejeita, só o Hint amarelo, campo aberto p/ correção.
	var hint: Label = screen.get_node("Hint")
	var count_before := CustomLevelStore.list_levels().size()
	var expected_err := String(CustomSeedCodec.decode("lixo").get("error", "seed inválida"))
	seed_edit.text_submitted.emit("lixo")
	_check(hint.visible, "seed inválida sem Hint")
	_check(hint.text == expected_err, "mensagem de erro divergente: " + hint.text)
	_check(hint.get_theme_color("font_color") == HINT_YELLOW, "Hint de erro não é o amarelo padrão")
	_check(seed_edit.visible, "campo fechou no erro (deveria ficar p/ correção)")
	_check(CustomLevelStore.list_levels().size() == count_before, "seed inválida salvou fase")

	# 4) Enter com seed válida: importa, fecha o campo, Hint de sucesso.
	var lv := CustomLevel.create_named("Probe", 4)
	lv.set_cell(2, lv.rows - 2, GridState.Cell.CANNON)
	lv.set_cell(2, lv.rows - 1, GridState.Cell.FLOOR)
	# 2 células livres à frente do canhão (MUZZLE_BLOCKED senão).
	lv.set_cell(20, lv.rows - 3, GridState.Cell.TARGET)
	lv.set_cell(10, lv.rows - 2, GridState.Cell.FLOOR)
	lv.set_cell(12, lv.rows - 2, GridState.Cell.GLASS)
	lv.set_cell(13, lv.rows - 2, GridState.Cell.GLASS)
	lv.set_cell(14, lv.rows - 2, GridState.Cell.STONE)
	lv.set_cell(15, lv.rows - 2, GridState.Cell.METAL)
	var vres: Dictionary = SandboxValidator.validate(lv.to_grid(), lv.ammo)
	if not bool(vres.get("ok", false)):
		printerr("  [import] fase do probe rejeitada: hard=%s soft=%s" % [str(vres.get("hard")), str(vres.get("soft"))])
		_failures += 1
	else:
		var seed := CustomSeedCodec.encode(lv)
		seed_edit.text = seed
		seed_edit.text_submitted.emit(seed)
		_check(not seed_edit.visible, "campo não fechou após sucesso")
		_check(not seed_edit.has_focus(), "campo ainda focado após sucesso")
		_check(seed_edit.text.is_empty(), "texto não limpo após sucesso")
		_check(CustomLevelStore.list_levels().size() == count_before + 1, "seed válida não salvou fase")
		_check(hint.visible and hint.text.begins_with("Fase importada"), "Hint de sucesso ausente: " + hint.text)
		_check(hint.get_theme_color("font_color") == HINT_YELLOW, "Hint de sucesso não é o amarelo padrão")

	# 5) Reabertura preserva a tentativa anterior e seleciona p/ substituir.
	seed_edit.text = "semente"
	screen._on_import_pressed()
	_check(seed_edit.visible, "campo não reabriu")
	_check(seed_edit.text == "semente", "reabertura sobrescreveu o texto")
	_check(seed_edit.has_selection(), "select_all não aplicado na reabertura")
	seed_edit.release_focus()
	_check(not seed_edit.visible, "campo não fechou ao perder o foco")
	_check(seed_edit.text == "semente", "texto perdido no cancelamento")

	_finish(before)


func _finish(before: Dictionary) -> void:
	# Restaura a store ao estado inicial (o probe não pode lixar dados reais).
	for lv in CustomLevelStore.list_levels():
		if not before.has((lv as CustomLevel).id):
			CustomLevelStore.delete_level((lv as CustomLevel).id)
	if _failures == 0:
		print("IMPORT_FLOW_TEST: PASS")
	else:
		printerr("IMPORT_FLOW_TEST: FAIL (%d)" % _failures)
	quit(_failures)


func _wait_scene(path: String) -> Node:
	for _i in 120:
		if current_scene != null and String(current_scene.scene_file_path) == path:
			return current_scene
		await process_frame
	return null
