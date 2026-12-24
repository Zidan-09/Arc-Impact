extends Control

## Tela da loja — estrutura visual, navegação entre as cinco seções e a
## seção POWER-UPS, que vende os itens do PowerUpCatalog por moedas do
## jogo (transação em PowerUpPurchase, docs/PLAN.md §8). As demais
## seções continuam como estado vazio "EM BREVE": não há produtos de
## dinheiro real nem outros itens nesta etapa — a arquitetura de
## pagamento segue fora de escopo.

const HOME_SCENE := "res://screens/home.tscn"
## Caminho desta cena, para quem abre a loja (botão da home, pílula, probe).
const SHOP_SCENE := "res://screens/shop.tscn"
const PowerUpCardScene: PackedScene = preload("res://components/ui/shop/powerup_card.tscn")

enum Section { SKINS, POWER_UPS, UPGRADES, COINS, NO_ADS }

## Seção pedida por outra tela (a pílula de moedas pede COINS). Padrão dos
## `static var` de game.gd: sobrevive à troca de cena e é consumido (zerado)
## em `_ready` — toda abertura normal começa em SKINS, sempre.
static var requested_section: Section = Section.SKINS

## Copy de STATUS por seção (não há produtos ainda). Nomes e preços reais
## só chegam aqui vindos do catálogo, quando ele existir.
const SECTION_TITLES := {
	Section.SKINS: "SKINS DO CANHÃO",
	Section.POWER_UPS: "POWER-UPS",
	Section.UPGRADES: "MELHORIAS DO CANHÃO",
	Section.COINS: "MOEDAS",
	Section.NO_ADS: "SEM ANÚNCIOS",
}

const EMPTY_HINTS := {
	Section.SKINS: "Personalizações do canhão em preparação.",
	Section.POWER_UPS: "Itens de fase em preparação.",
	Section.UPGRADES: "Melhorias permanentes em preparação.",
	Section.COINS: "Pacotes de moedas disponíveis em breve.",
	Section.NO_ADS: "Remoção de anúncios disponível em breve.",
}

@onready var back_button: TextureButton = $Header/Back/Home
@onready var wallet: WalletControl = $Wallet
@onready var section_title: Label = $Content/Margin/Body/SectionTitle
@onready var empty_state: VBoxContainer = $Content/Margin/Body/EmptyState
@onready var empty_hint: Label = $Content/Margin/Body/EmptyState/EmptyHint
@onready var powerup_list: VBoxContainer = $Content/Margin/Body/PowerUpList
@onready var tabs: Array[Button] = [
	$Tabs/Skins,
	$Tabs/PowerUps,
	$Tabs/Upgrades,
	$Tabs/Coins,
	$Tabs/NoAds,
]

## id -> PowerUpCard (1 card por entrada do catálogo, D8).
var _cards: Dictionary = {}


func _ready() -> void:
	back_button.pressed.connect(_on_back_pressed)
	wallet.shop_pressed.connect(_on_wallet_shop_pressed)
	for i in tabs.size():
		tabs[i].pressed.connect(_on_tab_pressed.bind(i))
	_build_powerup_cards()
	# Aplica o pedido da pílula (se houver) e zera o estado estático.
	_select_section(requested_section)
	requested_section = Section.SKINS


func _on_back_pressed() -> void:
	InterfaceSoundManager.pluck()
	get_tree().change_scene_to_file(HOME_SCENE)


## Pílula tocada dentro da loja: vai para a seção Moedas SEM trocar de
## cena (a pílula já é o saldo; o atalho aqui é só navegação de aba).
func _on_wallet_shop_pressed() -> void:
	InterfaceSoundManager.select_sound()
	_select_section(Section.COINS)


func _on_tab_pressed(section: int) -> void:
	InterfaceSoundManager.select_sound()
	_select_section(section)


## Troca a seção visível: aba ativa + título + copy do estado vazio.
## `set_pressed_no_signal` em TODAS as abas garante exclusividade sem
## depender do caminho de sinal do ButtonGroup. POWER-UPS mostra a
## lista de cards do catálogo; as demais seções mantêm o estado vazio
## "EM BREVE" (comportamento original intacto, docs/PLAN.md §8).
func _select_section(section: int) -> void:
	for i in tabs.size():
		tabs[i].set_pressed_no_signal(i == section)
	section_title.text = SECTION_TITLES[section]
	empty_hint.text = EMPTY_HINTS[section]
	var is_powerups := section == Section.POWER_UPS
	empty_state.visible = not is_powerups
	powerup_list.visible = is_powerups
	if is_powerups:
		_refresh_powerup_cards()


## Monta 1 card por entrada do catálogo (D8): novo PowerUp = nova
## entrada, sem mexer nesta cena. Os cards nascem ocultos dentro da
## lista — quem revela é a seção POWER-UPS.
func _build_powerup_cards() -> void:
	for id in PowerUpCatalog.ids():
		var card := PowerUpCardScene.instantiate() as PowerUpCard
		powerup_list.add_child(card)
		card.setup(id)
		card.buy_pressed.connect(_on_card_buy_pressed)
		_cards[id] = card


func _refresh_powerup_cards() -> void:
	for id in _cards:
		(_cards[id] as PowerUpCard).refresh()


## Compra (docs/PLAN.md §4.4 / D4): transação em PowerUpPurchase —
## spend → add → credit se o add falhar. Sucesso atualiza pílula +
## card; recusa (saldo/falha de escrita) mostra o hint transitório.
func _on_card_buy_pressed(id: StringName) -> void:
	InterfaceSoundManager.pluck()
	var card := _cards.get(id) as PowerUpCard
	if PowerUpPurchase.buy(id):
		wallet.refresh()
		wallet.play_balance_pop()
		_refresh_powerup_cards()
	elif card != null:
		card.show_insufficient_hint()
