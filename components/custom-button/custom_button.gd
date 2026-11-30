extends TextureButton

## Botão "Personalizado": abre a lista de fases do Sandbox.
## Não toca no save — apenas troca de cena; quem lê as fases é a
## própria tela de lista (CustomLevelStore).

const CUSTOM_LIST_SCENE := "res://screens/custom_levels.tscn"


func _ready() -> void:
	pressed.connect(_on_pressed)


func _on_pressed() -> void:
	InterfaceSoundManager.select_sound()
	get_tree().change_scene_to_file(CUSTOM_LIST_SCENE)
