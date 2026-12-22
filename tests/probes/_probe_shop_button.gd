extends SceneTree
## Sonda visual: compara o retângulo DESENHADO do botão Loja com os
## irmãos Play/Levels na home (roda JANELADO — precisa de renderização real):
##   godot --path . -s res://tests/probes/_probe_shop_button.gd
## Mede: tamanho do Control (caixa do container) vs tamanho realmente
## desenhado da textura (KEEP_ASPECT_CENTERED encaixa preservando proporção).
## Saída: PNG em %TEMP% e "PROBE_SHOP_BUTTON: PASS".

const HOME_SCENE := "res://screens/home.tscn"


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	change_scene_to_file(HOME_SCENE)
	if not await _wait_scene(HOME_SCENE):
		quit(1)
		return
	await create_timer(0.6).timeout

	var menu: Control = current_scene.get_node("Menu/VBox")
	for button in [menu.get_node("Play"), menu.get_node("Levels"), menu.get_node("Shop")]:
		var box: Vector2 = button.size
		for state in ["normal", "pressed"]:
			var tex: Texture2D = button.get("texture_" + state)
			if tex == null:
				continue
			var drawn := _drawn_size(box, tex.get_size())
			print("%-8s [%-7s] caixa=%s textura=%s desenhado=%s (%.0f%% da caixa em largura)" % [
				button.name, state, box, tex.get_size(), drawn,
				100.0 * drawn.x / box.x,
			])

	var img := root.get_texture().get_image()
	var out := OS.get_temp_dir().path_join("shop_button_home.png")
	img.save_png(out)
	print("SHOT: ", out, " ", img.get_size())
	print("PROBE_SHOP_BUTTON: PASS")
	quit(0)


## Encaixa preservando proporção e centraliza (replica STRETCH_KEEP_ASPECT_CENTERED).
func _drawn_size(box: Vector2, tex: Vector2) -> Vector2:
	var scale: float = minf(box.x / tex.x, box.y / tex.y)
	return tex * scale


func _wait_scene(path: String) -> bool:
	for _i in range(300):
		if current_scene != null and String(current_scene.scene_file_path) == path:
			return true
		await process_frame
	printerr("  cena não apareceu: ", path)
	return false
