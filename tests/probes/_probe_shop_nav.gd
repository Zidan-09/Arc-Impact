extends SceneTree
## Probe de navegação da loja (docs/PLAN.md §5 / critérios 4–7):
##  home → loja pelo botão (seção padrão Skins) → home;
##  home → pílula → loja na seção Moedas;
##  pílula dentro da loja troca para Moedas SEM trocar de cena;
##  `requested_section` é consumido e zerado a cada abertura.
## Roda headless:
##   godot --headless --path . -s res://tests/probes/_probe_shop_nav.gd
## Saída: "PROBE_SHOP_NAV: PASS" (exit 0) ou FAIL (exit 1).
## Não lê nem escreve saves (navegação pura; os handlers de som são
## no-op seguros sem o autoload — InterfaceSoundManager.pluck()).

const ShopScript := preload("res://screens/shop.gd")

const HOME_PATH := "res://screens/home.tscn"
const SHOP_PATH := "res://screens/shop.tscn"

const SECTION_SKINS := "SKINS DO CANHÃO"
const SECTION_COINS := "MOEDAS"
const HINT_COINS := "Pacotes de moedas disponíveis em breve."

var failures := 0


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	ShopScript.requested_section = ShopScript.Section.SKINS

	# --- Home → Loja pelo botão: seção padrão Skins ---
	change_scene_to_file(HOME_PATH)
	if not await _wait_scene(HOME_PATH):
		_check(false, "abre a home")
		return _finish()
	var home := current_scene
	# BaseButton (não Button): TextureButton é irmão de Button em BaseButton.
	var shop_button: BaseButton = home.get_node("Menu/VBox/Shop")
	_check(shop_button != null, "botão Shop existe no VBox da home")
	shop_button.pressed.emit()
	if not await _wait_scene(SHOP_PATH):
		_check(false, "botão Shop abre a loja")
		return _finish()
	_check(_section_title() == SECTION_SKINS, "abertura normal = Skins (veio %s)" % _section_title())
	_check(ShopScript.requested_section == ShopScript.Section.SKINS,
		"requested_section consumido/zerado após abrir")

	# --- Loja → Home pelo botão VOLTAR ---
	current_scene.get_node("Header/Back/Home").pressed.emit()
	if not await _wait_scene(HOME_PATH):
		_check(false, "VOLTAR leva à home")
		return _finish()

	# --- Home → pílula → loja na seção Moedas ---
	var wallet = current_scene.get_node("Wallet")
	_tap(wallet)
	if not await _wait_scene(SHOP_PATH):
		_check(false, "pílula na home abre a loja")
		return _finish()
	_check(_section_title() == SECTION_COINS, "pílula na home = seção Moedas (veio %s)" % _section_title())
	_check(_empty_hint() == HINT_COINS, "hint da seção Moedas correto (veio %s)" % _empty_hint())
	_check(ShopScript.requested_section == ShopScript.Section.SKINS,
		"requested_section zerado depois da pílula (prova independência)")

	# --- Pílula DENTRO da loja: troca de seção sem trocar de cena ---
	var shop_instance := current_scene
	current_scene.get_node("Tabs/Skins").pressed.emit()
	_check(_section_title() == SECTION_SKINS, "clicar na aba Skins troca a seção")
	_tap(current_scene.get_node("Wallet"))
	await process_frame
	_check(current_scene == shop_instance, "pílula na loja NÃO troca de cena")
	_check(_section_title() == SECTION_COINS, "pílula na loja = seção Moedas (veio %s)" % _section_title())

	# --- Reabrir pelo botão após ter visitado Moedas: volta a Skins ---
	current_scene.get_node("Header/Back/Home").pressed.emit()
	if not await _wait_scene(HOME_PATH):
		_check(false, "VOLTAR leva à home (2)")
		return _finish()
	current_scene.get_node("Menu/VBox/Shop").pressed.emit()
	if not await _wait_scene(SHOP_PATH):
		_check(false, "reabre a loja pelo botão")
		return _finish()
	_check(_section_title() == SECTION_SKINS,
		"reabertura normal = Skins, independente da última seção (veio %s)" % _section_title())

	_finish()


func _section_title() -> String:
	return String(current_scene.get_node("Content/Margin/Body/SectionTitle").text)


func _empty_hint() -> String:
	return String(current_scene.get_node("Content/Margin/Body/EmptyState/EmptyHint").text)


## Simula um toque/click na cápsula: emite o gui_input do Row com um
## botão esquerdo pressionado (mesmo caminho do toque emulado no mobile).
func _tap(wallet: Node) -> void:
	var row: Control = wallet.get_node("Row")
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = row.get_global_rect().get_center()
	row.gui_input.emit(ev)


func _wait_scene(path: String, max_seconds := 3.0) -> bool:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		await create_timer(0.05).timeout
		elapsed += 0.05
	return current_scene != null and current_scene.scene_file_path == path


func _finish() -> void:
	if failures == 0:
		print("PROBE_SHOP_NAV: PASS")
	else:
		printerr("PROBE_SHOP_NAV: FAIL (%d checagens falharam)" % failures)
	quit(failures)


func _check(cond: bool, label: String) -> void:
	if not cond:
		printerr("  [check] %s" % label)
		failures += 1
