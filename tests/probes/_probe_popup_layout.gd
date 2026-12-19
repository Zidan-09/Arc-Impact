extends SceneTree
## Probe temporário: distribuição interna do popup de vitória (mede
## posição/altura de cada filho do VBox e a folga restante no painel).
## Roda headless:
##   godot --headless --path . -s res://tests/probes/_probe_popup_layout.gd

const POPUP_SCENE := preload("res://components/ui/game-popup/GamePopup.tscn")
const ScoreResultScript := preload("res://components/systems/score/score_result.gd")


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var popup := POPUP_SCENE.instantiate()
	root.add_child(popup)
	await process_frame
	var result = ScoreResultScript.new()
	result.stars = 3
	result.total_score = 900
	result.ammo_left = 2
	popup.show_result(result, {"previous": {"best_score": 950, "best_stars": 3}, "current": {"best_score": 950, "best_stars": 3}})
	for _i in 15:
		await process_frame
	var panel: Control = popup.get_node("Panel")
	var margin: Control = popup.get_node("Panel/Margin")
	var vbox: Control = popup.get_node("Panel/Margin/VBox")
	print("PANEL %.0fx%.0f (offset y %.0f..%.0f)" % [panel.size.x, panel.size.y, panel.offset_top, panel.offset_bottom])
	print("MARGIN rect y=%.1f h=%.1f" % [margin.position.y, margin.size.y])
	print("VBOX   y=%.1f h=%.1f" % [vbox.position.y, vbox.size.y])
	var prev_bottom := -1.0
	for child in vbox.get_children():
		var c := child as Control
		if c == null:
			continue
		var gap := "" if prev_bottom < 0.0 else " (gap %.1f)" % (c.position.y - prev_bottom)
		print("  %-16s y=%6.1f h=%5.1f%s%s" % [c.name, c.position.y, c.size.y, gap, "" if c.visible else "  [oculto]"])
		if c.visible:
			prev_bottom = c.position.y + c.size.y
		if c.name == "StarBlock":
			for sub in c.get_children():
				var s := sub as Control
				print("      %-12s y=%6.1f h=%5.1f%s" % [s.name, s.position.y, s.size.y, "" if s.visible else "  [oculto]"])
	var last: Control = vbox.get_child(vbox.get_child_count() - 1)
	print("fim do último filho: y=%.1f | folga p/ baixo do vbox: %.1f" % [
		last.position.y + last.size.y, vbox.size.y - (last.position.y + last.size.y)])
	quit(0)
