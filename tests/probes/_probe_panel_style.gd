extends SceneTree
## Sonda rápida: BoxContainer aceita theme style "panel"?


func _init() -> void:
	var h := HBoxContainer.new()
	print("HBOX_HAS_PANEL_STYLEBOX: ", h.has_theme_stylebox("panel"))
	var p := PanelContainer.new()
	print("PANELCONTAINER_HAS_PANEL_STYLEBOX: ", p.has_theme_stylebox("panel"))
	quit(0)
