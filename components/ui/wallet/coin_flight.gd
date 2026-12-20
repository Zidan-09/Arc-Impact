class_name CoinFlight
extends Control
## Voo de moedas do popup de vitória até a carteira (topo-central).
##
## Overlay full-rect com mouse_filter = IGNORE (nunca bloqueia os botões
## do popup) e uma POOL fixa de sprites criada no `_ready` — zero
## add_child no momento da vitória (padrão Android, como o prewarm do
## BulletTrail). A quantidade visual é independente do valor concedido:
## prioriza fluidez sobre correspondência literal (docs/PLAN.md §7).
##
## O saldo já foi persistido pelo CoinWallet antes de qualquer voo —
## esta animação é só apresentação. `arrived` é o gatilho para o
## WalletControl.refresh(); interrupções (stop/ocultar cena) simplesmente
## matam os tweens, que são vinculados a este nó.

signal arrived

const COIN_ICON := preload("res://assets/sprite/coin/coin.png")

## Tamanho da pool (sprites escondidos entre os voos).
const COIN_COUNT := 8
const COIN_SIZE := 40.0
## Moedas visuais por voo: 6 para recompensas pequenas, até 8 para as
## grandes — nunca menos de 6 (a fila precisa parecer uma recompensa).
const COINS_MIN := 6
## Intervalo entre as moedas (escalonamento da fila).
const STAGGER := 0.06
## Pausa antes do primeiro movimento (deixa as estrelas terminarem).
const GRACE_DELAY := 0.25
const ENTRY_TIME := 0.2
const RISE_TIME := 0.45
const FALL_TIME := 0.45
const FADE_TIME := 0.15
## Altura do arco (subida até o ponto médio).
const ARC_LIFT := 140.0

var _coins: Array[TextureRect] = []
var _tweens: Array[Tween] = []


func _ready() -> void:
	# Assim como o popup, voa mesmo com a árvore pausada (pausa durante
	# a vitória não congela a fila nem deixa moedas órfãs na tela).
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in COIN_COUNT:
		var coin := TextureRect.new()
		coin.texture = COIN_ICON
		coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		coin.custom_minimum_size = Vector2(COIN_SIZE, COIN_SIZE)
		coin.size = Vector2(COIN_SIZE, COIN_SIZE)
		# Pivot no centro: o pop de escala cresce do meio, não do canto.
		coin.pivot_offset = Vector2(COIN_SIZE, COIN_SIZE) * 0.5
		coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		coin.visible = false
		add_child(coin)
		_coins.append(coin)


## Solta a fila de moedas de `from_rect` (área do popup) até `target`
## (centro da carteira). `granted` só ajusta quantas moedas aparecem —
## nunca o saldo. Chamar com granted <= 0 não anima nada.
func play(granted: int, from_rect: Rect2, target: Vector2) -> void:
	stop()
	if granted <= 0 or _coins.is_empty():
		return
	var count := clampi(COINS_MIN + granted / 25, COINS_MIN, COIN_COUNT)
	var end := target - Vector2(COIN_SIZE, COIN_SIZE) * 0.5
	for i in count:
		var coin := _coins[i]
		# Ponto de partida aleatório no terço superior do painel: as
		# moedas nascem "de dentro" da recompensa, não na borda exata.
		var start := from_rect.position + Vector2(
			randf_range(from_rect.size.x * 0.2, from_rect.size.x * 0.8),
			randf_range(from_rect.size.y * 0.1, from_rect.size.y * 0.4),
		)
		coin.position = start - Vector2(COIN_SIZE, COIN_SIZE) * 0.5
		coin.visible = true
		coin.modulate = Color.WHITE
		coin.scale = Vector2.ONE * 0.6
		# Arco em duas fases: subida desacelerada até o ponto médio
		# levantado, descida acelerada até a carteira.
		var mid := coin.position.lerp(end, 0.5) + Vector2(0.0, -ARC_LIFT)
		var tween := create_tween()
		_tweens.append(tween)
		tween.tween_interval(GRACE_DELAY + i * STAGGER)
		tween.tween_property(coin, "scale", Vector2.ONE, ENTRY_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(coin, "position", mid, RISE_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(coin, "position", end, FALL_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_property(coin, "modulate:a", 0.0, FADE_TIME)
		tween.tween_callback(_hide_coin.bind(coin))
	# Chegada da última moeda (mesma conta do último tween) → saldo.
	var master := create_tween()
	_tweens.append(master)
	master.tween_interval(GRACE_DELAY + (count - 1) * STAGGER \
		+ ENTRY_TIME + RISE_TIME + FALL_TIME + FADE_TIME)
	master.tween_callback(_on_arrived)


## Corta o voo em andamento (interrupção: troca de tela, pause, retry).
## Os tweens são vinculados a este nó e morrem junto — nada órfão.
func stop() -> void:
	for tween in _tweens:
		if tween != null and tween.is_valid():
			tween.kill()
	_tweens.clear()
	for coin in _coins:
		_hide_coin(coin)


func _hide_coin(coin: TextureRect) -> void:
	if not is_instance_valid(coin):
		return
	coin.visible = false
	coin.modulate = Color.WHITE
	coin.scale = Vector2.ONE


func _on_arrived() -> void:
	arrived.emit()
