class_name WalletControl
extends PanelContainer
## Cápsula (pill) de moedas do jogador: fundo branco, contorno escuro,
## ícone da moeda à esquerda e saldo no meio. Mesmo componente na home e
## na partida — só muda o CONTEXTO, controlado por `reward_only`:
##
## - `reward_only = false` (menus, ex. home): sempre visível; a cena lê o
##   saldo em `_ready` (sem signal global de saldo).
## - `reward_only = true` (partida): nasce OCULTA e só aparece no momento
##   em que moedas são concedidas (`play_reward_granted`), contando até o
##   novo total; some sozinha após a chegada do voo + `hide_delay`
##   (`complete_reward`) ou imediatamente se a recompensa for interrompida
##   (`cancel_reward`).
##
## Toda transição de visibilidade vive AQUI — game.gd apenas chama os três
## métodos no fluxo da vitória (máquina de estados da tela), nenhum
## `visible = true/false` espalhado.
##
## `mouse_filter = IGNORE` na raiz: a cápsula nunca rouba toque/mira além
## do próprio `Row` (precedente do HUD). O `Row` é STOP e emite
## `shop_pressed` ao ser tocado — atalho para a loja (o consumidor decide:
## home/partida trocam de cena; dentro da loja, só troca de seção). O
## botão "+", oculto, continua reservado e emite `add_pressed`.
##
## Nota de layout: âncora superior-direita com retângulo zero + grow para a
## esquerda/baixo ⇒ a cápsula abraça o conteúdo (largura dinâmica) e fica
## encostada na margem `RIGHT_GAP` da borda — à esquerda do botão de
## pausa/settings (mesma linha vertical), sem sobreposição.

signal add_pressed
## Toque na cápsula (exceto no "+"): pede abertura da loja na seção Moedas.
signal shop_pressed

const CoinWalletScript := preload("res://components/systems/wallet/coin_wallet.gd")

## Distância da borda direita até a cápsula: o botão de pausa/settings
## ocupa right −60..−10; 16 px de folga até ele => 76 px da borda.
const RIGHT_GAP := 76.0
## Margem superior: mesma linha vertical dos botões de topo (y 25..75).
const TOP_MARGIN := 24.0
## Duração da contagem do saldo anterior até o novo total.
const COUNT_DURATION := 0.6

## Contexto da cena: true = partida (nasce oculta, recompensa pontual).
@export var reward_only := false
## Segundos entre a conclusão do recebimento e a saída automática.
@export var hide_delay := 2.0
## Botão "+": oculto por padrão (atalho futuro para a seção Moedas da
## loja). O atalho atual da loja é tocar a própria cápsula
## (`shop_pressed`); ligue `show_add_button` só quando houver ação real
## no "+" e conecte `add_pressed`.
@export var show_add_button := false

@onready var row: HBoxContainer = $Row
@onready var coin_icon: TextureRect = $Row/CoinIcon
@onready var balance_label: Label = $Row/Balance
@onready var add_button: Button = $Row/AddButton

## Contagem/entrada/saída em andamento (mortos para não empilhar).
var _count_tween: Tween = null
var _enter_tween: Tween = null
var _hide_tween: Tween = null
var _pop_tween: Tween = null


func _ready() -> void:
	add_button.visible = show_add_button
	add_button.pressed.connect(_on_add_pressed)
	# Toque na cápsula (filhos IGNORE sobem para o Row) => atalho da loja.
	row.gui_input.connect(_on_row_gui_input)
	refresh()
	if reward_only:
		# Gameplay ativo: cápsula fora da tela até haver recompensa.
		visible = false


func _on_add_pressed() -> void:
	add_pressed.emit()


## Toque/click no Row emite `shop_pressed`. Emulado de toque
## (`emulate_mouse_from_touch`, padrão do Godot) chega como
## InputEventMouseButton — mesmo caminho dos botões de menu.
func _on_row_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		shop_pressed.emit()


## Relê o saldo persistido. Chamado ao entrar na tela e por `game.gd` em
## interrupções — a fonte única é o CoinWallet.
func refresh() -> void:
	balance_label.text = str(CoinWalletScript.balance())


## Pop de recebimento: escala volta a 1.0 com overshoot — mesma curva
## (TRANS_BACK/EASE_OUT) do preenchimento das estrelas no popup.
func play_balance_pop() -> void:
	if _count_tween != null:
		# Nunca deixar a contagem sobrescrever o texto final no pop.
		_kill_count()
	if _pop_tween != null:
		_pop_tween.kill()
	pivot_offset = size * 0.5
	scale = Vector2.ONE * 1.3
	_pop_tween = create_tween()
	_pop_tween.tween_property(self, "scale", Vector2.ONE, 0.3) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Vitória concedeu `granted > 0` moedas: entrada suave (fade) + contagem
## do saldo anterior até o novo total. Chamado só por game.gd no ponto de
## concessão — derrota/sandbox/granted 0 nunca passam por aqui.
func play_reward_granted(granted: int) -> void:
	if granted <= 0:
		return
	_kill_all()
	var new_total := CoinWalletScript.balance()
	var old_total := maxi(0, new_total - granted)
	visible = true
	# Fade de entrada (sem escala: o pop de escala fica reservado para a
	# chegada do voo, quando o retângulo já está medido).
	modulate.a = 0.0
	_enter_tween = create_tween()
	_enter_tween.tween_property(self, "modulate:a", 1.0, 0.3)
	balance_label.text = str(old_total)
	_count_tween = create_tween()
	_count_tween.tween_method(_set_balance_text, float(old_total), float(new_total), COUNT_DURATION)


## Moedas chegaram (CoinFlight.arrived): sincroniza o texto final (mesmo
## se a contagem ainda rodasse), pop de saldo e agenda a saída automática
## após `hide_delay`.
func complete_reward() -> void:
	_kill_count()
	refresh()
	play_balance_pop()
	_arm_auto_hide()


## Intervenção (popup ocultou: Next/Retry/Home, troca de cena): corta
## animações e esconde imediatamente. O saldo persistido está correto
## desde a concessão — só o cosmético se perde.
func cancel_reward() -> void:
	_kill_all()
	refresh()
	if reward_only:
		visible = false
	modulate.a = 1.0


func _arm_auto_hide() -> void:
	if _hide_tween != null:
		_hide_tween.kill()
	_hide_tween = create_tween()
	_hide_tween.tween_interval(hide_delay)
	_hide_tween.tween_property(self, "modulate:a", 0.0, 0.3)
	_hide_tween.tween_callback(_on_hidden)


func _on_hidden() -> void:
	visible = false
	modulate.a = 1.0
	_hide_tween = null


func _set_balance_text(value: float) -> void:
	balance_label.text = str(int(round(value)))


func _kill_count() -> void:
	if _count_tween != null:
		_count_tween.kill()
		_count_tween = null


func _kill_all() -> void:
	_kill_count()
	if _enter_tween != null:
		_enter_tween.kill()
		_enter_tween = null
	if _hide_tween != null:
		_hide_tween.kill()
		_hide_tween = null
	if _pop_tween != null:
		_pop_tween.kill()
		_pop_tween = null
