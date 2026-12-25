extends SceneTree
## Probe E2E (docs/PLAN.md §9.1 / Fase 6 — fluxo 4.3):
##
## Ordem dos cenários (todos no mesmo processo, backup/restore no final):
##   1. Semeadura: 1 unidade no inventário (PowerUpStore.add).
##   2. Entra em fase campanha → READY.
##   3. 1ª ativação: flag liga, balas existentes protegidas.
##   4. Disparo novo após ativação: bala também protegida (hook _on_bullet_fired).
##   5. 2ª ativação: bloqueada (anti-duplicação guard 4).
##   6. Retry: estado zera (flag false), inventário idêntico, sem consumo novo.
##   7. Fase personalizada: painel invisível, inventário intacto.
##   8. Restore: saves reais voltam ao estado anterior.
##
## Roda headless:
##   godot --headless --path . -s res://tests/probes/_probe_powerup_flow.gd
## Saída: "PROBE_POWERUP_FLOW: PASS" (exit 0) ou FAIL (exit 1).
## ATENÇÃO: usa protocolo de backup/restore idêntico a
## _probe_victory_coins.gd e _probe_powerup_panel.gd — os saves
## reais do usuário nunca mudam.

const GameScript := preload("res://screens/game.gd")
const PowerUpStoreScript := preload("res://components/systems/powerups/powerup_store.gd")

const GAME_SCENE := "res://screens/game.tscn"

const POWERUP_ID: StringName = &"indestructible"

const SAVE_PATHS: Array = [
	"user://save.json",
	"user://score_progress.json",
	"user://wallet.json",
	"user://powerups.json",
]

## Espera máxima por transição de cena/estado (s) — timer real, não frames.
const SCENE_WAIT_S := 15.0
const READY_WAIT_S := 20.0

var _failures := 0
var _files: Dictionary = {}


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	_backup(SAVE_PATHS)
	_wipe(SAVE_PATHS)

	# --- 1. Semeadura: 1 unidade no inventário ---
	print("=== Cenário 1: Semeadura ===")
	PowerUpStoreScript.add(POWERUP_ID, 1)
	_check(PowerUpStoreScript.count(POWERUP_ID) == 1,
		"semeadura: 1 unidade no inventário")

	# --- 2. Entra em fase campanha ---
	print("=== Cenário 2: Fase campanha ===")
	change_scene_to_file(GAME_SCENE)
	var game := await _wait_scene()
	if game == null:
		return _finish()
	if not await _wait_ready(game):
		_check(false, "fase campanha não chegou a READY")
		return _finish()
	_check(true, "fase READY após carregamento")

	# --- 3. 1ª ativação: flag liga, balas existentes protegidas ---
	print("=== Cenário 3: 1ª ativação ===")
	game.ammo_left = maxi(game.ammo_left, 3)
	game.shoot()
	await process_frame
	var bullets_before := get_nodes_in_group("bullets")
	var first_bullet: Bullet = null
	if not bullets_before.is_empty():
		first_bullet = bullets_before[0] as Bullet

	game.hud.powerup_activated.emit(POWERUP_ID)
	_check(PowerUpStoreScript.count(POWERUP_ID) == 0,
		"1ª ativação consumiu a unidade (veio %d)" % PowerUpStoreScript.count(POWERUP_ID))
	_check(game._powerup_resistance_active,
		"flag de resistência ligada após 1ª ativação")
	if first_bullet != null and is_instance_valid(first_bullet):
		_check(first_bullet.resistance_active,
			"bala EXISTENTE protegida pela 1ª ativação")
	else:
		_check(false, "bala EXISTENTE protegida (nenhuma bala criada)")

	# --- 4. Disparo novo após ativação: bala também protegida ---
	print("=== Cenário 4: Disparo novo protegido ===")
	game.fire_button.reset_cooldown()
	game.shoot()
	await process_frame
	var bullets_after := get_nodes_in_group("bullets")
	_check(bullets_after.size() >= 2, "segundo disparo criou bala (veio %d)" % bullets_after.size())
	if bullets_after.size() >= 2:
		_check((bullets_after.back() as Bullet).resistance_active,
			"disparo NOVO protegido após ativação")

	# --- 5. 2ª ativação: bloqueada (anti-duplicação guard 4) ---
	print("=== Cenário 5: 2ª ativação bloqueada ===")
	game.hud.powerup_activated.emit(POWERUP_ID)
	_check(PowerUpStoreScript.count(POWERUP_ID) == 0,
		"2ª ativação bloqueada (contagem %d)" % PowerUpStoreScript.count(POWERUP_ID))
	_check(game._powerup_resistance_active,
		"2ª ativação: flag permanece ligada (não houve reset)")

	# --- 6. Retry: estado zera, inventário idêntico, sem consumo novo ---
	print("=== Cenário 6: Retry zera estado ===")
	var count_before_retry := PowerUpStoreScript.count(POWERUP_ID)
	var old_id := game.get_instance_id()
	change_scene_to_file(GAME_SCENE)
	var new_game := await _wait_scene_except(old_id)
	if new_game == null:
		_check(false, "retry: nova cena do jogo carregou")
	else:
		if not await _wait_ready(new_game):
			_check(false, "retry: nova fase não chegou a READY")
		var count_after_retry := PowerUpStoreScript.count(POWERUP_ID)
		_check(count_after_retry == count_before_retry,
			"retry: inventário idêntico antes/depois (%d -> %d)" %
				[count_before_retry, count_after_retry])
		_check(not new_game._powerup_resistance_active,
			"retry: flag resetada na nova fase")

	# --- 7. Fase personalizada: painel invisível, inventário intacto ---
	print("=== Cenário 7: Fase personalizada ===")
	var generated: Dictionary = FastLevelGenerator.generate(1, 1)
	var def := generated.get("def") as LevelDefinition
	_check(def != null, "setup: def personalizada gerada")
	if def != null:
		GameScript.sandbox_mode = true
		GameScript.sandbox_def = def
		GameScript.sandbox_name = "probe"
		var prev_id := 0
		if new_game != null and is_instance_valid(new_game):
			prev_id = new_game.get_instance_id()
		change_scene_to_file(GAME_SCENE)
		var sandbox_game := await _wait_scene_except(prev_id)
		if sandbox_game == null:
			_check(false, "personalizada: cena do jogo carregou")
		else:
			if not await _wait_ready(sandbox_game):
				_check(false, "personalizada: fase não chegou a READY")
			_check(not sandbox_game.hud.powerup_panel.visible,
				"personalizada: painel invisível")
			_check(PowerUpStoreScript.count(POWERUP_ID) == 0,
				"personalizada: inventário intacto (contagem %d)" %
					PowerUpStoreScript.count(POWERUP_ID))
		# Limpa estáticos de sessão (nenhum teste seguinte no mesmo
		# processo pode herdar o modo sandbox).
		GameScript.sandbox_mode = false
		GameScript.sandbox_def = null
		GameScript.sandbox_name = ""

	# --- 8. Restore ---
	print("=== Cenário 8: Restore ===")
	_restore(SAVE_PATHS)
	_finish()


