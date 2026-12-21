extends SceneTree
## Probe: voo de moedas (CoinFlight), gatilhos do popup de vitória e a
## carteira (WalletControl).
##
## Cobre o que os testes de domínio não veem: pool pré-criada e ignorada
## pelo mouse, fila completa até `arrived`, corte por `stop()`, zero
## sprites com granted == 0, `star_animation_finished`/`popup_hidden` do
## popup e a leitura/pop do saldo na carteira.
##
## Roda headless, sem framework:
##   godot --headless --path . -s res://tests/probes/_probe_coin_flight.gd
## Saída: "PROBE_COIN_FLIGHT: PASS" (exit 0) ou FAIL com detalhes (exit 1).
##
## ATENÇÃO: o WalletControl lê o wallet.json padrão em _ready (podendo
## criá-lo por migração) — o save real é copiado no início e restaurado
## ao final, o probe nunca deixa lixo no save do jogador.

const POPUP_SCENE := preload("res://components/ui/game-popup/GamePopup.tscn")
const FLIGHT_SCENE := preload("res://components/ui/wallet/CoinFlight.tscn")
const WALLET_SCENE := preload("res://components/ui/wallet/WalletControl.tscn")
const ScoreResultScript := preload("res://components/systems/score/score_result.gd")
const CoinWalletScript := preload("res://components/systems/wallet/coin_wallet.gd")
const COIN_ICON := preload("res://assets/sprite/coin/coin.png")

const WALLET_PATH := "user://wallet.json"

## Folga máxima de cada espera (s) além do tempo nominal.
const SLACK := 1.5
## Passo de sondagem (s) das esperas condicionais.
const POLL := 0.05

var failures := 0
var _arrived := 0
var _star_anim := 0
var _popup_hidden := 0


func _init() -> void:
	_run()


func _run() -> void:
	var backup := _backup_wallet()
	await process_frame
	await _test_flight_structure()
	await _test_flight_zero_grant()
	await _test_flight_full()
	await _test_flight_stop()
	await _test_popup_signals()
	await _test_wallet()
	_restore_wallet(backup)
	if failures == 0:
		print("PROBE_COIN_FLIGHT: PASS")
	else:
		printerr("PROBE_COIN_FLIGHT: FAIL (%d checagens falharam)" % failures)
	quit(failures)


func _test_flight_structure() -> void:
	var flight = FLIGHT_SCENE.instantiate()
	root.add_child(flight)
	await process_frame
	_check(flight.mouse_filter == Control.MOUSE_FILTER_IGNORE, "raiz ignora mouse")
	var coins := flight.get_children()
	_check(coins.size() == 8, "pool com 8 sprites (tem %d)" % coins.size())
	var hidden := 0
	var ignore := 0
	for coin in coins:
		if not coin.visible:
			hidden += 1
		if coin.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			ignore += 1
	_check(hidden == 8, "pool nasce escondida")
	_check(ignore == 8, "sprites ignoram mouse")


func _test_flight_zero_grant() -> void:
	_arrived = 0
	var flight = FLIGHT_SCENE.instantiate()
	root.add_child(flight)
	await process_frame
	flight.arrived.connect(_on_arrived)
	flight.play(0, Rect2(380, 100, 520, 520), Vector2(640, 40))
	await _wait_seconds(0.6)
	_check(_arrived == 0, "granted 0: sem chegada")
	var visible_count := 0
	for coin in flight.get_children():
		if coin.visible:
			visible_count += 1
	_check(visible_count == 0, "granted 0: pool intocada (visíveis %d)" % visible_count)
	flight.queue_free()


func _test_flight_full() -> void:
	_arrived = 0
	var flight = FLIGHT_SCENE.instantiate()
	root.add_child(flight)
	await process_frame
	flight.arrived.connect(_on_arrived)
	var from := Rect2(380, 100, 520, 520)
	var target := Vector2(640, 40)
	flight.play(50, from, target)
	await process_frame
	var coins := flight.get_children()
	var visible_count := 0
	for coin in coins:
		if coin.visible:
			visible_count += 1
	_check(visible_count >= 6, "granted 50: fila solta (%d moedas)" % visible_count)
	# A primeira moeda nasce dentro da área do popup e sai do lugar.
	var first = coins[0]
	var start_pos: Vector2 = first.position
	_check(from.has_point(first.position + first.size * 0.5), "nasce dentro do painel")
	await _wait_seconds(1.0)
	_check(first.position.distance_to(start_pos) > 10.0, "moeda em movimento")
	if await _wait_cond(func(): return _arrived > 0, 4.0):
		_check(true, "voo completo emite arrived")
	else:
		_check(false, "voo não chegou no tempo esperado")
	await _wait_seconds(0.3)
	var still_visible := 0
	for coin in flight.get_children():
		if coin.visible:
			still_visible += 1
	_check(still_visible == 0, "pool escondida após a chegada")
	flight.queue_free()


