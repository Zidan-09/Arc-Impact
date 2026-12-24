extends SceneTree
## Probe da loja (docs/PLAN.md §9.1 / Fase 5):
##  POWER-UPS mostra o card do catálogo (não o estado vazio "EM BREVE");
##  saldo < 50 deixa o COMPRAR desabilitado e recusa a compra (com hint);
##  saldo >= 50 compra: debita exatamente 50, soma 1 no inventário e
##  atualiza card + pílula, tudo persistido em wallet.json/powerups.json.
##
## Roda headless, sem framework:
##   godot --headless --path . -s res://tests/probes/_probe_shop_powerup.gd
## Saída: "PROBE_SHOP_POWERUP: PASS" (exit 0) ou FAIL com detalhes (exit 1).
##
## ATENÇÃO: faz backup/restore de wallet.json, powerups.json e
## score_progress.json (a migração da carteira lê o histórico de estrelas)
## — os saves reais do usuário nunca mudam.

const ShopScript := preload("res://screens/shop.gd")

const SHOP_PATH := "res://screens/shop.tscn"
const WALLET_PATH := "user://wallet.json"
const STORE_PATH := "user://powerups.json"
const SCORE_PATH := "user://score_progress.json"

const SECTION_POWERUPS := "POWER-UPS"
const PRICE := 50
const POWERUP_ID: StringName = &"indestructible"

## Espera máxima do fade do hint (HINT_DURATION 1.6 + HINT_FADE 0.4 + folga).
const HINT_WAIT_S := 3.0

var failures := 0
var _files: Dictionary = {}


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	_backup([WALLET_PATH, STORE_PATH, SCORE_PATH])
	# Estado controlado: carteira com 49 moedas (1 abaixo do preço) e
	# inventário vazio — o bloqueio vem do saldo, não de dados sujos.
	_wipe([WALLET_PATH, STORE_PATH])
	CoinWallet.credit(49)
	_check(CoinWallet.balance() == 49, "carteira semeada com 49 (veio %d)" % CoinWallet.balance())
	_check(PowerUpStore.count(POWERUP_ID) == 0, "inventário vazio antes do teste")

	ShopScript.requested_section = ShopScript.Section.POWER_UPS
	change_scene_to_file(SHOP_PATH)
	var shop := await _wait_scene()
	if shop == null:
		_restore([WALLET_PATH, STORE_PATH, SCORE_PATH])
		return _finish()

	# --- Seção POWER-UPS: card no lugar do estado vazio ---
	_check(_section_title() == SECTION_POWERUPS,
		"aba POWER-UPS ativa (veio %s)" % _section_title())
	_check(not _empty_state().visible,
		"estado vazio 'EM BREVE' escondido na aba POWER-UPS")
	_check(_powerup_list().visible, "lista de cards visível na aba POWER-UPS")

	var card := _card()
	_check(card != null, "1 card do catálogo montado na lista")
	if card != null:
		_check(card.title.text == PowerUpCatalog.display_name(POWERUP_ID),
			"título do card = catálogo (veio %s)" % card.title.text)
		_check(card.price.text == str(PRICE),
			"preço do card = 50 (veio %s)" % card.price.text)
		_check(card.count.text == "Disponível: 0",
			"contagem inicial zerada (veio %s)" % card.count.text)

	# --- Saldo baixo (49 < 50): bloqueado com feedback ---
	_check(card != null and card.buy_button.disabled,
		"COMPRAR desabilitado com saldo 49")
	if card != null:
		# Compra tentada mesmo assim (corrida de saldo): transação recusada
		# e o hint transitório aparece — nada muda em disco.
		card.buy_pressed.emit(POWERUP_ID)
		_check(CoinWallet.balance() == 49,
			"compra recusada não debita (saldo %d)" % CoinWallet.balance())
		_check(PowerUpStore.count(POWERUP_ID) == 0,
			"compra recusada não credit item")
		_check(card.hint.modulate.a > 0.0,
			"hint 'Moedas insuficientes' exibido na recusa (a=%.2f)" % card.hint.modulate.a)
		# Espera o hint sumir de verdade (fade validado) antes da compra
		# seguinte — senão o aviso da recusa ainda estaria na tela.
		if not await _wait_cond(func() -> bool: return card.hint.modulate.a <= 0.01, HINT_WAIT_S):
			_check(false, "hint da recusa faz o fade sozinho")

	# --- Saldo suficiente (49 + 51 = 100) ---
	CoinWallet.credit(51)
	_check(CoinWallet.balance() == 100, "carteira com 100 após credit (veio %d)" % CoinWallet.balance())
	# Reabrir a seção é o caminho de refresh da UI (mesmo que o jogador
	# sair e voltar da aba): o card religa o COMPRAR.
	shop._select_section(ShopScript.Section.POWER_UPS)
	if card != null:
		_check(not card.buy_button.disabled, "COMPRAR habilitado com saldo 100")

	# --- Compra de verdade ---
	if card != null:
		card.buy_pressed.emit(POWERUP_ID)
	_check(CoinWallet.balance() == 50,
		"compra debita exatamente 50 (saldo %d)" % CoinWallet.balance())
	_check(PowerUpStore.count(POWERUP_ID) == 1,
		"compra soma 1 unidade (veio %d)" % PowerUpStore.count(POWERUP_ID))
	if card != null:
		_check(card.count.text == "Disponível: 1",
			"card atualiza a contagem (veio %s)" % card.count.text)
		_check(not card.buy_button.disabled,
			"COMPRAR segue habilitado com 50 restantes (>= preço)")
		_check(card.hint.modulate.a == 0.0,
			"hint não aparece em compra bem-sucedida (a=%.2f)" % card.hint.modulate.a)
	_check(String(_pill_balance()) == "50",
		"pílula da loja mostra o novo saldo (veio %s)" % _pill_balance())

	# --- Persistência: os dois arquivos batem com o estado em memória ---
	_check(_json_int(WALLET_PATH, "coins") == 50,
		"wallet.json persiste 50 (veio %d)" % _json_int(WALLET_PATH, "coins"))
	_check(_json_count(STORE_PATH, POWERUP_ID) == 1,
		"powerups.json persiste 1 unidade (veio %d)" % _json_count(STORE_PATH, POWERUP_ID))

	_restore([WALLET_PATH, STORE_PATH, SCORE_PATH])
	_finish()


