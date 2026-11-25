extends SceneTree
## Teste do véu de entrada da Game: a cena nasce coberta, a fase é
## montada atrás do véu e a revelação só acontece com tudo pronto.
## Roda headless, sem framework:
##   godot --headless --path . -s res://screens/tests/entry_veil_test.gd
## Saída: "ENTRY_VEIL_TEST: PASS" (exit 0) ou FAIL com detalhes (exit 1).

const GAME_SCENE := preload("res://screens/game.tscn")

const MAX_WAIT_FRAMES := 600

var failures := 0


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var game = GAME_SCENE.instantiate()
	root.add_child(game)
	failures += await _check_entry(game)
	if failures == 0:
		print("ENTRY_VEIL_TEST: PASS")
	else:
		printerr("ENTRY_VEIL_TEST: FAIL (%d checagens falharam)" % failures)
	quit(failures)


func _check_entry(game) -> int:
	var local := 0
	# 1) A cena nasce coberta: véu opaco e visível no _ready.
	var veil: ColorRect = game.get_node("EntryVeil/Veil")
	if not game.get_node("EntryVeil").visible or not veil.visible:
		printerr("  [entry] véu não está visível na entrada.")
		local += 1
	if veil.modulate.a < 0.99:
		printerr("  [entry] véu nasceu translúcido (a=%.2f)." % veil.modulate.a)
		local += 1
	# Estado explícito saiu de IDLE e o jogo ainda não liberou input.
	if int(game.load_state) == int(game.LoadState.IDLE):
		printerr("  [entry] load_state ficou em IDLE.")
		local += 1
	if not bool(game.game_over):
		printerr("  [entry] game_over liberado antes da fase pronta.")
		local += 1
	game.shoot()
	await process_frame
	if not get_nodes_in_group("bullets").is_empty():
		printerr("  [entry] disparo aceito durante a transição.")
		local += 1

	# 2) Durante o carregamento o véu segue cobrindo (sem frames parciais).
	var frames := 0
	var uncovered_early := false
	while (bool(game._loading) or int(game.load_state) != int(game.LoadState.READY)) and frames < MAX_WAIT_FRAMES:
		if int(game.load_state) == int(game.LoadState.READY):
			break
		if not game.get_node("EntryVeil").visible:
			uncovered_early = true
		await process_frame
		frames += 1
	if uncovered_early:
		printerr("  [entry] véu sumiu antes da fase ficar pronta.")
		local += 1
	if bool(game._loading) or int(game.load_state) != int(game.LoadState.READY):
		printerr("  [entry] fase não ficou pronta (loading=%s, state=%d)." % [str(bool(game._loading)), int(game.load_state)])
		return local + 1

	# 3) Ao revelar, o canhão já está na pose definitiva da def.
	var want_pos: Vector2 = game.current_def.cannon_position
	if game.cannon.position.distance_to(want_pos) > 0.01:
		printerr("  [entry] canhão fora da pose definitiva após revelar.")
		local += 1
	if not game.get_node("EntryVeil").visible and veil.modulate.a > 0.01:
		printerr("  [entry] véu residual após revelação (a=%.2f)." % veil.modulate.a)
		local += 1

	# 4) Reload (retry) recobre antes de reconstruir e revela de novo.
	game._on_popup_retry()
	await process_frame
	await process_frame
	if int(game.load_state) == int(game.LoadState.READY):
		printerr("  [retry] reload não saiu de READY (sem recobertura).")
		local += 1
	frames = 0
	while (bool(game._loading) or int(game.load_state) != int(game.LoadState.READY)) and frames < MAX_WAIT_FRAMES:
		await process_frame
		frames += 1
	if bool(game._loading) or int(game.load_state) != int(game.LoadState.READY):
		printerr("  [retry] fase recarregada não ficou pronta.")
		local += 1
	elif game.level_node.get_child_count() == 0:
		printerr("  [retry] fase recarregada veio vazia.")
		local += 1
	return local