## Espera `current_scene` ser a cena do jogo. Usa timer real (create_timer)
## para o teto ser tempo de relógio, não contagem de frames.
func _wait_scene(max_seconds := SCENE_WAIT_S) -> Node:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if current_scene != null and String(current_scene.scene_file_path) == GAME_SCENE:
			return current_scene
		await create_timer(0.05).timeout
		elapsed += 0.05
	if current_scene != null and String(current_scene.scene_file_path) == GAME_SCENE:
		return current_scene
	printerr("  [scene] a cena do jogo não abriu.")
	_failures += 1
	return null


## Como `_wait_scene`, mas ignora a instância antiga (troca de cena para a
## MESMA cena devolve a instância anterior no primeiro frame).
func _wait_scene_except(old_id: int, max_seconds := SCENE_WAIT_S) -> Node:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if current_scene != null \
				and String(current_scene.scene_file_path) == GAME_SCENE \
				and current_scene.get_instance_id() != old_id:
			return current_scene
		await create_timer(0.05).timeout
		elapsed += 0.05
	printerr("  [scene] a nova instância da cena do jogo não apareceu.")
	_failures += 1
	return null


## Espera o jogo terminar o carregamento (READY) com teto de tempo real.
func _wait_ready(game, max_seconds := READY_WAIT_S) -> bool:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if game == null or not is_instance_valid(game):
			return false
		if game.load_state == GameScript.LoadState.READY:
			return true
		await create_timer(0.05).timeout
		elapsed += 0.05
	return game != null and is_instance_valid(game) \
		and game.load_state == GameScript.LoadState.READY


func _check(cond: bool, label: String) -> void:
	if not cond:
		_failures += 1
		printerr("  [FAIL] %s" % label)
	else:
		print("  [ok] %s" % label)


func _backup(paths: Array) -> void:
	for base in paths:
		for suffix in ["", ".bak", ".tmp"]:
			var path: String = String(base) + String(suffix)
			if FileAccess.file_exists(path):
				var file := FileAccess.open(path, FileAccess.READ)
				if file != null:
					_files[path] = file.get_as_text()
					file.close()


func _wipe(paths: Array) -> void:
	for base in paths:
		for suffix in ["", ".bak", ".tmp"]:
			var path: String = String(base) + String(suffix)
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)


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


func _finish() -> void:
	if _failures == 0:
		print("PROBE_POWERUP_FLOW: PASS")
	else:
		printerr("PROBE_POWERUP_FLOW: FAIL (%d checagens falharam)" % _failures)
	quit(_failures)
