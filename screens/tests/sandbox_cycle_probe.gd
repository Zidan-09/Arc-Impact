extends SceneTree
## Etapa 7: ciclo edição ⇄ teste preserva o rascunho da grade.

const GameScript := preload("res://screens/game.gd")

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var failures := 0
	# 1) Estado sandbox não vaza para o procedural
	if CustomLevelStore.list_levels().is_empty():
		printerr("  [cycle] sem fases no store")
		quit(1)
		return
	var lv: CustomLevel = CustomLevelStore.list_levels()[0]
	SandboxEditorState.editing_id = lv.id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	SandboxEditorState.clear_draft()
	# 2) Abre o editor e pinta uma célula nova (rascunho)
	change_scene_to_file("res://screens/sandbox_editor.tscn")
	var editor = await _wait_scene("res://screens/sandbox_editor.tscn")
	if editor == null:
		printerr("  [cycle] editor não abriu")
		quit(1)
		return
	editor._grid.set_cell(5, editor._grid.rows - 2, GridState.Cell.STONE)
	editor._lv.cells = editor._grid.cells.duplicate()
	var painted: int = editor._grid.get_cell(5, editor._grid.rows - 2)
	if painted != GridState.Cell.STONE:
		printerr("  [cycle] pintura não aplicou (cell=%d)" % painted)
		failures += 1
	# 3) Teste: captura draft e entrega def à Game
	SandboxEditorState.set_draft(editor._grid.cells, editor._lv.name, editor._lv.ammo)
	var lv_id: String = editor._lv.id
	if not SandboxEditorState.has_draft(lv_id):
		printerr("  [cycle] draft não capturado")
		failures += 1
	# 4) Volta ao editor (como o retorno do teste): restaura o rascunho
	SandboxEditorState.editing_id = lv_id
	SandboxEditorState.return_scene = "res://screens/custom_levels.tscn"
	change_scene_to_file("res://screens/sandbox_editor.tscn")
	var editor2 = await _wait_scene("res://screens/sandbox_editor.tscn")
	if editor2 == null:
		printerr("  [cycle] reabertura do editor falhou")
		failures += 1
	else:
		var restored: int = editor2._grid.get_cell(5, editor2._grid.rows - 2)
		if restored != GridState.Cell.STONE:
			printerr("  [cycle] rascunho perdido no retorno (cell=%d)" % restored)
			failures += 1
		else:
			print("  [cycle] rascunho restaurado")
	# 5) Limpa o estado sandbox (como o retorno da Game faz)
	if not (GameScript.sandbox_mode and GameScript.sandbox_def != null):
		print("  [cycle] estado sandbox limpo/ausente (ok)")
	SandboxEditorState.clear_draft()
	if failures == 0:
		print("SANDBOX_CYCLE_TEST: PASS")
	else:
		printerr("SANDBOX_CYCLE_TEST: FAIL (%d)" % failures)
	quit(failures)

func _wait_scene(path: String) -> Node:
	for _i in 120:
		if current_scene != null and String(current_scene.scene_file_path) == path:
			return current_scene
		await process_frame
	return null
