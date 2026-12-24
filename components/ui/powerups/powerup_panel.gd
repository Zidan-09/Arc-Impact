class_name PowerUpPanel
extends Control
## Painel expansível de PowerUps no canto superior esquerdo do HUD
## (docs/PLAN.md §7, decisões D7/D8):
##
## - recolhido (estado padrão): só o `Toggle` (ícone + seta ▶) —
##   footprint mínimo, não ocupa espaço desnecessário;
## - expandir/recolher: o MESMO `Toggle` alterna (▶/◀) e o `Collapse`
##   na extremidade direita da lista também recolhe — os dois gatilhos
##   pedidos no enunciado;
## - slots montadas em `_ready` a partir de `PowerUpCatalog` (até
##   `MAX_VISIBLE`): novo PowerUp = nova entrada no catálogo, sem
##   mexer nesta cena (D8);
## - o painel NÃO valida nem consome inventário — só emite
##   `powerup_activated(id)` e espelha o estado que game.gd manda
##   (`set_activated`/`refresh`/`reset`). Validar aqui duplicaria as
##   guards do fluxo 4.1 e a sincronização lógico↔visual ficaria
##   impossível (D7: HUD encaminha, game.gd valida).
##
## Mouse: raiz `IGNORE` (a mira atravessa o retângulo vazio em volta
## dos controles), botões `STOP` (a mira só começa FORA deles).
## Performance: sem `_process` próprio — só tweens pontuais (§7.2).

signal powerup_activated(id: StringName)

const SLOT_SCENE: PackedScene = preload("res://components/ui/powerups/powerup_slot.tscn")
const PowerUpStoreScript := preload("res://components/systems/powerups/powerup_store.gd")

## Duração do expand/collapse (TRANS_CUBIC/EASE_OUT, §7.2).
const ANIM_TIME := 0.25
## Pop de escala do slot na ativação (TRANS_BACK/EASE_OUT — mesma
## curva do pop da carteira).
const POP_TIME := 0.3

@onready var toggle: Button = $Toggle
@onready var toggle_arrow: Polygon2D = $Toggle/Arrow
## Wrapper de clip (Control simples): é ele que anima a largura. Um
## Container não pode ficar menor que o próprio mínimo — `size` é
## clampado a `get_combined_minimum_size()` — então animar o HBox
## direto nunca fecharia. O Control comum tem mínimo 0 (não agrega
## filhos), fecha para largura zero e o `clip_contents` esconde a Row.
@onready var body: Control = $Body
@onready var row: HBoxContainer = $Body/Row
@onready var slots_box: HBoxContainer = $Body/Row/Slots
@onready var collapse_button: TextureButton = $Body/Row/Collapse

## Estado de expansão. A animação é o tween da largura do `Body`
## (`clip_contents` revela os slots da esquerda); `expanded` também
## fecha o guard contra clique fantasma durante o recolhimento.
var expanded := false

## StringName -> slot (Button raiz de powerup_slot.tscn).
var _slots: Dictionary = {}
## Ids já ativados nesta fase (estado "usado"; limpo em `reset()`).
var _activated: Dictionary = {}
var _width_tween: Tween = null
var _pop_tween: Tween = null


func _ready() -> void:
	toggle.pressed.connect(_on_toggle_pressed)
	collapse_button.pressed.connect(_on_collapse_pressed)
	_build_slots()
	# A Row ocupa sempre a largura mínima cheia (só o clip anima) —
	# posição fixa dos slots durante todo o tween, sem re-layout.
	row.offset_right = row.get_combined_minimum_size().x
	# Nasce recolhido: largura 0 do Body (reforço dos offsets do tscn
	# para restore de cena nunca abrir com estado antigo).
	body.offset_right = body.offset_left
	refresh()


