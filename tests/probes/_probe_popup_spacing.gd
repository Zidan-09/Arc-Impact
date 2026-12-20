extends SceneTree
## Probe temporário: espaçamento interno do popup de fim de fase.
##
## Confere que a derrota passou a ter a MESMA distância entre os
## elementos e as bordas que a vitória declara (margem 36/20 + separação
## 12 do VBox), sem tocar na vitória, no pausa nem na largura.
##
## Roda headless, sem framework:
##   godot --headless --path . -s res://tests/probes/_probe_popup_spacing.gd
## Saída: "PROBE_POPUP_SPACING: PASS" (exit 0) ou FAIL (exit 1).

const POPUP_SCENE := preload("res://components/ui/game-popup/GamePopup.tscn")
const ScoreResultScript := preload("res://components/systems/score/score_result.gd")

## Tolerância de layout (arredondamento de fonte/linha).
const EPS := 1.0

var failures := 0


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	var popup := POPUP_SCENE.instantiate()
	root.add_child(popup)
	await process_frame
	await process_frame

	var victory = ScoreResultScript.new()
	victory.stars = 3
	victory.total_score = 900
	victory.ammo_left = 2
	var defeat = ScoreResultScript.new()
	defeat.stars = -1
	defeat.total_score = 120
	defeat.ammo_left = 0

	# 1) Vitória: referência — painel fixo de 520, folga vertical pequena
	#    e uniforme, separação interna de 12.
	popup.show_result(victory, {})
	await process_frame
	await process_frame
	var v := _measure(popup)
	print("VITÓRIA  painel %.0fx%.0f  folga topo=%.1f base=%.1f  gaps=%s" % [
		v.panel_size.x, v.panel_size.y, v.gap_top, v.gap_bottom, str(v.gaps)])
	_check(v.panel_size.x == 520.0 and v.panel_size.y == 520.0, "vitória: painel 520x520 (inalterado)")
	_check(absf(v.gap_top - 28.0) <= EPS and absf(v.gap_bottom - 29.0) <= EPS,
		"vitória: folga topo/base ~28/29 (inalterado)")
	_check(_uniform(v.gaps, 12.0), "vitória: separação interna uniforme (12)")
	_check(absf(v.gap_left - 36.0) <= EPS and absf(v.gap_right - 36.0) <= EPS,
		"vitória: margem lateral 36 (inalterado)")

	# 2) Derrota: mesma margem lateral, folga vertical igual à margem
	#    declarada do popup (20) e separação interna também 12.
	popup.show_defeat_result(defeat)
	await process_frame
	await process_frame
	var d := _measure(popup)
	print("DERROTA  painel %.0fx%.0f  folga topo=%.1f base=%.1f  gaps=%s" % [
		d.panel_size.x, d.panel_size.y, d.gap_top, d.gap_bottom, str(d.gaps)])
	_check(d.panel_size.x == 520.0, "derrota: largura 520 preservada")
	_check(d.panel_size.y < 520.0, "derrota: altura reduzida (não mais 520 de folga)")
	_check(absf(d.gap_top - 20.0) <= EPS and absf(d.gap_bottom - 20.0) <= EPS,
		"derrota: folga topo/base = margem do popup (20/20)")
	_check(d.gap_top <= v.gap_top + EPS and d.gap_bottom <= v.gap_bottom + EPS,
		"derrota: sem folga maior que a da vitória")
	_check(_uniform(d.gaps, 12.0), "derrota: separação interna uniforme (12, sem vão fantasma)")
	_check(absf(d.gap_left - 36.0) <= EPS and absf(d.gap_right - 36.0) <= EPS,
		"derrota: mesma margem lateral da vitória (36)")
	_check(d.panel_size.y >= d.content_height + 40.0 - EPS,
		"derrota: painel abraça o conteúdo + margens (sem espaço morto)")

	# 3) Idem pela rota show_defeat_popup (sem ScoreResult) — mesmo encaixe.
	popup.show_defeat_popup(0, 0)
	await process_frame
	await process_frame
	var d2 := _measure(popup)
	_check(absf(d2.gap_top - d.gap_top) <= EPS and absf(d2.panel_size.y - d.panel_size.y) <= EPS,
		"derrota direta: mesmo encaixe que a rota com ScoreResult")

	# 4) Volta para a vitória e para o pausa: painel restaurado ao da cena.
	popup.show_result(victory, {})
	await process_frame
	var v2 := _measure(popup)
	_check(v2.panel_size.y == 520.0 and absf(v2.gap_top - 28.0) <= EPS,
		"derrota→vitória: painel restaurado a 520")
	popup.show_pause_popup(0, 0)
	await process_frame
	var p := _measure(popup)
	print("PAUSA    painel %.0fx%.0f  folga topo=%.1f base=%.1f  gaps=%s" % [
		p.panel_size.x, p.panel_size.y, p.gap_top, p.gap_bottom, str(p.gaps)])
	_check(p.panel_size.y == 520.0, "pausa: painel 520 (inalterado)")
	_check(absf(p.gap_top - 114.0) <= EPS and absf(p.gap_bottom - 115.0) <= EPS,
		"pausa: folga topo/base ~114/115 (comportamento preservado)")
	_check(popup.get_node("Panel/Margin/VBox/StarBlock").visible,
		"pausa: bloco de estrelas restaurado")

	# 5) Pausa → derrota → vitória de novo (nenhum estado vaza).
	popup.show_defeat_popup(0, 0)
	await process_frame
	var d3 := _measure(popup)
	_check(absf(d3.gap_top - 20.0) <= EPS, "pausa→derrota: encaixe aplicado")
	popup.show_victory(0, 0)
	await process_frame
	var v3 := _measure(popup)
	_check(v3.panel_size.y == 520.0,
		"derrota→vitória (sem estrelas): painel restaurado a 520")
	_check(absf(v3.gap_top - 114.0) <= EPS and absf(v3.gap_bottom - 115.0) <= EPS,
		"derrota→vitória sem estrelas: folga pré-existente preservada (~114/115)")

	if failures == 0:
		print("PROBE_POPUP_SPACING: PASS")
	else:
		printerr("PROBE_POPUP_SPACING: FAIL (%d checagens falharam)" % failures)
	quit(failures)