func _section_title() -> String:
	return String(current_scene.get_node("Content/Margin/Body/SectionTitle").text)


func _empty_state() -> Node:
	return current_scene.get_node("Content/Margin/Body/EmptyState")


func _powerup_list() -> Node:
	return current_scene.get_node("Content/Margin/Body/PowerUpList")


func _pill_balance() -> String:
	return String(current_scene.get_node("Wallet/Row/Balance").text)


## Primeiro card da lista (o catálogo tem 1 item; null se ausente).
func _card() -> PowerUpCard:
	var list := _powerup_list()
	for child in list.get_children():
		if child is PowerUpCard:
			return child
	return null


## Lê um campo inteiro do JSON em disco (fallback 0).
func _json_int(path: String, key: String) -> int:
	var parsed = _json(path)
	if parsed is Dictionary:
		return int((parsed as Dictionary).get(key, 0))
	return 0


## Lê `powerups.json[key]` (fallback 0).
func _json_count(path: String, id: StringName) -> int:
	var parsed = _json(path)
	if parsed is Dictionary:
		var all: Variant = (parsed as Dictionary).get("powerups", {})
		if all is Dictionary:
			return int((all as Dictionary).get(id, 0))
	return 0


func _json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var text := file.get_as_text()
	file.close()
	return JSON.parse_string(text)


func _wait_cond(cond: Callable, max_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if bool(cond.call()):
			return true
		await create_timer(0.05).timeout
		elapsed += 0.05
	return bool(cond.call())


func _wait_scene(max_seconds := 3.0) -> Node:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if current_scene != null and current_scene.scene_file_path == SHOP_PATH:
			return current_scene
		await create_timer(0.05).timeout
		elapsed += 0.05
	if current_scene != null and current_scene.scene_file_path == SHOP_PATH:
		return current_scene
	printerr("  [scene] a loja não abriu.")
	failures += 1
	return null


func _check(cond: bool, label: String) -> void:
	if not cond:
		printerr("  [check] %s" % label)
		failures += 1


func _finish() -> void:
	if failures == 0:
		print("PROBE_SHOP_POWERUP: PASS")
	else:
		printerr("PROBE_SHOP_POWERUP: FAIL (%d checagens falharam)" % failures)
	quit(failures)


func _wipe(paths: Array) -> void:
	for base in paths:
		for suffix in ["", ".bak", ".tmp"]:
			var path: String = String(base) + String(suffix)
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)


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