## Monta 1 slot por entrada do catálogo (até `MAX_VISIBLE`). Ícone e
## id vêm do catálogo — o painel não conhece arte, preço nem regra de
## negócio, só `id`.
func _build_slots() -> void:
	for id in PowerUpCatalog.ids():
		var slot := SLOT_SCENE.instantiate() as Button
		slot.name = String(id)
		var icon := slot.get_node("Icon") as TextureRect
		icon.texture = PowerUpCatalog.icon(id)
		slots_box.add_child(slot)
		slot.pressed.connect(_on_slot_pressed.bind(id))
		_slots[id] = slot


## Re-sincroniza todos os slots com o inventário real (fonte única:
## PowerUpStore) e com o estado "usado" da fase. Chamado no `_ready`,
## após cada ativação e nos resets de fase — o painel nunca guarda
## cópia de contagem.
func refresh() -> void:
	for id in _slots:
		var slot := _slots[id] as Button
		var count := PowerUpStoreScript.count(id)
		var used := bool(_activated.get(id, false))
		(slot.get_node("Count") as Label).text = str(count)
		(slot.get_node("UsedFrame") as Control).visible = used
		slot.disabled = used or count <= 0
		# Zerado some (modulate 0.4); usado mantém contraste para a
		# borda dourada ler como "já gasto nesta fase".
		slot.modulate = Color(1, 1, 1, 0.4) if (count <= 0 and not used) \
			else Color.WHITE


## Estado "usado na fase": chamado por game.gd SÓ DEPOIS que o consumo
## no store foi confirmado (fluxo 4.1, passo 8) — pop no slot + som de
## seleção. O painel só espelha; a fonte do estado é game.gd.
func set_activated(id: StringName) -> void:
	if not _slots.has(id):
		return
	_activated[id] = true
	refresh()
	_play_pop(_slots[id] as Button)
	InterfaceSoundManager.select_sound()


## Reset de fase (D10): slots voltam ao estado inicial. Nenhuma unidade
## é reembolsada aqui — só o espelho visual é limpo; o consumo já feito
## é definitivo.
func reset() -> void:
	_activated.clear()
	refresh()


func expand() -> void:
	if expanded:
		return
	expanded = true
	toggle_arrow.rotation_degrees = 180.0 # ◀ (agora recolhe)
	_animate_body_width(row.get_combined_minimum_size().x)


func collapse_panel() -> void:
	if not expanded:
		return
	expanded = false
	toggle_arrow.rotation_degrees = 0.0 # ▶ (agora expande)
	_animate_body_width(0.0)


func _on_toggle_pressed() -> void:
	InterfaceSoundManager.pluck()
	if expanded:
		collapse_panel()
	else:
		expand()


func _on_collapse_pressed() -> void:
	InterfaceSoundManager.pluck()
	collapse_panel()


## Slot tocado. Zerado/usado são `disabled` (um clique real nem chega
## aqui); os guards extras cobrem emissão manual em teste e clique
## durante a animação de recolhimento.
func _on_slot_pressed(id: StringName) -> void:
	if not expanded:
		return
	var slot := _slots.get(id) as Button
	if slot == null or slot.disabled:
		return
	powerup_activated.emit(id)


## Tween da largura do Body (clip): 0 ↔ largura mínima da Row (Slots +
## Collapse + separações). Mata o tween anterior — expandir no meio de
## um recolhimento não acumula velocidade nem largura.
func _animate_body_width(target_width: float) -> void:
	if _width_tween != null:
		_width_tween.kill()
	_width_tween = create_tween()
	_width_tween.tween_property(body, "offset_right",
		body.offset_left + target_width, ANIM_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Pop de ativação: escala com overshoot. Pivot no centro evita o slot
## "pular" para fora da linha durante o pop.
func _play_pop(slot: Button) -> void:
	if _pop_tween != null:
		_pop_tween.kill()
	slot.pivot_offset = slot.size * 0.5
	slot.scale = Vector2.ONE * 1.3
	_pop_tween = slot.create_tween()
	_pop_tween.tween_property(slot, "scale", Vector2.ONE, POP_TIME) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pop_tween.finished.connect(func() -> void: _pop_tween = null)
