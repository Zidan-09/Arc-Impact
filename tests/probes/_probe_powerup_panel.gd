extends SceneTree
## Sonda do painel de PowerUps (docs/PLAN.md §9.1 — Fase 4):
##  A. HUD isolado: painel instanciado pelo hud.tscn (Info deslocado
##     para 76..206, painel em (24,20), mouse_filter raiz IGNORE e
##     botões STOP — mira não vaza), montagem a partir do catálogo
##     (1 slot / MAX_VISIBLE 5), expand/collapse com os DOIS
##     gatilhos, estados zerado/usado (usado não emite), disponível
##     emite o id pela cadeia completa slot→painel→HUD;
##  B. game.tscn campanha — fluxo 4.1 parcial: consumo único de 2
##     unidades, bala EXISTENTE e NOVA protegidas, 2ª ativação
##     bloqueada, painel visível;
##  C. fase personalizada: painel invisível e handler não consome.
## Backup/restore de save/score/wallet/powerups (padrão
## _probe_victory_coins) — os saves reais terminam intactos.
##
## Roda headless:
##   godot --headless --path . -s res://tests/probes/_probe_powerup_panel.gd

const GAME_SCRIPT := preload("res://screens/game.gd")
const HUD_SCENE: PackedScene = preload("res://components/ui/hud/hud.tscn")
const PowerUpStoreScript := preload("res://components/systems/powerups/powerup_store.gd")

const GAME_SCENE := "res://screens/game.tscn"
const ID: StringName = &"indestructible"
const SAVE_PATHS: Array = [
	"user://save.json",
	"user://score_progress.json",
	"user://wallet.json",
	"user://powerups.json",
]

var _failures := 0
var _files: Dictionary = {}
var _activated_ids: Array = []


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	_backup(SAVE_PATHS)
	_wipe([PowerUpStoreScript.STORE_PATH])
	await _case_hud_alone()
	await _case_campaign()
	await _case_sandbox()
	_restore(SAVE_PATHS)
	SaveManager.reset_cache()
	if _failures == 0:
		print("POWERUP_PANEL_PROBE: PASS")
	else:
		printerr("POWERUP_PANEL_PROBE: FAIL (%d)" % _failures)
	quit(_failures)


## A. Painel dentro do hud.tscn, sem a cena do jogo.
func _case_hud_alone() -> void:
	var hud := HUD_SCENE.instantiate()
	root.add_child(hud)
	for _i in range(5):
		await process_frame
	var panel = hud.powerup_panel
	_check(panel != null, "hud instancia o painel")
	if panel == null:
		hud.queue_free()
		return
	# Layout do HUD (regressão visual do Info deslocado, §7.1).
	_check(is_equal_approx(panel.offset_left, 24.0)
		and is_equal_approx(panel.offset_top, 20.0),
		"painel em (24, 20) (veio %s)" % str(panel.position))
	var info: Control = hud.get_node("Info")
	_check(is_equal_approx(info.offset_top, 76.0)
		and is_equal_approx(info.offset_bottom, 206.0),
		"Info deslocado para 76..206 (veio %s..%s)" % [
			str(info.offset_top), str(info.offset_bottom)])
	# Mouse: a mira atravessa o vazio e para nos controles.
	_check(panel.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"raiz do painel IGNORE")
	_check(panel.toggle.mouse_filter == Control.MOUSE_FILTER_STOP,
		"toggle STOP")
	_check(panel.collapse_button.mouse_filter == Control.MOUSE_FILTER_STOP,
		"collapse STOP")
	# Catálogo: 1 entrada = 1 slot; MAX_VISIBLE reserva os 5.
	var slots_box: HBoxContainer = panel.slots_box
	_check(slots_box.get_child_count() == 1,
		"1 slot montada (veio %d)" % slots_box.get_child_count())
	_check(PowerUpCatalog.MAX_VISIBLE == 5, "5 slots reservados (MAX_VISIBLE)")
	var slot := slots_box.get_child(0) as Button
	_check(slot != null and slot.mouse_filter == Control.MOUSE_FILTER_STOP,
		"slot STOP")
	_check((panel.get_node("Body") as Control).clip_contents,
		"corpo com clip_contents")
	# Nasce recolhido.
	_check(not panel.expanded, "nasce recolhido")
	var body := panel.get_node("Body") as Control
	_check(is_equal_approx(body.size.x, 0.0),
		"corpo com largura 0 recolhido (veio %s)" % str(body.size.x))
	# Estado zerado: store vazio.
	_check(slot.disabled, "slot zerado desabilitado")
	_check(is_equal_approx(slot.modulate.a, 0.4),
		"slot zerado em 0.4 (veio %s)" % str(slot.modulate.a))
	# Gatilho 1: o Toggle expande (e a seta vira ◀).
	hud.powerup_activated.connect(_on_hud_activated)
	panel.toggle.pressed.emit()
	await create_timer(0.4).timeout
	_check(panel.expanded, "toggle expande")
	_check(body.size.x > 100.0, "corpo abre (largura %s)" % str(body.size.x))
	_check(is_equal_approx(panel.toggle_arrow.rotation_degrees, 180.0),
		"seta vira ◀")
	# Gatilho 2: o Collapse da extremidade recolhe.
	panel.collapse_button.pressed.emit()
	await create_timer(0.4).timeout
	_check(not panel.expanded, "collapse recolhe")
	_check(is_equal_approx(body.size.x, 0.0),
		"corpo fecha (largura %s)" % str(body.size.x))
	_check(is_equal_approx(panel.toggle_arrow.rotation_degrees, 0.0),
		"seta volta a ▶")
	# Reabre e exercita a emissão completa (slot → painel → HUD).
	panel.toggle.pressed.emit()
	await create_timer(0.4).timeout
	_check(PowerUpStoreScript.add(ID, 1), "setup: 1 unidade")
	panel.refresh()
	_check(not slot.disabled, "slot com unidade habilitado")
	slot.pressed.emit()
	_check(_activated_ids.size() == 1 and _activated_ids[0] == ID,
		"slot emite o id via HUD (veio %s)" % str(_activated_ids))
	# Estado usado: não emite e mostra a borda.
	panel.set_activated(ID)
	_check(slot.disabled, "slot usado desabilitado")
	_check((slot.get_node("UsedFrame") as Control).visible,
		"borda de usado visível")
	slot.pressed.emit()
	_check(_activated_ids.size() == 1, "slot usado não emite")
	# Reset de fase volta ao estado inicial.
	panel.reset()
	_check(not slot.disabled, "reset reabilita slot")
	_check(not (slot.get_node("UsedFrame") as Control).visible,
		"reset limpa usado")
	hud.queue_free()


