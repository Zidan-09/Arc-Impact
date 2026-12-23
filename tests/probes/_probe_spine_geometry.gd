extends SceneTree
## Sonda temporária: geometria EXATA de assets/sprite/spines/spine.png
## (bbox do alpha + mapa de cobertura) para calibrar os polígonos de
## colisão do Espinho.
## Uso: godot --headless --path . -s res://tests/probes/_probe_spine_geometry.gd


func _init() -> void:
	var tex := ResourceLoader.load("res://assets/sprite/spines/spine.png") as Texture2D
	if tex == null:
		printerr("SPIKE_GEOM: falha ao carregar spine.png")
		quit(1)
		return
	var img := tex.get_image()
	img.convert(Image.FORMAT_RGBA8)
	print("px(512,512)=%s px(10,10)=%s px(513,700)=%s" % [
		str(img.get_pixel(512, 512)), str(img.get_pixel(10, 10)), str(img.get_pixel(513, 700))])
	var w := img.get_width()
	var h := img.get_height()
	print("size=%dx%d" % [w, h])
	var minx := w
	var maxx := -1
	var miny := h
	var maxy := -1
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a > 0.031:
				if x < minx:
					minx = x
				if x > maxx:
					maxx = x
				if y < miny:
					miny = y
				if y > maxy:
					maxy = y
	print("alpha bbox x=%d..%d (w=%d) y=%d..%d (h=%d)" % [minx, maxx, maxx - minx + 1, miny, maxy, maxy - miny + 1])
	# Linhas com a maior largura (base da placa).
	var widest := 0
	var widest_y := -1
	for y in h:
		var a := _row_span(img, y)
		if a.x >= 0 and (a.y - a.x) > widest:
			widest = a.y - a.x
			widest_y = y
	print("linha mais larga: y=%d span=%d" % [widest_y, widest])
	# Onde a largura salta (topo da placa): imprime span por linha a cada 4px.
	var prev := -1
	for y in range(miny, maxy + 1, 4):
		var a := _row_span(img, y)
		var span := 0 if a.x < 0 else a.y - a.x
		if prev >= 0 and absi(span - prev) > 40:
			print("  salto em y=%d: %d -> %d (x %d..%d)" % [y, prev, span, a.x, a.y])
		prev = span
	# Mapa de cobertura 64x64 (cada bloco = 16px), '#' = >=50% coberto.
	print("--- mapa 64x64 (alpha >= 8) ---")
	for by in 64:
		var line := ""
		for bx in 64:
			var hits := 0
			for dy in 16:
				for dx in 16:
					var px := bx * 16 + dx
					var py := by * 16 + dy
					if px < w and py < h and img.get_pixel(px, py).a > 0.031:
						hits += 1
			line += "#" if hits >= 128 else "."
		print(line)
	# Extremos por coluna nas 64 faixas verticais: topo e base do conteúdo.
	print("--- por coluna (bx -> topy, boty) ---")
	var cols := ""
	for bx in 64:
		var top := -1
		var bot := -1
		for py in h:
			for dx in 16:
				var px := bx * 16 + dx
				if px < w and img.get_pixel(px, py).a > 0.031:
					if top < 0:
						top = py
					bot = py
					break
		cols += "%d:%s/%s " % [bx, str(top), str(bot)]
	print(cols)
	quit(0)


func _row_span(img: Image, y: int) -> Vector2i:
	var minx := -1
	var maxx := -1
	for x in img.get_width():
		if img.get_pixel(x, y).a > 0.031:
			if minx < 0:
				minx = x
			maxx = x
	return Vector2i(minx, maxx)
