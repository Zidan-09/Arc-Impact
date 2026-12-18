extends Control

signal pause_pressed

@onready var level_label: Label = $Info/Column/Level
@onready var ammo_label: Label = $Info/Column/Ammo
@onready var score_label: Label = $Info/Column/Score
@onready var pause_button: TextureButton = $Pause


func _ready() -> void:
	pause_button.pressed.connect(_on_pause_button_pressed)


func _on_pause_button_pressed() -> void:
	InterfaceSoundManager.pluck()
	pause_pressed.emit()


func set_ammo(total: int, left: int) -> void:
	ammo_label.text = "Munição: %d" % left


func set_score(score: int) -> void:
	if is_instance_valid(score_label):
		score_label.text = "Pontos: %d" % score


func set_level(level_number: int) -> void:
	level_label.text = "Fase: %d" % level_number
	if is_instance_valid(score_label):
		score_label.visible = true


## Título customizado do modo Sandbox. A pontuação permanece visível: o
## teste também contabiliza ricochetes, munição e obstáculos.
func set_custom_title(title: String) -> void:
	var t := title.strip_edges()
	if t.is_empty():
		t = "Personalizada"
	level_label.text = "Fase: %s" % t
	if is_instance_valid(score_label):
		score_label.visible = true