## B. Fluxo 4.1 na partida real (campanha).
func _case_campaign() -> void:
	_wipe([PowerUpStoreScript.STORE_PATH])
	_check(PowerUpStoreScript.add(ID, 2), "setup: 2 unidades no inventário")
	GAME_SCRIPT.requested_level = 1
	change_scene_to_file(GAME_SCENE)
	var game := await _wait_scene(GAME_SCENE)
	if game == null:
		return
	if not await _wait_cond(
			func() -> bool: return game.load_state == GAME_SCRIPT.LoadState.READY,
			20.0):
		printerr("  [check] fase campanha não chegou a READY")
		_failures += 1
		return
	_check(game.hud.powerup_panel.visible, "campanha: painel visível")
	var mount_slot := game.hud.powerup_panel.slots_box.get_child(0) as Button
	_check((mount_slot.get_node("Count") as Label).text == "2",
		"mount relê o inventário (contagem %s)" %
			(mount_slot.get_node("Count") as Label).text)
	# Bala EXISTENTE: dispara ANTES da ativação.
	game.ammo_left = maxi(game.ammo_left, 3)
	game.shoot()
	var before := get_nodes_in_group("bullets")
	_check(not before.is_empty(), "primeiro disparo criou bala")
	var first: Bullet = null
	if not before.is_empty():
		first = before[0] as Bullet
	# Ativação pelo sinal completo (HUD reemite → game.gd valida).
	game.hud.powerup_activated.emit(ID)
	_check(PowerUpStoreScript.count(ID) == 1,
		"ativação consumiu 1 unidade (veio %d)" % PowerUpStoreScript.count(ID))
	_check(game._powerup_resistance_active, "flag de fase ligada")
	if first != null and is_instance_valid(first):
		_check(first.resistance_active, "bala EXISTENTE protegida")
	else:
		_check(false, "bala EXISTENTE protegida (bala não está mais viva)")
	_check(mount_slot.disabled, "slot no estado usado")
	# Anti-duplicação: a 2ª ativação não consome (guarda 4).
	game.hud.powerup_activated.emit(ID)
	_check(PowerUpStoreScript.count(ID) == 1,
		"2ª ativação bloqueada (contagem %d)" % PowerUpStoreScript.count(ID))
	# Bala NOVA herda pelo hook bullet_fired.
	game.fire_button.reset_cooldown()
	game.shoot()
	await process_frame
	var after := get_nodes_in_group("bullets")
	_check(after.size() >= 2, "segundo disparo criou bala (veio %d)" % after.size())
	if after.size() >= 2:
		_check((after.back() as Bullet).resistance_active,
			"disparo NOVO protegido")


## C. Fase personalizada: painel escondido e handler bloqueado (D6).
func _case_sandbox() -> void:
	var generated: Dictionary = FastLevelGenerator.generate(1, 1)
	var def := generated.get("def") as LevelDefinition
	_check(def != null, "setup: def sandbox gerada")
	if def == null:
		return
	GAME_SCRIPT.sandbox_mode = true
	GAME_SCRIPT.sandbox_def = def
	GAME_SCRIPT.sandbox_name = "probe"
	change_scene_to_file(GAME_SCENE)
	var game := await _wait_scene(GAME_SCENE)
	if game == null:
		return
	if not await _wait_cond(
			func() -> bool: return game.load_state == GAME_SCRIPT.LoadState.READY,
			20.0):
		printerr("  [check] fase sandbox não chegou a READY")
		_failures += 1
		return
	_check(not game.hud.powerup_panel.visible, "personalizada: painel invisível")
	var count_before := PowerUpStoreScript.count(ID)
	game.hud.powerup_activated.emit(ID)
	_check(PowerUpStoreScript.count(ID) == count_before,
		"personalizada: handler não consome (contagem %d)" % count_before)
	_check(not game._powerup_resistance_active,
		"personalizada: flag intacta")
	# Limpa os estáticos de sessão (nenhum teste seguinte no mesmo
	# processo pode herdar o modo sandbox).
	GAME_SCRIPT.sandbox_mode = false
	GAME_SCRIPT.sandbox_def = null
	GAME_SCRIPT.sandbox_name = ""


func _on_hud_activated(id: StringName) -> void:
	_activated_ids.append(id)


func _wait_scene(path: String) -> Node:
	for _i in range(300):
		if current_scene != null and String(current_scene.scene_file_path) == path:
			return current_scene
		await process_frame
	printerr("  cena não apareceu: ", path)
	return null


func _wait_cond(cond: Callable, max_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if bool(cond.call()):
			return true
		await create_timer(0.05).timeout
		elapsed += 0.05
	return bool(cond.call())


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [ok] " + msg)
	else:
		_failures += 1
		printerr("  [FAIL] " + msg)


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
