class_name WalletControl
extends HBoxContainer
## Carteira de moedas do jogador: ícone (`coin.png`) + saldo, no topo da
## home e da partida (mesmo componente nas duas telas — posição canônica
## "topo-central"). Apenas apresentação: a única fonte de saldo é o
## CoinWallet, lido em `refresh()`; nenhum signal global de saldo.
##
## `mouse_filter = IGNORE` em todos os nós: a carteira nunca rouba
## toque/mira — precedente do HUD e do impact_text.

const CoinWalletScript := preload("res://components/systems/wallet/coin_wallet.gd")

@onready var coin_icon: TextureRect = $CoinIcon
@onready var balance_label: Label = $Balance

## Pop de escala em andamento (morto para não empilhar recepções).
var _pop: Tween = null


func _ready() -> void:
	refresh()


## Relê o saldo persistido. Chamado ao entrar na tela e quando o voo de
## moedas termina (a home é recarregada a cada retorno; na partida,
## game.gd chama explicitamente após `CoinFlight.arrived`).
func refresh() -> void:
	balance_label.text = str(CoinWalletScript.balance())


## Pop de recebimento: escala volta a 1.0 com overshoot — mesma curva
## (TRANS_BACK/EASE_OUT) do preenchimento das estrelas no popup.
func play_balance_pop() -> void:
	if _pop != null:
		_pop.kill()
	pivot_offset = size * 0.5
	scale = Vector2.ONE * 1.3
	_pop = create_tween()
	_pop.tween_property(self, "scale", Vector2.ONE, 0.3) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
