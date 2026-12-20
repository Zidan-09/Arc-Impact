extends Control

signal home_pressed
signal retry_pressed
signal next_pressed
signal levels_pressed
## Fim da animação de estrelas da vitória (gatilho do voo de moedas em
## game.gd). Nunca emite com a sequência morta — ocultar o popup corta o
## tween em `_stop_star_animation` e o voo simplesmente não acontece.
signal star_animation_finished
## Popup saiu da vista (botões, pausa ou troca de tela): game.gd usa
## para cortar o voo de moedas e sincronizar a carteira.
signal popup_hidden

@onready var panel: Panel = $Panel
@onready var margin_box: MarginContainer = $Panel/Margin
@onready var vbox: VBoxContainer = $Panel/Margin/VBox
@onready var star_block: VBoxContainer = $Panel/Margin/VBox/StarBlock
@onready var title_label: Label = $Panel/Margin/VBox/Title
@onready var subtitle_label: Label = $Panel/Margin/VBox/Subtitle
@onready var score_label: Label = $Panel/Margin/VBox/LevelInfo/ScoreContainer/Score
@onready var ammo_label: Label = $Panel/Margin/VBox/LevelInfo/AmmoContainer/Ammo
@onready var score_container: Control = $Panel/Margin/VBox/LevelInfo/ScoreContainer
@onready var star_row: Control = $Panel/Margin/VBox/StarBlock/Stars
@onready var star_icons: Array[TextureRect] = [
	$Panel/Margin/VBox/StarBlock/Stars/Star1,
	$Panel/Margin/VBox/StarBlock/Stars/Star2,
	$Panel/Margin/VBox/StarBlock/Stars/Star3,
]
@onready var score_total_label: Label = $Panel/Margin/VBox/StarBlock/ScoreTotal
@onready var star_sfx: AudioStreamPlayer = $StarSfx
@onready var best_label: Label = $Panel/Margin/VBox/Best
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

## Sprites das estrelas da vitória — os MESMOS da tela de fases
## (components/ui/level-map/level_node.gd): cheia preenche a conquistada,
## vazia fica na espera.
const FULLY_STAR := preload("res://assets/sprite/star/fully_star.png")
const EMPTY_STAR := preload("res://assets/sprite/star/empty_star.png")
## Um som por estrela (first/second/last), tocado junto do preenchimento.
const STAR_SOUNDS := [
	preload("res://assets/audio/star/first_star.ogg"),
	preload("res://assets/audio/star/second_star.ogg"),
	preload("res://assets/audio/star/last_star.ogg"),
]
## Ritmo da animação: as 3 vazias aparecem na abertura do popup e vão
## sendo preenchidas uma a uma, 0,6 s por estrela.
const STAR_INTERVAL := 0.6
## Pop de entrada ao preencher: escala volta a 1.0 com overshoot.
const STAR_POP_SCALE := 1.45
const STAR_POP_TIME := 0.3

## Sequência de preenchimento em andamento (matada ao reexibir/ocultar).
var _star_animation: Tween = null

## Moedas concedidas pela vitória exibida (0 nos demais popups). Repassado
## por `show_result` e lido por game.gd quando `star_animation_finished`
## dispara — o popup só apresenta, quem contabiliza é o CoinWallet.
var coins_granted := 0

## Offsets do painel como vêm do tscn (centralizado, -260/+260 = 520 px
## de altura). Capturados no _ready para restaurar os popups que não
## redimensionam sem duplicar na mão o valor da cena.
var _panel_offset_default := Vector2.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_panel_offset_default = Vector2(panel.offset_top, panel.offset_bottom)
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


func show_result(result, record: Dictionary, coins_granted: int = 0, has_next_level: bool = true) -> void:
	show_victory(result.total_score, result.ammo_left, has_next_level, false)
	_apply_result_details(result, record, true)
	# Depois de show_victory (que zera via _clear_result_details): só a
	# vitória de campanha carrega moedas; default 0 preserva os demais
	# chamadores e os probes existentes.
	self.coins_granted = maxi(0, coins_granted)


