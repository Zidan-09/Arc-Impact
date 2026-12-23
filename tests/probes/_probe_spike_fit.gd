extends SceneTree
## Sonda temporária: valida os polígonos de colisão do spikeObstacle.tscn
## contra a arte de spine.png. Rasteriza a célula 64x64 e compara a
## máscara dos 5 triângulos com a máscara de alpha da textura (IoU),
## com e sem a placa de base (que é propositalmente não-colidente).
## Uso: godot --headless --path . -s res://tests/probes/_probe_spike_fit.gd

# Topo da placa (medido em spine.png): a faixa sólida inferior começa em y=687.
const PLATE_TOP_TEX := 687.0
const TEX_HALF := 512.0


func _init() -> void:
	var scene := load("res://components/gameplay/obstacles/spike/spikeObstacle.tscn") as PackedScene
	if scene == null:
		printerr("SPIKE_FIT: falha ao carregar spikeObstacle.tscn")
		quit(1)
		return
	var root := scene.instantiate() as Node2D
	if root == null:
		printerr("SPIKE_FIT: instantiate falhou")
		quit(1)
		return
	var hit_box := root.get_node("HitBox") as Area2D
	if hit_box == null:
		printerr("SPIKE_FIT: HitBox ausente")
		quit(1)
		return
	var polys: Array[PackedVector2Array] = []
	for child in hit_box.get_children():
		if child is CollisionPolygon2D:
			polys.append((child as CollisionPolygon2D).polygon)
	polys.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return a[0].x < b[0].x)
	print("SPIKE_FIT: %d poligonos" % polys.size())
	for i in polys.size():
		print("  T%d: %s" % [i + 1, str(polys[i])])

	var sprite := root.get_node("Sprite") as Sprite2D
	var tex_size := sprite.texture.get_size()
	print("sprite position=%s textura=%s" % [str(sprite.position), str(tex_size)])

	var img := sprite.texture.get_image()
	img.convert(Image.FORMAT_RGBA8)

	# Node-local -> textura: Sprite2D centrado em (512,512) da textura +
	# `position`. O node raiz aplica a escala DEPOIS, então em node-local
	# 1 unidade == 1 px de textura (escala só encolhe o conjunto inteiro).
	var origin := Vector2(TEX_HALF, TEX_HALF) - sprite.position
	var plate_top_local := PLATE_TOP_TEX - origin.y
	print("origin(textura)=%s placa_topo_node_local=%.2f" % [str(origin), plate_top_local])

	print("IoU incluindo placa: %.4f" % _iou(img, origin, polys, plate_top_local, false))
	print("IoU so acima da placa: %.4f" % _iou(img, origin, polys, plate_top_local, true))

	_check(img, origin, polys, Vector2(0, 6), true, true, "centro T3")
	_check(img, origin, polys, Vector2(0, 140), true, true, "T3 junto a placa")
	_check(img, origin, polys, Vector2(-31, 145), true, true, "canto inf. esq")
	_check(img, origin, polys, Vector2(31, 145), true, true, "canto inf. dir")
	_check(img, origin, polys, Vector2(0, -270), true, true, "apice T3")
	_check(img, origin, polys, Vector2(-161, -60), false, false, "entalhe T1/T2")
	_check(img, origin, polys, Vector2(-161, -200), false, false, "entalhe alto")
	_check(img, origin, polys, Vector2(0, 200), false, true, "placa (nao letal)")
	_check(img, origin, polys, Vector2(-31, 200), false, true, "placa canto esq")
	root.free()
	quit(0)


func _node_to_tex(p: Vector2, origin: Vector2) -> Vector2:
	return origin + p


func _inside(polys: Array[PackedVector2Array], p: Vector2) -> bool:
	for poly in polys:
		if _point_in_poly(poly, p):
			return true
	return false


func _point_in_poly(poly: PackedVector2Array, p: Vector2) -> bool:
	var inside := false
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		if (a.y > p.y) != (b.y > p.y):
			var x := (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x
			if p.x < x:
				inside = not inside
	return inside


func _alpha(img: Image, tex: Vector2) -> float:
	var x := int(round(tex.x))
	var y := int(round(tex.y))
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return 0.0
	return img.get_pixel(x, y).a


## IoU pixel a pixel sobre o bbox do conteúdo: para cada px da textura,
## arte = alpha > 0.5; colisão = o ponto node-local (u-origin.x,
## v-origin.y) está dentro de algum triângulo. `skip_plate` ignora a
## faixa da placa, sólida na arte mas fora da colisão por requisito.
func _iou(
	img: Image, origin: Vector2,
	polys: Array[PackedVector2Array], plate_top: float, skip_plate: bool
) -> float:
	var inter := 0
	var union := 0
	for v in range(250, 820):
		for u in range(204, 820):
			var local := Vector2(u - origin.x, v - origin.y)
			if skip_plate and local.y >= plate_top:
				continue
			var art := img.get_pixel(u, v).a > 0.5
			var col := _inside(polys, local)
			if art or col:
				union += 1
			if art and col:
				inter += 1
	if union == 0:
		return 0.0
	return float(inter) / float(union)


func _check(
	img: Image, origin: Vector2,
	polys: Array[PackedVector2Array], local: Vector2,
	want_col: bool, want_art_solid: bool, label: String
) -> void:
	var art := _alpha(img, _node_to_tex(local, origin))
	var col := _inside(polys, local)
	var art_solid := art > 0.5
	var ok := (col == want_col) and (art_solid == want_art_solid)
	print("%s %s: local=%s alpha=%.2f colisao=%s (esperado col=%s arte=%s)" % [
		"OK  " if ok else "FALHA", label, str(local), art, str(col),
		str(want_col), str(want_art_solid)])
