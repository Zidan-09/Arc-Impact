extends Area2D

func _ready() -> void:
	body_entered.connect(_on_bullet_return_detector_body_entered)

func _on_bullet_return_detector_body_entered(body: Node2D) -> void:
	if not body.has_method("del_bullet"):
		return
	# Limpeza, não destruição de gameplay: `lethal = false` (D2) remove a
	# bala mesmo com o PowerUp Resistência ativo — senão ela ficaria
	# presa no cano e a derrota (que espera o grupo `bullets` esvaziar)
	# nunca chegaria.
	body.del_bullet(false, Vector2.INF, false)
