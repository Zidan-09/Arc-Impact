extends Button

const ScoreProgressStoreScript := preload("res://components/systems/score/score_progress_store.gd")

## Botão de reset do progresso — apenas para a etapa de desenvolvimento.
## Sem sprite: um `Button` com texto basta para identificar na home.
## Ao pressionar, regrava o save com a fase 1 (ver `SaveManager.reset_progress`).

func _ready() -> void:
	pressed.connect(_on_pressed)

func _on_pressed() -> void:
	InterfaceSoundManager.pluck()
	SaveManager.reset_progress()
	ScoreProgressStoreScript.reset()
