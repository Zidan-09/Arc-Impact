extends SceneTree
## Probe dos estados da cápsula (WalletControl, contexto reward_only):
## nasce oculta → play_reward_granted mostra e conta até o total →
## complete_reward agenda a saída automática → cancel_reward esconde na
## interrupção → granted 0/never mostra. Menu (reward_only=false) fica
## sempre visível. Roda headless:
##   godot --headless --path . -s res://tests/probes/_probe_wallet_reward.gd
## Saída: "PROBE_WALLET_REWARD: PASS" (exit 0) ou FAIL (exit 1).
## Lê o wallet.json padrão (mesma cautela do _probe_coin_flight: copia o
## save real e restaura ao final).

const WALLET_SCENE := preload("res://components/ui/wallet/WalletControl.tscn")
const CoinWalletScript := preload("res://components/systems/wallet/coin_wallet.gd")

const WALLET_PATH := "user://wallet.json"

var failures := 0
var _files: Dictionary = {}


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var backup := _backup_wallet()

	# --- Contexto REWARD (partida) ---
	var w = WALLET_SCENE.instantiate()
	w.reward_only = true
	w.hide_delay = 0.4
	root.add_child(w)
	await process_frame
	_check(not bool(w.visible), "reward_only: nasce oculta")

	var persisted := CoinWalletScript.balance()
	# granted 0: nada muda, nada aparece.
	w.play_reward_granted(0)
	_check(not bool(w.visible), "granted 0: continua oculta")

	# Concessão: aparece e conta do saldo anterior até o persistido.
	w.play_reward_granted(50)
	_check(bool(w.visible), "play_reward_granted: mostra a cápsula")
	_check(w.modulate.a < 1.0, "entrada com fade em andamento")
	if await _wait_cond(func(): return w.balance_label.text == str(persisted), 2.0):
		_check(true, "contagem termina no saldo persistido")
	else:
		_check(false, "contagem não terminou (texto %s)" % w.balance_label.text)

	# Chegada do voo: sincroniza, pop e agenda a saída automática.
	w.complete_reward()
	_check(bool(w.visible), "complete_reward: ainda visível (hide armado)")
	if await _wait_cond(func(): return not bool(w.visible), 2.0):
		_check(true, "saída automática após hide_delay")
	else:
		_check(false, "não saiu após hide_delay")
	_check(is_equal_approx(w.modulate.a, 1.0), "fade resetado ao sair")

	# Interrupção: aparece e some imediatamente no cancel.
	w.play_reward_granted(30)
	_check(bool(w.visible), "reexibe para testar cancel")
	w.cancel_reward()
	_check(not bool(w.visible), "cancel_reward: esconde na interrupção")
	_check(w.balance_label.text == str(CoinWalletScript.balance()), "cancel sincroniza o label")
	w.queue_free()

	# --- Contexto MENU (home): sempre visível ---
	var menu = WALLET_SCENE.instantiate()
	root.add_child(menu)
	await process_frame
	_check(bool(menu.visible), "menu: sempre visível")
	_check(menu.balance_label.text == str(CoinWalletScript.balance()), "menu: lê saldo no ready")
	menu.queue_free()

	_restore_wallet(backup)
	if failures == 0:
		print("PROBE_WALLET_REWARD: PASS")
	else:
		printerr("PROBE_WALLET_REWARD: FAIL (%d checagens falharam)" % failures)
	quit(failures)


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


func _backup_wallet() -> Dictionary:
	var saved := {}
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = WALLET_PATH + String(suffix)
		if FileAccess.file_exists(path):
			var file := FileAccess.open(path, FileAccess.READ)
			if file != null:
				saved[path] = file.get_as_text()
				file.close()
	return saved


func _restore_wallet(saved: Dictionary) -> void:
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = WALLET_PATH + String(suffix)
		if saved.has(path):
			var file := FileAccess.open(path, FileAccess.WRITE)
			if file != null:
				file.store_string(String(saved[path]))
				file.close()
		elif FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