func show_sandbox_result(result) -> void:
	show_victory(result.total_score, result.ammo_left, false, true)
	_apply_result_details(result, {}, false)


func show_defeat_result(result) -> void:
	show_defeat_popup(result.total_score, result.ammo_left)
	_apply_result_details(result, {}, false)


func show_sandbox_popup(score: int, ammo: int) -> void:
	show_victory(score, ammo, false, true)


## Derrota: o conteúdo é ~180 px mais curto que o da vitória e o painel
## fixo do tscn (520 px) deixava ~115 px de folga em cima e embaixo —
## padding que nenhum outro popup tem. Em vez de espalhar os nós ou
## reestilizar, o painel passa a abraçar o conteúdo com o MESMO padding
## que o popup de vitória declara: as margens do próprio nó Margin
## (lidas do tema, 36/20) e a separação do VBox (12) continuam as únicas
## fontes de espaçamento. A largura não muda — a vitória não tem folga
## horizontal, então os dois seguem idênticos no eixo X.
## A altura nunca passa do tamanho fixo da cena: acima disso o conteúdo
## já transbordava antes (comportamento preservado).
func _fit_panel_to_content() -> void:
	if not is_node_ready():
		return
	var padding := margin_box.get_theme_constant("margin_top") \
		+ margin_box.get_theme_constant("margin_bottom")
	var default_height := _panel_offset_default.y - _panel_offset_default.x
	var target := minf(vbox.get_combined_minimum_size().y + padding, default_height)
	panel.offset_top = -target * 0.5
	panel.offset_bottom = target * 0.5


## Vitória e pausa voltam ao painel fixo do tscn: nenhum deles tem folga
## vertical sobrando que valha a pena cortar (a vitória quase preenche).
func _reset_panel_size() -> void:
	if not is_node_ready():
		return
	panel.offset_top = _panel_offset_default.x
	panel.offset_bottom = _panel_offset_default.y


## Vitória com variante sandbox ("VITÓRIA (TESTE)", sem botão Próxima).
## Defaults preservam o comportamento procedural.
func show_victory(score: int, ammo: int, has_next_level: bool = true, is_sandbox: bool = false) -> void:
	title_label.text = "VITÓRIA (TESTE)" if is_sandbox else "VITÓRIA"
	title_label.add_theme_color_override("font_color", Color(0.133, 0.827, 0.933))
	title_label.add_theme_color_override("font_shadow_color", Color(0.851, 0.275, 0.937, 0.9))
	subtitle_label.text = "Alvo atingido!"
	setup(score, ammo, has_next_level)
	_clear_result_details()
	_reset_panel_size()
	_set_actions(true, false)
	visible = true


func show_defeat_popup(score: int, ammo: int) -> void:
	title_label.text = "DERROTA"
	title_label.add_theme_color_override("font_color", Color(1.0, 0.23, 0.42))
	title_label.add_theme_color_override("font_shadow_color", Color(1.0, 0.23, 0.42, 0.6))
	subtitle_label.text = "Tente novamente"
	setup(score, ammo, false)
	_clear_result_details()
	# Sem estrelas na derrota: o bloco inteiro sai de cena, não só os
	# filhos — com a caixa visível e vazia o VBox somava duas separações
	# (24 px) em volta dela, enquanto a vitória tem 12 px entre os
	# mesmos elementos.
	star_block.visible = false
	_set_actions(true, false)
	_fit_panel_to_content()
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
	_clear_result_details()
	_reset_panel_size()
	# No pause o retry dá lugar ao botão de fases.
	_set_actions(false, true)
	visible = true


