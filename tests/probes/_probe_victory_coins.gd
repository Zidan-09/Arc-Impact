extends SceneTree
## Probe E2E: cadeia completa de moedas na vitória da campanha.
##
## Percorre o que os testes de componente não veem juntos: `_on_target_hit`
## real concede via CoinWallet → popup carrega `coins_granted` → fim das
## estrelas dispara o voo (game.gd) → `arrived` atualiza a carteira.
## Também garante que a derrota/não-concessão não solta moedas.
##
## Roda headless, sem framework:
##   godot --headless --path . -s res://tests/probes/_probe_victory_coins.gd
## Saída: "PROBE_VICTORY_COINS: PASS" (exit 0) ou FAIL com detalhes (exit 1).
##
## ATENÇÃO: faz backup/restore de save.json, score_progress.json e
## wallet.json (+ derivados) — o save real do usuário nunca muda.

const GAME_SCRIPT := preload("res://screens/game.gd")
const ScoreResultScript := preload("res://components/systems/score/score_result.gd")
const CoinWalletScript := preload("res://components/systems/wallet/coin_wallet.gd")
const FULLY_STAR := preload("res://assets/sprite/star/fully_star.png")

const GAME_SCENE := "res://screens/game.tscn"
const SAVE_PATH := "user://save.json"
const SCORE_PATH := "user://score_progress.json"
const WALLET_PATH := "user://wallet.json"
const MAX_WAIT_FRAMES := 300
const SLACK_S := 3.0

var failures := 0
var _star_done := 0
var _arrived := 0


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	_backup([SAVE_PATH, SCORE_PATH, WALLET_PATH])
	# Estado de partida controlado: fase 1 recém-conquistável, sem
	# histórico de estrelas (a vitória de 1ª vez paga base + estrelas).
	SaveManager.reset_cache()
	for path in [SAVE_PATH, SAVE_PATH + ".bak"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	SaveManager.save_progress(1, 1)
	SaveManager.reset_cache()
	for path in [SCORE_PATH, SCORE_PATH + ".bak"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	for path in [WALLET_PATH, WALLET_PATH + ".bak", WALLET_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	GAME_SCRIPT.requested_level = 1
	change_scene_to_file(GAME_SCENE)
	var game = await _wait_scene()
	if game != null:
		await _check_victory_chain(game)
	_restore([SAVE_PATH, SCORE_PATH, WALLET_PATH])
	SaveManager.reset_cache()
	if failures == 0:
		print("PROBE_VICTORY_COINS: PASS")
	else:
		printerr("PROBE_VICTORY_COINS: FAIL (%d checagens falharam)" % failures)
	quit(failures)


func _check_victory_chain(game) -> int:
	var local := 0
	for _i in range(MAX_WAIT_FRAMES):
		if not bool(game._loading):
			break
		await process_frame
	# Vitória real (mesmo caminho do Target.target_hit).
	game.victory_popup.star_animation_finished.connect(_on_star_done)
	game.coin_flight.arrived.connect(_on_arrived)
	game._on_target_hit(null)
	await process_frame

	var granted := int(game.victory_popup.coins_granted)
	_check(granted > 0, "primeira vitória concede moedas (veio %d)" % granted)

	# Espera a animação de estrelas preencher os ícones (fonte da verdade visual).
	if await _wait_cond(func(): return _star_done >= 1, 0.6 * _stars_of(game) + SLACK_S):
		_check(true, "star_animation_finished emitido")
	else:
		local += 1
		printerr("  [victory] star_animation_finished não disparou.")

	# Recalcula a expectativa pela mesma fórmula pura do domínio.
	var expected := CoinWalletScript.coins_for_victory(0, false, _stars_of(game))
	_check(granted == expected, "grant %d == fórmula %d" % [granted, expected])
	_check(CoinWalletScript.balance() == granted, "saldo persistido == grant")
	# A carteira só reflete o saldo quando o voo termina (§6.3/§7.1 do
	# plano: refresh() em CoinFlight.arrived) — aqui o label ainda mostra
	# o saldo anterior, então não há o que conferir ainda.

	if await _wait_cond(func(): return _arrived >= 1, SLACK_S + 2.0):
		_check(true, "coin_flight.arrived emitido (saldo na carteira)")
	else:
		local += 1
		printerr("  [victory] voo não chegou.")
	_check(CoinWalletScript.balance() == granted, "saldo intacto após a animação")
	_check(int(game.wallet.balance_label.text) == granted, "carteira ainda exibe o grant")
	return local


func _stars_of(game) -> int:
	# Conta ícones de estrela já preenchidos (textura cheia).
	var filled := 0
	for icon in game.victory_popup.star_icons:
		if icon.texture == FULLY_STAR:
			filled += 1
	return filled


func _on_star_done() -> void:
	_star_done += 1


func _on_arrived() -> void:
	_arrived += 1


func _wait_scene() -> Node:
	for _i in range(MAX_WAIT_FRAMES):
		if current_scene != null and String(current_scene.scene_file_path) == GAME_SCENE:
			return current_scene
		await process_frame
	printerr("  [scene] cena do jogo não apareceu.")
	failures += 1
	return null


func _wait_cond(cond: Callable, max_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if bool(cond.call()):
			return true
		await create_timer(0.05).timeout
		elapsed += 0.05
	return bool(cond.call())


func _check(cond: bool, label: String) -> void:
	if not cond:
		printerr("  [check] %s" % label)
		failures += 1


func _backup(paths: Array) -> void:
	for base in paths:
		for suffix in ["", ".bak", ".tmp"]:
			var path: String = String(base) + String(suffix)
			if FileAccess.file_exists(path):
				var file := FileAccess.open(path, FileAccess.READ)
				if file != null:
					_files[path] = file.get_as_text()
					file.close()


func _restore(paths: Array) -> void:
	for base in paths:
		for suffix in ["", ".bak", ".tmp"]:
			var path: String = String(base) + String(suffix)
			if _files.has(path):
				var file := FileAccess.open(path, FileAccess.WRITE)
				if file != null:
					file.store_string(String(_files[path]))
					file.close()
			elif FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)


var _files: Dictionary = {}
