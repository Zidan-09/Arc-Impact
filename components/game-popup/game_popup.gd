extends Control

signal home_pressed
signal retry_pressed
signal next_pressed
signal levels_pressed

@onready var title_label: Label = $Panel/Margin/VBox/Title
@onready var subtitle_label: Label = $Panel/Margin/VBox/Subtitle
@onready var score_label: Label = $Panel/Margin/VBox/LevelInfo/ScoreContainer/Score
@onready var ammo_label: Label = $Panel/Margin/VBox/LevelInfo/AmmoContainer/Ammo
@onready var home_button: TextureButton = $Panel/Margin/VBox/ButtonsContainer/Home
@onready var retry_button: TextureButton = $Panel/Margin/VBox/ButtonsContainer/Retry
@onready var next_button: TextureButton = $Panel/Margin/VBox/ButtonsContainer/Next
@onready var levels_button: TextureButton = $Panel/Margin/VBox/ButtonsContainer/Levels

## Ícones do botão central do pause: procedural usa o ícone de fases;
## no teste sandbox o mesmo botão volta ao editor e usa o sprite de editar.
## Troca feita em runtime para não tocar no popup normal.
const LEVELS_NORMAL := preload("res://assets/sprite/buttons/levels/inactive_level_icon.png")
const LEVELS_PRESSED := preload("res://assets/sprite/buttons/levels/active_level_icon.png")
const EDIT_NORMAL := preload("res://assets/sprite/buttons/custom/inactive_edit.png")
const EDIT_PRESSED := preload("res://assets/sprite/buttons/custom/active_edit.png")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	home_button.pressed.connect(_on_home_button_pressed)
	retry_button.pressed.connect(_on_retry_button_pressed)
	next_button.pressed.connect(_on_next_button_pressed)
	levels_button.pressed.connect(_on_levels_button_pressed)


func setup(score: int, ammo: int, has_next_level: bool = true) -> void:
	score_label.text = str(score)
	ammo_label.text = str(ammo)
	next_button.visible = has_next_level


## Escolhe as ações disponíveis na linha de botões. "Retry" e "Fases" são
## mutuamente exclusivos: no popup de pausa o retry é substituído pelo
## botão que abre a tela de fases; na vitória e na derrota o retry
## permanece.
func _set_actions(show_retry: bool, show_levels: bool) -> void:
	retry_button.visible = show_retry
	levels_button.visible = show_levels


func show_popup(score: int, ammo: int, has_next_level: bool = true) -> void:
	show_victory(score, ammo, has_next_level, false)


func show_sandbox_popup(score: int, ammo: int) -> void:
	show_victory(score, ammo, false, true)


## Vitória com variante sandbox ("VITÓRIA (TESTE)", sem botão Próxima).
## Defaults preservam o comportamento procedural.
func show_victory(score: int, ammo: int, has_next_level: bool = true, is_sandbox: bool = false) -> void:
	title_label.text = "VITÓRIA (TESTE)" if is_sandbox else "VITÓRIA"
	title_label.add_theme_color_override("font_color", Color(0.133, 0.827, 0.933))
	title_label.add_theme_color_override("font_shadow_color", Color(0.851, 0.275, 0.937, 0.9))
	subtitle_label.text = "Alvo atingido!"
	setup(score, ammo, has_next_level)
	_set_actions(true, false)
	visible = true


func show_defeat_popup(score: int, ammo: int) -> void:
	title_label.text = "DERROTA"
	title_label.add_theme_color_override("font_color", Color(1.0, 0.23, 0.42))
	title_label.add_theme_color_override("font_shadow_color", Color(1.0, 0.23, 0.42, 0.6))
	subtitle_label.text = "Tente novamente"
	setup(score, ammo, false)
	_set_actions(true, false)
	visible = true


func show_pause_popup(score: int, ammo: int, is_sandbox: bool = false) -> void:
	title_label.text = "PAUSE"
	title_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	title_label.add_theme_color_override("font_shadow_color", Color(0.851, 0.275, 0.937, 0.9))
	subtitle_label.text = "Teste pausado" if is_sandbox else "Jogo pausado"
	if is_instance_valid(levels_button):
		# O botão central do pause muda de destino no teste (volta ao
		# editor em vez da tela de fases): troca o ícone junto, só aqui.
		# O pause normal mantém o ícone de fases do tscn.
		if is_sandbox:
			levels_button.texture_normal = EDIT_NORMAL
			levels_button.texture_pressed = EDIT_PRESSED
			levels_button.tooltip_text = "Voltar ao editor"
		else:
			levels_button.texture_normal = LEVELS_NORMAL
			levels_button.texture_pressed = LEVELS_PRESSED
			levels_button.tooltip_text = "Ir para a tela de fases"
	setup(score, ammo, true)
	# No pause o retry dá lugar ao botão de fases.
	_set_actions(false, true)
	visible = true


func _on_home_button_pressed() -> void:
	InterfaceSoundManager.pluck()
	home_pressed.emit()


func _on_retry_button_pressed() -> void:
	InterfaceSoundManager.pluck()
	retry_pressed.emit()


func _on_next_button_pressed() -> void:
	InterfaceSoundManager.pluck()
	next_pressed.emit()


func _on_levels_button_pressed() -> void:
	InterfaceSoundManager.pluck()
	levels_pressed.emit()