func _apply_result_details(result: ScoreResult, record: Dictionary, show_stars: bool) -> void:
	star_row.visible = show_stars
	score_total_label.visible = show_stars
	# Com as estrelas no centro, o total brilhante embaixo delas é o
	# único indicador de pontos da vitória: o "Pontos:" do topo sai da
	# linha de info (nos demais popups ele continua como única via).
	score_container.visible = not show_stars
	best_label.visible = show_stars
	if show_stars:
		score_total_label.text = str(result.total_score)
		# Vitória da campanha: 3 estrelas vazias e o preenchimento
		# animado (0,6 s por estrela, com o som de cada uma).
		_start_star_animation(result.stars)
		var previous: Dictionary = record.get("previous", {})
		var current: Dictionary = record.get("current", {})
		var previous_score := int(previous.get("best_score", 0))
		var previous_stars := int(previous.get("best_stars", 0))
		var improved := result.total_score > previous_score or result.stars > previous_stars
		best_label.text = "Novo recorde!" if improved else "Melhor: %d  %s" % [int(current.get("best_score", 0)), _stars_text(int(current.get("best_stars", 0)))]


func _clear_result_details() -> void:
	_stop_star_animation()
	coins_granted = 0
	# Restaura o bloco das estrelas caso a derrota tenha o escondido.
	star_block.visible = true
	star_row.visible = false
	score_total_label.visible = false
	score_container.visible = true
	best_label.visible = false


## Popup oculto no meio da animação (Next/Home/Retry já acionados):
## encerra sequência e som — nada toca por trás de uma tela trocada.
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready() and not is_visible_in_tree():
		_stop_star_animation()
		popup_hidden.emit()


## Zera a fileira (3 estrelas vazias) e agenda o preenchimento: uma
## espera inicial e então uma estrela por `STAR_INTERVAL`, só as
## conquistadas. As não conquistadas permanecem vazias.
func _start_star_animation(earned: int) -> void:
	_stop_star_animation()
	for icon in star_icons:
		icon.texture = EMPTY_STAR
		icon.scale = Vector2.ONE
		icon.modulate = Color.WHITE
	_star_animation = create_tween()
	for i in clampi(earned, 0, star_icons.size()):
		_star_animation.tween_interval(STAR_INTERVAL)
		_star_animation.tween_callback(_fill_star.bind(i))
	# Fim da sequência (com 0 estrelas o tween só tem este passo e
	# completa no frame seguinte): game.gd dispara o voo de moedas aqui.
	_star_animation.tween_callback(_on_star_animation_finished)


## Sinal ao fim das estrelas — só com o popup visível (a sequência morta
## por `_stop_star_animation` nunca chega neste ponto).
func _on_star_animation_finished() -> void:
	if not is_visible_in_tree():
		return
	star_animation_finished.emit()


## Preenche a estrela i com o sprite cheio, pop de escala e o som dela.
func _fill_star(index: int) -> void:
	if not is_visible_in_tree() or index < 0 or index >= star_icons.size():
		return
	var icon := star_icons[index]
	icon.texture = FULLY_STAR
	# pivot_offset só existe após o layout; com o intervalo da animação
	# (≥0,6 s) a fileira já está medida.
	icon.pivot_offset = icon.size * 0.5
	icon.scale = Vector2.ONE * STAR_POP_SCALE
	var pop := create_tween()
	pop.tween_property(icon, "scale", Vector2.ONE, STAR_POP_TIME) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_play_star_sound(index)


## Som da estrela i (first/second/last). O nível de SFX é lido a cada
## reprodução: um ajuste feito na tela Settings durante a partida vale
## sem esperar novo popup (mesma curva dos demais SFX via SettingsManager).
func _play_star_sound(index: int) -> void:
	if star_sfx == null or index < 0 or index >= STAR_SOUNDS.size():
		return
	star_sfx.stream = STAR_SOUNDS[index]
	var level01 := clampf(float(SettingsManager.get_sfx_volume()) / 100.0, 0.0, 1.0)
	star_sfx.volume_db = SettingsManager.level_to_db_gain(level01)
	star_sfx.play()


func _stop_star_animation() -> void:
	if _star_animation != null:
		_star_animation.kill()
		_star_animation = null
	if star_sfx != null and star_sfx.playing:
		star_sfx.stop()


func _stars_text(stars: int) -> String:
	var filled := clampi(stars, 0, 3)
	return "★".repeat(filled) + "☆".repeat(3 - filled)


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
