class_name PowerUpCard
extends PanelContainer
## Card de compra de um PowerUp na aba POWER-UPS (docs/PLAN.md §8, D8/D9).
##
## Monta nome/descrição/preço/ícone a partir do PowerUpCatalog e espelha
## o inventário (PowerUpStore); o COMPRAR fica desabilitado enquanto o
## saldo (CoinWallet) não cobre o preço. A transação NÃO mora aqui: o
## card emite `buy_pressed(id)` e shop.gd roda PowerUpPurchase.buy (D4)
## — mesma separação do painel do HUD (componente apresenta, tela
## valida). Novo PowerUp = nova entrada no catálogo, sem mexer nesta
## cena.
##
## Hint "Moedas insuficientes": só quando a compra retorna false (o
## botão já nasce desabilitado com saldo baixo — o `disabled` É o
## feedback; o hint cobre corrida de saldo/falha de escrita). O espaço
## é reservado (alpha 0) para o card não pular quando o hint aparece.

signal buy_pressed(id: StringName)

## Duração do aviso (s) e início do fade — padrão do hint de levels.gd.
const HINT_DURATION := 1.6
const HINT_FADE := 0.4

@onready var icon: TextureRect = $Body/Row/Icon
@onready var title: Label = $Body/Row/Texts/Title
@onready var description: Label = $Body/Row/Texts/Description
@onready var price: Label = $Body/Row/Texts/Meta/Price
@onready var count: Label = $Body/Row/Texts/Meta/Count
@onready var buy_button: Button = $Body/Row/Buy
@onready var hint: Label = $Body/Hint

var _id: StringName = &""
var _hint_tween: Tween = null


func _ready() -> void:
	buy_button.pressed.connect(_on_buy_pressed)
	# Espaço do hint reservado desde o início (só alpha muda).
	hint.modulate.a = 0.0


## Preenche o card a partir do catálogo e sincroniza com o estado atual.
func setup(id: StringName) -> void:
	_id = id
	title.text = PowerUpCatalog.display_name(id)
	description.text = PowerUpCatalog.description(id)
	price.text = str(PowerUpCatalog.price(id))
	icon.texture = PowerUpCatalog.icon(id)
	refresh()


## Re-sincroniza a contagem (fonte única: PowerUpStore) e a habilitação
## do botão (saldo >= preço). Chamado na compra e ao (re)abrir a seção.
func refresh() -> void:
	if _id == &"":
		return
	count.text = "Disponível: %d" % PowerUpStore.count(_id)
	buy_button.disabled = CoinWallet.balance() < PowerUpCatalog.price(_id)


## Compra recusada (saldo/falha de escrita): aviso transitório com fade.
func show_insufficient_hint() -> void:
	if _hint_tween != null:
		_hint_tween.kill()
	hint.modulate = Color.WHITE
	_hint_tween = create_tween()
	_hint_tween.tween_interval(HINT_DURATION)
	_hint_tween.tween_property(hint, "modulate:a", 0.0, HINT_FADE)
	_hint_tween.finished.connect(func() -> void: _hint_tween = null)


func _on_buy_pressed() -> void:
	buy_pressed.emit(_id)