## Mede painel, folga até as bordas e separações internas (filhos
## visíveis do VBox, na ordem do layout).
func _measure(popup) -> Dictionary:
	var panel: Control = popup.get_node("Panel")
	var margin: Control = popup.get_node("Panel/Margin")
	var vbox: Control = popup.get_node("Panel/Margin/VBox")
	var first_y := INF
	var last_bottom := -INF
	var gaps: Array = []
	var prev_bottom := 0.0
	var first := true
	var content_height := 0.0
	for child in vbox.get_children():
		var c := child as Control
		if c == null or not c.visible:
			continue
		var top: float = vbox.position.y + c.position.y
		var bottom: float = top + c.size.y
		first_y = minf(first_y, top)
		last_bottom = maxf(last_bottom, bottom)
		if first:
			first = false
		else:
			gaps.append(roundf((top - prev_bottom) * 10.0) / 10.0)
		prev_bottom = bottom
	content_height = last_bottom - first_y
	return {
		panel_size = panel.size,
		gap_top = first_y - margin.position.y,
		gap_bottom = panel.size.y - (margin.position.y + last_bottom),
		gap_left = vbox.position.x,
		gap_right = panel.size.x - (vbox.position.x + vbox.size.x),
		gaps = gaps,
		content_height = content_height,
	}


func _uniform(gaps: Array, expected: float) -> bool:
	if gaps.is_empty():
		return false
	for g in gaps:
		if absf(float(g) - expected) > EPS:
			return false
	return true


func _check(cond: bool, label: String) -> void:
	if not cond:
		printerr("  [check] %s" % label)
		failures += 1
