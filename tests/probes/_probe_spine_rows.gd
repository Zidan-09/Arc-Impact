extends SceneTree
## Sonda temporária: runs de alpha por linha em spine.png (revela a
## linha-base das lâminas, o topo da placa e os entalhes em V).
## Uso: godot --headless --path . -s res://tests/probes/_probe_spine_rows.gd


func _init() -> void:
	var tex := ResourceLoader.load("res://assets/sprite/spines/spine.png") as Texture2D
	var img := tex.get_image()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	# 1) Runs por linha a cada 4px de 240 a 840.
	for y in range(240, 840, 4):
		var runs := _runs(img, y, w)
		var parts: PackedStringArray = PackedStringArray()
		for r in runs:
			parts.append("%d-%d" % [int(r.x), int(r.y)])
		print("y=%d n=%d : %s" % [y, runs.size(), " ".join(parts)])
	# 2) Topo da placa: primeira linha de baixo para cima com 1 run largo.
	print("--- placa ---")
	for y in range(h - 1, 0, -1):
		var runs := _runs(img, y, w)
		if runs.size() != 1 or (runs[0].y - runs[0].x) < 600:
			print("topo da placa (1o run largo a partir de baixo): y=%d runs=%s" % [
				y, str(runs)])
			break
	# 3) Por coluna: extremos verticais EXATOS do conteúdo (px).
	print("--- colunas exatas ---")
	var out := PackedStringArray()
	for x in range(200, 824, 16):
		var top := -1
		var bot := -1
		for y in h:
			if img.get_pixel(x, y).a > 0.031:
				if top < 0:
					top = y
				bot = y
		out.append("x=%d top=%d bot=%d" % [x, top, bot])
	print("\n".join(out))
	quit(0)


func _runs(img: Image, y: int, w: int) -> Array:
	var runs: Array = []
	var start := -1
	for x in w:
		var on := img.get_pixel(x, y).a > 0.031
		if on and start < 0:
			start = x
		elif not on and start >= 0:
			runs.append(Vector2(start, x - 1))
			start = -1
	if start >= 0:
		runs.append(Vector2(start, w - 1))
	return runs