func _test_flight_stop() -> void:
	_arrived = 0
	var flight = FLIGHT_SCENE.instantiate()
	root.add_child(flight)
	await process_frame
	flight.arrived.connect(_on_arrived)
	flight.play(50, Rect2(380, 100, 520, 520), Vector2(640, 40))
	await _wait_seconds(0.5)
	flight.stop()
	var visible_count := 0
	for coin in flight.get_children():
		if coin.visible:
			visible_count += 1
	_check(visible_count == 0, "stop: esconde a fila")
	# Se o corte não matasse os tweens, a chegada ocorreria por volta
	# de t=1,9 s — esperamos bem além disso.
	await _wait_seconds(2.5)
	_check(_arrived == 0, "stop: nenhum arrived depois do corte")
	flight.queue_free()


func _test_popup_signals() -> void:
	var popup = POPUP_SCENE.instantiate()
	root.add_child(popup)
	await process_frame
	popup.star_animation_finished.connect(_on_star_anim)
	popup.popup_hidden.connect(_on_popup_hidden)

	# Vitória com granted: valor carregado e sinal ao fim das estrelas.
	var victory = ScoreResultScript.new()
	victory.stars = 3
	victory.total_score = 9000
	victory.ammo_left = 1
	popup.show_result(victory, {}, 30)
	_check(popup.coins_granted == 30, "popup carrega coins_granted")
	if await _wait_cond(func(): return _star_anim >= 1, 0.6 * 3 + SLACK):
		_check(true, "star_animation_finished após as 3 estrelas")
	else:
		_check(false, "star_animation_finished não disparou")
	await _wait_seconds(0.5)
	_check(_star_anim == 1, "sinal emitido exatamente uma vez")

	# Ocultar corta a sequência e emite popup_hidden.
	popup.visible = false
	await _wait_seconds(0.3)
	_check(_popup_hidden == 1, "popup_hidden ao ocultar")

	# Vitória com 0 estrelas (só a base): o sinal ainda dispara.
	var zero_stars = ScoreResultScript.new()
	zero_stars.stars = 0
	zero_stars.total_score = 500
	popup.show_result(zero_stars, {}, 5)
	_check(popup.coins_granted == 5, "granted mantido com 0 estrelas")
	if await _wait_cond(func(): return _star_anim >= 2, 1.0 + SLACK):
		_check(true, "sinal também com 0 estrelas")
	else:
		_check(false, "sinal ausente com 0 estrelas")

	# Derrota: sem sinal e granted zerado.
	var defeat = ScoreResultScript.new()
	defeat.stars = -1
	defeat.total_score = 120
	popup.show_defeat_result(defeat)
	_check(popup.coins_granted == 0, "derrota zera coins_granted")
	await _wait_seconds(1.0)
	_check(_star_anim == 2, "derrota não emite star_animation_finished")
	popup.queue_free()


func _test_wallet() -> void:
	var wallet = WALLET_SCENE.instantiate()
	root.add_child(wallet)
	await process_frame
	_check(wallet.mouse_filter == Control.MOUSE_FILTER_IGNORE, "carteira ignora mouse")
	_check(wallet.get_node("Row/CoinIcon").texture == COIN_ICON, "ícone é o coin.png")
	_check(wallet.balance_label.text == str(CoinWalletScript.balance()), "saldo exibido reflete o CoinWallet")
	# refresh() relê do disco (valor adulterado na tela é corrigido).
	wallet.balance_label.text = "123456"
	wallet.refresh()
	_check(wallet.balance_label.text == str(CoinWalletScript.balance()), "refresh relê o saldo")
	# Pop de recebimento: passa de 1.0 e volta.
	wallet.play_balance_pop()
	_check(wallet.scale.x > 1.0, "pop inicia acima de 1.0")
	if await _wait_cond(func(): return absf(wallet.scale.x - 1.0) < 0.01, 1.0):
		_check(true, "pop retorna a 1.0")
	else:
		_check(false, "pop não voltou a 1.0")
	wallet.queue_free()


func _on_arrived() -> void:
	_arrived += 1


func _on_star_anim() -> void:
	_star_anim += 1


func _on_popup_hidden() -> void:
	_popup_hidden += 1


## Espera a condição ser verdadeira por até `max_seconds`.
func _wait_cond(cond: Callable, max_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if bool(cond.call()):
			return true
		await create_timer(POLL).timeout
		elapsed += POLL
	return bool(cond.call())


func _wait_seconds(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(cond: bool, label: String) -> void:
	if not cond:
		printerr("  [check] %s" % label)
		failures += 1


## Cópia em memória do save real de moedas (nada do que o probe gravar
## sobrevive — ver cabeçalho).
func _backup_wallet() -> Dictionary:
	var saved := {}
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = WALLET_PATH + String(suffix)
		if FileAccess.file_exists(path):
			var file := FileAccess.open(path, FileAccess.READ)
			if file != null:
				saved[suffix] = file.get_as_text()
				file.close()
	return saved


func _restore_wallet(saved: Dictionary) -> void:
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = WALLET_PATH + String(suffix)
		if saved.has(suffix):
			var file := FileAccess.open(path, FileAccess.WRITE)
			if file != null:
				file.store_string(String(saved[suffix]))
				file.close()
		elif FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
