extends Control

signal pause_pressed
## PowerUp tocado no painel do HUD. O HUD só ENCAMINHA o id — validação,
## consumo e aplicação são de game.gd, dono do estado da fase
## (docs/PLAN.md D7: painel emite, HUD reemite, game.gd valida).
signal powerup_activated(id: StringName)

@onready var level_label: Label = $Info/Column/Level
@onready var ammo_label: Label = $Info/Column/Ammo
@onready var score_label: Label = $Info/Column/Score
@onready var pause_button: TextureButton = $Pause
@onready var powerup_panel: PowerUpPanel = $PowerUpPanel


func _ready() -> void:
	pause_button.pressed.connect(_on_pause_button_pressed)
	powerup_panel.powerup_activated.connect(_on_powerup_panel_activated)


func _on_powerup_panel_activated(id: StringName) -> void:
	powerup_activated.emit(id)


## API fina de PowerUps para game.gd (D7): visibilidade por contexto
## (fase personalizada esconde), releitura do inventário e espelho do
## estado "usado" zerado a cada fase. Todas as chamadas são defensivas:
## o painel é montado no tscn e pode estar ausente em cenas de teste.
func set_powerup_panel_visible(show_panel: bool) -> void:
	if is_instance_valid(powerup_panel):
		powerup_panel.visible = show_panel


func refresh_powerups() -> void:
	if is_instance_valid(powerup_panel):
		powerup_panel.refresh()


func set_powerup_activated(id: StringName) -> void:
	if is_instance_valid(powerup_panel):
		powerup_panel.set_activated(id)


func reset_powerups() -> void:
	if is_instance_valid(powerup_panel):
		powerup_panel.reset()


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
