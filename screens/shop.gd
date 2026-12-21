extends Control

## Tela da loja — estrutura visual e navegação entre as cinco seções.
## Etapa atual: apenas interface. Não há produtos, preços ou transações;
## cada seção exibe o estado vazio "EM BREVE". A arquitetura de compras
## (moedas do jogo / dinheiro real) está planejada em docs/PLAN.md (§7) e
## será implementada em etapa futura — a tela não conversa com nenhum
## sistema de pagamento hoje.

const HOME_SCENE := "res://screens/home.tscn"
## Caminho desta cena, para quem abre a loja (botão da home, pílula, probe).
const SHOP_SCENE := "res://screens/shop.tscn"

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
@onready var empty_hint: Label = $Content/Margin/Body/EmptyState/EmptyHint
@onready var tabs: Array[Button] = [
	$Tabs/Skins,
	$Tabs/PowerUps,
	$Tabs/Upgrades,
	$Tabs/Coins,
	$Tabs/NoAds,
]


func _ready() -> void:
	back_button.pressed.connect(_on_back_pressed)
	wallet.shop_pressed.connect(_on_wallet_shop_pressed)
	for i in tabs.size():
		tabs[i].pressed.connect(_on_tab_pressed.bind(i))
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
## depender do caminho de sinal do ButtonGroup.
func _select_section(section: int) -> void:
	for i in tabs.size():
		tabs[i].set_pressed_no_signal(i == section)
	section_title.text = SECTION_TITLES[section]
	empty_hint.text = EMPTY_HINTS[section]
