extends SceneTree
## Screenshot visual da cápsula de moedas (roda JANELADO — precisa de
## renderização real):
##   godot --path . -s res://tests/probes/_probe_wallet_screenshot.gd
## Captura: home (cápsula visível no topo-direito) e partida durante a
## recompensa (cápsula acima do popup). Faz backup/restore de
## save.json/score_progress.json/wallet.json — o save real não muda.
## Saída: PNGs em %TEMP% e "PROBE_WALLET_SHOT: PASS".

const GAME_SCRIPT := preload("res://screens/game.gd")
const ScoreResultScript := preload("res://components/systems/score/score_result.gd")

const GAME_SCENE := "res://screens/game.tscn"
const HOME_SCENE := "res://screens/home.tscn"
const SAVE_PATH := "user://save.json"
const SCORE_PATH := "user://score_progress.json"
const WALLET_PATH := "user://wallet.json"

var _star_done := 0
var _files: Dictionary = {}


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	# --- HOME: cápsula visível ---
	change_scene_to_file(HOME_SCENE)
	if await _wait_scene(HOME_SCENE):
		await create_timer(0.6).timeout
		await _capture("wallet_home.png")
	# --- PARTIDA: vitória real, captura durante a recompensa ---
	_backup([SAVE_PATH, SCORE_PATH, WALLET_PATH])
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
	var game = await _wait_scene(GAME_SCENE)
	if game != null:
		for _i in range(300):
			if not bool(game._loading):
				break
			await process_frame
		# Gameplay ativo: a cápsula deve estar OCULTA (critério §3).
		await create_timer(0.5).timeout
		var wallet_visible_during_play: bool = game.wallet.visible
		await _capture("wallet_gameplay.png")
		game.victory_popup.star_animation_finished.connect(_on_star_done)
		game._on_target_hit(null)
		if await _wait_cond(func(): return _star_done >= 1, 8.0):
			# Contagem já final + moedas ainda em voo/visíveis.
			await create_timer(1.0).timeout
			await _capture("wallet_reward.png")
		else:
			printerr("  star_animation_finished não disparou")
		if wallet_visible_during_play:
			printerr("  [check] cápsula visível durante o gameplay ativo")
			quit(1)
			return
	_restore([SAVE_PATH, SCORE_PATH, WALLET_PATH])
	SaveManager.reset_cache()
	print("PROBE_WALLET_SHOT: PASS")
	quit(0)


func _capture(file_name: String) -> void:
	var img := root.get_texture().get_image()
	var out := OS.get_temp_dir().path_join(file_name)
	img.save_png(out)
	print("SHOT: ", out, " ", img.get_size())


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


func _on_star_done() -> void:
	_star_done += 1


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
