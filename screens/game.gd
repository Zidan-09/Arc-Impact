extends Control

const END_DELAY := 8.0
const DEFAULT_SEED := 1
## Tela de fases (mapa de progressão) aberta pelo botão do popup de pausa.
const LEVELS_SCENE := "res://screens/levels.tscn"
## Loja aberta pela pílula de moedas durante a recompensa da vitória.
const ShopScript := preload("res://screens/shop.gd")
const ScoreTrackerScript := preload("res://components/systems/score/score_tracker.gd")
const ScoreProfileScript := preload("res://components/systems/score/score_profile.gd")
const ScoreProfileFactoryScript := preload("res://components/systems/score/score_profile_factory.gd")
const ScoreProgressStoreScript := preload("res://components/systems/score/score_progress_store.gd")
const CoinWalletScript := preload("res://components/systems/wallet/coin_wallet.gd")
const PowerUpStoreScript := preload("res://components/systems/powerups/powerup_store.gd")

## Grupos transitórios da fase: projéteis, rastros, shards e onomatopeias
## de impacto. Nenhum pode sobreviver à troca de fase — uma bala/shard
## da fase antiga continuaria na árvore e na física, interagindo com a
## nova fase, e um texto solto flutuaria sobre a nova fase.
const TRANSIENT_GROUPS: Array[String] = ["bullets", "bullet_trails", "shards", "impact_texts"]

## Duração dos fades do véu (só a animação de revelação/cobertura;
## o término da transição depende da conclusão real do carregamento).
const VEIL_COVER_TIME := 0.25
const VEIL_REVEAL_TIME := 0.5

signal level_initialized(ok: bool)

## Estado explícito da inicialização da partida. Controla o véu de
## entrada: a Game nasce coberta (véu opaco no topo da cena, ver
## game.tscn `EntryVeil`) e o véu só abre DEPOIS que geração +
## montagem + prewarm terminaram. Sem delays artificiais — a espera é
## a conclusão real das etapas.
enum LoadState { IDLE, COVERING, GENERATING, BUILDING, PREWARMING, REVEALING, READY, FAILED }
var load_state: LoadState = LoadState.IDLE

## Fase a iniciar no próximo `_ready` (0 = usar o progresso salvo).
## Definida pela tela Levels antes de trocar de cena; consumida (zerada)
## no `_ready`. Estático de propósito: o script fica em cache no
## ResourceLoader, então o valor sobrevive à troca de cena sem criar um
## mecanismo de estado paralelo.
static var requested_level := 0

## Cena para a qual o popup "Home" retorna. Permite que quem entrou no
## jogo pela tela Levels volte para ela, preservando a navegação.
static var return_scene := "res://screens/home.tscn"

## Modo Sandbox (PLAN §5.3/§9): quando ativo e `sandbox_def != null`, o
## jogo monta a def customizada direto, sem chamar o gerador procedural,
## e a vitória nunca escreve no save. Branch isolado — o caminho
## procedural cai no `else` idêntico ao atual.
static var sandbox_mode := false
static var sandbox_def: LevelDefinition = null
static var sandbox_name := ""
static var sandbox_return_scene := "res://screens/sandbox_editor.tscn"
## Id da fase sandbox em teste (o editor restaura o rascunho dela).
static var sandbox_editor_id := ""

@onready var world_area: Control = $WorldArea
@onready var world: Node2D = $WorldArea/World
@onready var level_node: Node2D = $WorldArea/World/Level
@onready var cannon: Cannon = $WorldArea/World/Cannon
@onready var game_camera: GameCamera = $WorldArea/World/GameCamera
@onready var world_hit_area: Control = $UILayer/WorldHitArea
@onready var hud = $UILayer/Hud
@onready var power_slider = $UILayer/Hud/Controls/PowerSlider
@onready var fire_button: TextureButton = $UILayer/Hud/Controls/FireButton
@onready var victory_popup = $UILayer/LevelCompletePopup
@onready var wallet = $UILayer/Wallet
@onready var coin_flight = $UILayer/CoinFlight
@onready var entry_veil_layer: CanvasLayer = $EntryVeil
@onready var entry_veil: ColorRect = $EntryVeil/Veil

var builder: LevelBuilder
var current_def: LevelDefinition = null
var current_target: Target = null
var level_number := 1
var current_seed := DEFAULT_SEED
var ammo_total := 0
var ammo_left := 0
var game_over := true
var won := false
var score_tracker = null

var _loading := false
var _awaiting_end := false
var _end_timer := 0.0
var _is_paused := false
var _dragging_angle := false
var _panning := false
## PowerUp "Resistência" ativo na fase atual. Variável de INSTÂNCIA
## (não static): destruída junto com a cena na troca de tela e zerada
## em todos os pontos de rebuild, então é impossível vazar estado entre
## fases ou consumir duas vezes por transição (docs/PLAN.md D5/D10).
var _powerup_resistance_active := false
# Pivô do gesto atual (posição onde o toque/clique começou). Usado só no
# modo ARC (semicírculo): o giro do dedo ao redor deste ponto vira o delta
# do canhão via SettingsManager.aim_delta_arc().
var _aim_pivot := Vector2.ZERO
var _veil_tween: Tween = null
# Toques ativos (index -> posição) para pan/pinça com 2 dedos.
var _touch_points: Dictionary = {}
var _has_touch_centroid := false
var _last_touch_centroid := Vector2.ZERO
var _last_pinch_distance := 0.0


func _ready() -> void:
	# Véu de entrada: a cena nasce COBERTA (EntryVeil opaco no tscn).
	# Reforça por código antes de qualquer trabalho pesado: o primeiro
	# frame renderizado nunca expõe canhão temporário, controles ou
	# fase parcial — tudo acontece atrás do véu.
	load_state = LoadState.COVERING
	_veil_show_instant()
	fire_button.focus_mode = Control.FOCUS_NONE
	fire_button.pressed.connect(shoot)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	# A câmera enquadra o mundo na área jogável (WorldHitArea), que já
	# desconta a coluna de controles da UI — sem isso a fase era enquadrada
	# pela viewport inteira e ficava parcialmente atrás dos controles em
	# várias proporções de tela.
	game_camera.set_view_area(world_hit_area)
	cannon.bullet_container = level_node
	cannon.bullet_fired.connect(_on_bullet_fired)
	cannon.current_power = power_slider.power
	power_slider.power_changed.connect(_on_power_changed)
	victory_popup.home_pressed.connect(_on_popup_home)
	victory_popup.retry_pressed.connect(_on_popup_retry)
	victory_popup.next_pressed.connect(_on_popup_next)
	victory_popup.levels_pressed.connect(_on_popup_levels)
	victory_popup.process_mode = Node.PROCESS_MODE_ALWAYS
	# Voo de moedas da vitória: fim das estrelas dispara o voo; a
	# chegada atualiza a carteira; sair de vista corta e sincroniza.
	victory_popup.star_animation_finished.connect(_on_star_animation_finished)
	victory_popup.popup_hidden.connect(_on_popup_hidden)
	coin_flight.arrived.connect(_on_coin_flight_arrived)
	# Pílula visível só durante a recompensa: toque abre a loja (§5.3).
	wallet.shop_pressed.connect(_on_wallet_shop_pressed)
	hud.pause_pressed.connect(_on_pause_pressed)
	# Ativação de PowerUp: o HUD só encaminha o sinal — as guards, o
	# consumo e a aplicação ficam no handler abaixo, que é o dono do
	# estado da fase (docs/PLAN.md fluxo 4.1 / D7).
	hud.powerup_activated.connect(_on_powerup_activated)
	builder = LevelBuilder.new()
	add_child(builder)
	# Progresso persistente antes da primeira geração: evita gerar a
	# fase 1 para depois substituir — a fase inicial já nasce correta.
	var progress: Dictionary = SaveManager.load_progress()
	level_number = int(progress["level"])
	current_seed = int(progress["seed"])
	# Seleção vinda da tela Levels: inicia exatamente a fase escolhida,
	# com a seed derivada da mesma regra de progressão (+1 por fase) e
	# ancorada no save — mesma (seed, versão, fase) => mesma fase.
	if requested_level > 0:
		level_number = requested_level
		current_seed = SaveManager.seed_for_level(
			requested_level, int(progress["level"]), int(progress["seed"])
		)
		requested_level = 0
	if sandbox_mode and sandbox_def != null:
		_load_sandbox_def()
		return
	load_level(current_seed, level_number)


func load_level(seed_value: int, new_level_number: int) -> void:
	if _loading:
		return
	_loading = true
	_is_paused = false
	get_tree().paused = false
	game_over = true
	won = false
	_awaiting_end = false
	_end_timer = 0.0
	# Gestos da fase anterior não atravessam a transição.
	_touch_points.clear()
	_has_touch_centroid = false
	_last_pinch_distance = 0.0
	_dragging_angle = false
	_panning = false
	ammo_total = 0
	ammo_left = 0
	current_def = null
	current_target = null
	level_number = new_level_number
	current_seed = seed_value
	victory_popup.visible = false
	_reset_powerup_state()
	# Cada fase começa com o botão liberado: um cooldown da fase anterior
	# (retry/next logo após o último tiro) não pode travar o início.
	fire_button.reset_cooldown()
	# Cobertura da transição (só em reloads: na primeira entrada a cena
	# já nasce coberta pelo véu opaco do tscn + _ready). Fecha rápido
	# ANTES de destruir a fase antiga, para nenhum frame parcial vazar.
	if load_state == LoadState.READY or load_state == LoadState.FAILED:
		load_state = LoadState.COVERING
		await _veil_fade_to(1.0, VEIL_COVER_TIME)
		if not is_inside_tree():
			return
	else:
		_veil_show_instant()
	_clear_transient_elements()
	# SFX da fase anterior: nenhum impacto sonoro atravessa a troca de
	# fase (nenhum recurso de áudio permanece ativo indevidamente). Os
	# recursos em si já são compartilhados (preload no gerenciador) —
	# aqui param apenas as vozes em reprodução.
	var sound_manager := ImpactSoundManager.current
	if sound_manager != null:
		sound_manager.stop_all()
	# Deixa o véu pintar um frame antes do trabalho pesado: a geração
	# síncrona pode bloquear algumas centenas de ms e o primeiro frame
	# precisa já estar coberto.
	load_state = LoadState.GENERATING
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var result := FastLevelGenerator.generate(seed_value, level_number)
	var def: LevelDefinition = result.get("def")
	if def == null:
		push_error("Game: geração da fase %d falhou (sem def)." % new_level_number)
		await _fail_load()
		return
	if bool(result.get("fallback_used", false)):
		push_warning("Game: fallback usado (%s)." % str(result.get("log")))
	await _mount_def(def, new_level_number, false)
	if not is_inside_tree():
		return
	if load_state == LoadState.FAILED:
		return


## Execução Sandbox: monta `sandbox_def` direto, sem gerador procedural.
## Chamada uma vez no `_ready` quando o modo está ativo; o retry recarrega
## a mesma def via `_reload_sandbox()`.
func _load_sandbox_def() -> void:
	if _loading:
		return
	_loading = true
	_is_paused = false
	# A Game-sandbox nasce coberta como a procedural (mesmo véu).
	load_state = LoadState.COVERING
	_veil_show_instant()
	get_tree().paused = false
	game_over = true
	won = false
	_awaiting_end = false
	_end_timer = 0.0
	_touch_points.clear()
	_has_touch_centroid = false
	_last_pinch_distance = 0.0
	_dragging_angle = false
	_panning = false
	ammo_total = 0
	ammo_left = 0
	current_def = null
	current_target = null
	victory_popup.visible = false
	fire_button.reset_cooldown()
	await get_tree().process_frame
	if not is_inside_tree():
		_loading = false
		return
	var def: LevelDefinition = sandbox_def
	if def == null:
		push_error("Game: modo sandbox sem def (sandbox_def nula).")
		await _fail_load()
		return
	await _mount_def(def, 0, true)


## Monta uma def já resolvida (procedural ou sandbox): build + pose +
## câmera + prewarm + HUD + revelação. Extração sem mudança de ordem —
## o caminho procedural chama com `is_sandbox=false`, idêntico ao antes.
func _mount_def(def: LevelDefinition, new_level_number: int, is_sandbox: bool) -> void:
	load_state = LoadState.BUILDING
	var built := await builder.build(level_node, def)
	if not is_inside_tree():
		return
	if built.is_empty() or not built.has("cannon_position"):
		push_error("Game: montagem da fase %d falhou." % new_level_number)
		await _fail_load()
		return
	current_def = def
	var profile = def.score_profile
	if profile == null:
		var archetype: StringName = def.composition_tags[0] if not def.composition_tags.is_empty() else &"bunker"
		profile = ScoreProfileFactoryScript.for_level(archetype, def.ammo, is_sandbox)
	score_tracker = ScoreTrackerScript.new(profile)
	score_tracker.score_changed.connect(_on_score_changed)
	hud.set_score(0)
	# Pose do canhão pela composição (Etapa 7): altura variável sobre o
	# apoio do Floor; a bala reescala junto via apply_cannon_scale.
	# Aplicada AQUI, ainda atrás do véu — quando ele abrir, o canhão
	# já nasce na pose definitiva, sem teleporte visível.
	cannon.position = built["cannon_position"]
	cannon.scale = built["cannon_scale"]
	ammo_total = def.ammo
	ammo_left = def.ammo
	current_target = built["target"] as Target
	for obstacle in built.get("obstacles", []):
		if obstacle is Obstacle:
			(obstacle as Obstacle).destroyed.connect(_on_obstacle_destroyed)
	if current_target != null:
		current_target.target_hit.connect(_on_target_hit)
	_update_camera_bounds()
	# Pico de performance do primeiro disparo: a fase carrega sem nenhuma
	# luz 2D, e os pipelines de renderização "com luz" do renderer só são
	# compilados quando a primeira luz entra no viewport — acontecia no
	# primeiro tiro da fase (congelamento; bem pior no celular). O
	# prewarm instancia o rastro real no ponto de nascimento da primeira
	# bala, com a luz em energy 0 (contribuição aditiva nula, invisível),
	# deixa o frame renderizar (compilação em cache) e o remove. Física,
	# efeitos e aparência dos disparos ficam intactos.
	load_state = LoadState.PREWARMING
	var muzzle_origin: Vector2 = cannon.get_muzzle_state()["origin"]
	await BulletTrail.prewarm(level_node, muzzle_origin)
	if not is_inside_tree():
		return
	if is_sandbox:
		if not sandbox_name.strip_edges().is_empty():
			hud.set_custom_title(sandbox_name)
		else:
			hud.set_custom_title("Personalizada")
	else:
		hud.set_level(level_number)
	hud.set_ammo(ammo_total, ammo_left)
	# Painel de PowerUps: campanha mostra, fase personalizada esconde
	# (D6 camada 1 — o handler de ativação re-verifica o critério na
	# camada 2). Releitura do inventário na fonte única antes da
	# revelação: a contagem exibida nunca é cópia velha.
	hud.set_powerup_panel_visible(not is_sandbox)
	if not is_sandbox:
		hud.refresh_powerups()
	# Revelação: SÓ começa depois que tudo acima concluiu. O fade é só
	# a animação de saída — nenhum timer artificial segura a partida;
	# se o carregamento demorar, o véu opaco espera até aqui.
	load_state = LoadState.REVEALING
	await _veil_fade_to(0.0, VEIL_REVEAL_TIME)
	if not is_inside_tree():
		return
	load_state = LoadState.READY
	game_over = false
	_loading = false
	level_initialized.emit(true)


## true quando a partida está pronta e revelada (input liberado).
## Usado pelo slider de força, que mora na UI e recebe gui_input mesmo
## atrás do véu — sem esse gate, o arraste começaria sobre o canhão
## temporário.
func is_play_ready() -> bool:
	return load_state == LoadState.READY and not _loading and not game_over


## Falha de inicialização: nunca prende o jogador no véu preto.
## Revela a cena, libera o estado e oferece o retry via popup de
## derrota (mesmo caminho de "sem munição").
func _fail_load() -> void:
	load_state = LoadState.FAILED
	_loading = false
	game_over = true
	_reset_powerup_state()
	# Sem fase montada não há PowerUp a usar; o próximo _mount_def
	# (retry) volta a mostrar o painel conforme o contexto.
	hud.set_powerup_panel_visible(false)
	hud.set_level(level_number)
	hud.set_ammo(0, 0)
	await _veil_fade_to(0.0, VEIL_REVEAL_TIME)
	if not is_inside_tree():
		return
	victory_popup.show_defeat_popup(0, 0)
	level_initialized.emit(false)


## Cobre instantaneamente (sem animação): usado na entrada da cena,
## onde o véu do tscn já nasce opaco e o código só reforça antes de
## qualquer trabalho pesado.
func _veil_show_instant() -> void:
	if _veil_tween != null and _veil_tween.is_valid():
		_veil_tween.kill()
	_veil_tween = null
	if is_instance_valid(entry_veil_layer):
		entry_veil_layer.visible = true
	if is_instance_valid(entry_veil):
		entry_veil.visible = true
		entry_veil.modulate.a = 1.0


## Anima o véu até `target_alpha` e só retorna ao fim da animação.
## É a animação de transição — o GATE é a conclusão real do load
## (o reveal só é chamado com a fase pronta). Sem create_timer:
## o tempo aqui é o do tween de fade, não uma espera artificial.
func _veil_fade_to(target_alpha: float, duration: float) -> void:
	if not is_instance_valid(entry_veil) or not is_instance_valid(entry_veil_layer):
		return
	if _veil_tween != null and _veil_tween.is_valid():
		_veil_tween.kill()
	entry_veil_layer.visible = true
	entry_veil.visible = true
	_veil_tween = create_tween()
	_veil_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_veil_tween.tween_property(entry_veil, "modulate:a", target_alpha, duration)
	await _veil_tween.finished
	_veil_tween = null
	if target_alpha <= 0.0:
		entry_veil.visible = false
		entry_veil_layer.visible = false
	else:
		entry_veil.modulate.a = 1.0


## Remove da árvore e libera TODOS os elementos transitórios da fase
## anterior (balas, rastros e shards). `remove_child` tira o corpo do
## mundo físico imediatamente (mesmo padrão de LevelBuilder.clear) e
## `queue_free` garante a exclusão no flush do frame. Precisa rodar ANTES
## de builder.build() instanciar a nova fase: os elementos da fase nova
## só são criados após um physics_frame de folga, então nada da fase
## antiga sobrevive para colidir, rotear hit() ou rodar lógica contra
## eles. Falta aqui era o vazamento de shards: eles não pertenciam a
## nenhum grupo e só morriam pelo lifetime de 3s.
func _clear_transient_elements() -> void:
	for group in TRANSIENT_GROUPS:
		for node in get_tree().get_nodes_in_group(group):
			var parent := node.get_parent()
			if parent != null:
				parent.remove_child(node)
			node.queue_free()


func shoot() -> void:
	# Cooldown: durante os 2 s qualquer tentativa é ignorada, seja qual for
	# o meio de acionamento (toque, clique ou atalho futuro) — é o único
	# caminho até cannon.shoot().
	if fire_button.is_on_cooldown():
		return
	if game_over or _loading or _is_paused:
		return
	# Véu de entrada: sem disparos antes da fase pronta e revelada.
	if load_state != LoadState.READY:
		return
	if ammo_left <= 0:
		return
	ammo_left -= 1
	cannon.shoot(power_slider.power)
	# Cooldown só começa porque o disparo foi aceito (munição já descontada).
	fire_button.begin_cooldown()
	_end_timer = 0.0
	_awaiting_end = ammo_left <= 0
	hud.set_ammo(ammo_total, ammo_left)


func _physics_process(delta: float) -> void:
	_cull_fallen_bullets()
	if not _awaiting_end or won or game_over:
		return
	_end_timer += delta
	var bullets := get_tree().get_nodes_in_group("bullets")
	if bullets.is_empty() or _end_timer >= END_DELAY:
		_defeat()


## Base aberta (sem parede embaixo): o tiro que cai abaixo da arena
## saiu da fase e é descartado aqui — sem ele, a bala cairia para
## sempre e o turno nunca terminaria. Roda todo tick (não só no fim
## do turno) para nenhum projétil perdido sobreviver à fase.
func _cull_fallen_bullets() -> void:
	if current_def == null or _loading:
		return
	var kill_y := LevelBuilder.barrier_rect(current_def).end.y + 300.0
	for node in get_tree().get_nodes_in_group("bullets"):
		if node is Node2D and (node as Node2D).global_position.y > kill_y:
			if node.has_method("del_bullet"):
				# Limpeza, não destruição de gameplay: `lethal = false`
				# (D2) descarta a bala mesmo com Resistência ativa —
				# sem isso ela cairia para sempre e a derrota (que
				# espera o grupo `bullets` esvaziar) causaria soft-lock.
				node.call("del_bullet", false, Vector2.INF, false)


func _on_target_hit(_body: Bullet) -> void:
	if game_over or won:
		return
	won = true
	game_over = true
	_awaiting_end = false
	var result = _close_score_victory()
	if sandbox_mode and sandbox_def != null:
		# Sandbox NUNCA escreve no save (PLAN §3/§15): vitória de teste
		# não avança campanha, não aparece no mapa.
		victory_popup.show_sandbox_result(result)
		return
	# Persiste imediatamente na vitória (antes de qualquer transição):
	# fechar o jogo aqui não pode perder o avanço. Vitória numa fase
	# antiga (replay pela tela Levels) vira no-op: o SaveManager nunca
	# regride o progresso máximo já gravado.
	SaveManager.save_progress(level_number + 1, current_seed + 1)
	var record := ScoreProgressStoreScript.record_best(level_number, result.total_score, result.stars)
	# Concessão de moedas no momento da vitória (antes do popup): o saldo
	# é persistido mesmo se o jogo fechar no meio da animação e a
	# recompensa é idempotente (só o delta inédito, ver CoinWallet).
	var coins_granted := CoinWalletScript.claim_victory(level_number, result.stars)
	# Contexto REWARD da cápsula (regras de visibilidade centralizadas no
	# WalletControl): granted == 0 (rejogabilidade/derrota/sandbox) mantém
	# a cápsula oculta na partida.
	if coins_granted > 0:
		wallet.play_reward_granted(coins_granted)
	victory_popup.show_result(result, record, coins_granted)


func _defeat() -> void:
	game_over = true
	_awaiting_end = false
	var result = _close_score_defeat()
	victory_popup.show_defeat_result(result)


func _on_bullet_fired(bullet: Bullet) -> void:
	if score_tracker != null and is_instance_valid(bullet):
		bullet.ricochet_confirmed.connect(_on_bullet_ricochet)
	# Proteção herdada por TODO disparo novo enquanto o PowerUp estiver
	# ativo na fase. `bullet_fired` é emitido logo após o add_child e
	# ANTES de `linear_velocity` ser aplicada (cannon.shoot), então não
	# existe janela de frame em que a bala nasce sem proteção.
	if _powerup_resistance_active and is_instance_valid(bullet):
		bullet.enable_resistance()


## Zera o estado de PowerUps da fase atual: flag desligada + espelho
## visual limpo (slots sem "usado", inventário relido — D5/D10) e
## nenhuma unidade é reembolsada: o consumo já feito é definitivo, o
## jogador pode ativar de novo na nova tentativa consumindo OUTRA
## unidade (ativação deliberada, não duplicação — docs/PLAN.md D5/D10).
func _reset_powerup_state() -> void:
	_powerup_resistance_active = false
	if is_instance_valid(hud):
		hud.reset_powerups()


## Fluxo de ativação completo (docs/PLAN.md 4.1): o painel emite sem
## validar — todas as guards e o consumo moram aqui. Cada guard cobre
## um vazamento distinto: sandbox, transição/pré-revelação, fim de
## partida, re-ativação e desync de inventário.
func _on_powerup_activated(id: StringName) -> void:
	# 1. Fase personalizada nunca consume (D6 camada 2 — defesa em
	#    profundidade: a camada 1 já esconde o painel em _mount_def).
	if sandbox_mode and sandbox_def != null:
		return
	# 2. Só com a fase pronta, sem carregamento e sem pausa.
	if load_state != LoadState.READY or _loading or _is_paused:
		return
	# 3. Partida já decidida (derrota/vitória): popup cobre a UI.
	if game_over or won:
		return
	# 4. Anti-duplicação: uma ativação por fase. O estado é o flag de
	#    instância — sem static, nada sobrevive à troca de cena.
	if _powerup_resistance_active:
		return
	# 5. Consumo transacional: false = sem unidade OU falha de escrita
	#    (nenhum estado parcial). Só re-sincroniza o painel com o
	#    inventário real — desync defensivo, nada é aplicado.
	if not PowerUpStoreScript.consume(id):
		hud.refresh_powerups()
		return
	# 6-8. Só DEPOIS do consumo confirmado: flag ligada, balas já
	#       vivas protegidas (as futuras herdam pelo hook
	#       _on_bullet_fired) e slot no estado "usado" (pop + som).
	_powerup_resistance_active = true
	_apply_resistance()
	hud.set_powerup_activated(id)


## Aplica a proteção a TODAS as balas já vivas do grupo — chamado no
## momento da ativação (balas existentes); as futuras herdam pelo hook
## em `_on_bullet_fired`. Ponto único de chamada do efeito: é onde um
## segundo efeito de PowerUp entraria, sem tocar no handler.
func _apply_resistance() -> void:
	if not _powerup_resistance_active:
		return
	for node in get_tree().get_nodes_in_group("bullets"):
		if node is Bullet:
			(node as Bullet).enable_resistance()


func _on_bullet_ricochet(bullet: Bullet, surface: Node, surface_kind: StringName, physics_frame: int) -> void:
	if score_tracker != null and is_instance_valid(bullet) and is_instance_valid(surface):
		score_tracker.record_ricochet(bullet.get_instance_id(), surface.get_instance_id(), surface_kind, physics_frame)


func _on_obstacle_destroyed(obstacle_id: String, kind: StringName) -> void:
	if score_tracker != null:
		score_tracker.record_destroyed(obstacle_id, kind)


func _on_score_changed(score: int) -> void:
	hud.set_score(score)


func _close_score_victory():
	if score_tracker == null:
		score_tracker = ScoreTrackerScript.new(ScoreProfileScript.new())
	return score_tracker.close_victory(ammo_total, ammo_left)


func _close_score_defeat():
	if score_tracker == null:
		score_tracker = ScoreTrackerScript.new(ScoreProfileScript.new())
	return score_tracker.close_defeat(ammo_total, ammo_left)


func _on_power_changed(value: float) -> void:
	cannon.set_power(value)


## Fim da animação de estrelas do popup: solta a fila de moedas da
## recompensa do popup até a carteira (topo). granted == 0 — rejogabilidade
## sem conquista inédita — não anima nada.
func _on_star_animation_finished() -> void:
	if victory_popup.coins_granted <= 0:
		return
	coin_flight.play(
		victory_popup.coins_granted,
		victory_popup.panel.get_global_rect(),
		wallet.get_global_rect().get_center(),
	)


## Chegada das moedas: só agora o saldo EXIBIDO acompanha o persistido.
## A concessão em si já foi gravada na vitória (CoinWallet) — isto é
## pura apresentação. `complete_reward` faz refresh + pop e agenda a
## saída automática da cápsula após o delay configurado.
func _on_coin_flight_arrived() -> void:
	wallet.complete_reward()


## Popup saiu de vista (retry/next recarregam a fase no mesmo nó, pausa,
## troca de tela): corta qualquer voo em andamento e a recompensa em
## exibição — sem a animação o saldo segue correto (cancel_reward
## sincroniza o label e esconde a cápsula).
func _on_popup_hidden() -> void:
	coin_flight.stop()
	wallet.cancel_reward()


func _on_popup_home() -> void:
	_is_paused = false
	get_tree().paused = false
	# Sandbox volta ao editor (PLAN §4/§5.3), não à home procedural.
	if _leave_sandbox():
		return
	# Retorno à tela de origem (home ou Levels, guardado em `return_scene`).
	# Nada aqui escreve no save: o progresso permanece intacto.
	get_tree().change_scene_to_file(return_scene)


## Pílula de moedas tocada durante a recompensa: abre a loja na seção
## Moedas (mesmo contrato da pílula na home — §2.3/§5.3). A cena do jogo
## morre por inteiro na troca (popup, voo e cápsula liberados junto); só
## o estado de pausa é limpo. A loja retorna à home — sem back-stack
## (PLAN D8). A pílula nunca fica visível em sandbox (vitória sandbox
## não concede moedas), então não há estado sandbox a desfazer aqui.
func _on_wallet_shop_pressed() -> void:
	_is_paused = false
	get_tree().paused = false
	ShopScript.requested_section = ShopScript.Section.COINS
	get_tree().change_scene_to_file(ShopScript.SHOP_SCENE)


## Limpa o estado sandbox e devolve true quando é para navegar ao editor.
## Usado pelos botões Home/Levels do popup durante o teste.
func _leave_sandbox() -> bool:
	if not (sandbox_mode and sandbox_def != null):
		return false
	if not sandbox_editor_id.is_empty():
		SandboxEditorState.editing_id = sandbox_editor_id
	var back := sandbox_return_scene
	sandbox_mode = false
	sandbox_def = null
	sandbox_name = ""
	sandbox_editor_id = ""
	get_tree().change_scene_to_file(back)
	return true


func _on_popup_retry() -> void:
	_is_paused = false
	get_tree().paused = false
	if sandbox_mode and sandbox_def != null:
		_reload_sandbox()
		return
	load_level(current_seed, level_number)


## Retry no teste sandbox: recarrega a MESMA def (sem regenerar).
func _reload_sandbox() -> void:
	if _loading:
		return
	_loading = true
	_is_paused = false
	get_tree().paused = false
	game_over = true
	won = false
	_awaiting_end = false
	_end_timer = 0.0
	_touch_points.clear()
	_has_touch_centroid = false
	_last_pinch_distance = 0.0
	_dragging_angle = false
	_panning = false
	ammo_total = 0
	ammo_left = 0
	current_def = null
	current_target = null
	victory_popup.visible = false
	_reset_powerup_state()
	fire_button.reset_cooldown()
	if load_state == LoadState.READY or load_state == LoadState.FAILED:
		load_state = LoadState.COVERING
		await _veil_fade_to(1.0, VEIL_COVER_TIME)
		if not is_inside_tree():
			return
	else:
		_veil_show_instant()
	_clear_transient_elements()
	var sound_manager := ImpactSoundManager.current
	if sound_manager != null:
		sound_manager.stop_all()
	load_state = LoadState.GENERATING
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await _mount_def(sandbox_def, 0, true)


## Botão "Fases" do popup de pausa: abre o mapa de progressão. Só troca
## de cena — o progresso salvo permanece intacto (a tela Levels apenas
## lê o save). A árvore é despausada antes da troca para que a cena nova
## já entre rodando.
func _on_popup_levels() -> void:
	_is_paused = false
	get_tree().paused = false
	# Sandbox: o botão "Fases" do pause volta ao editor (PLAN §4).
	if _leave_sandbox():
		return
	get_tree().change_scene_to_file(LEVELS_SCENE)


func _on_popup_next() -> void:
	if _is_paused:
		resume_game()
		return
	if sandbox_mode:
		# Sem "Próxima" no teste (popup já oculta o botão; guarda extra).
		return
	# Redundância intencional: a vitória já salvou, mas a transição
	# garante o progresso mesmo que o sinal de vitória tenha sido
	# perdido. É no-op quando nada mudou ou quando a fase é anterior ao
	# progresso máximo (replay: o save só aceita avanços).
	SaveManager.save_progress(level_number + 1, current_seed + 1)
	load_level(current_seed + 1, level_number + 1)


func _on_pause_pressed() -> void:
	if _loading or _is_paused:
		return
	# Véu de entrada: sem pausa antes da fase pronta e revelada.
	if load_state != LoadState.READY:
		return
	if game_over or won:
		return
	if victory_popup.visible:
		return
	_is_paused = true
	get_tree().paused = true
	var current_score = score_tracker.result.total_score if score_tracker != null else 0
	victory_popup.show_pause_popup(current_score, ammo_left, sandbox_mode and sandbox_def != null)


func resume_game() -> void:
	if not _is_paused:
		return
	_is_paused = false
	victory_popup.visible = false
	get_tree().paused = false


func _input(event: InputEvent) -> void:
	if _is_paused:
		return
	# _input só limpa estado de gestos (nunca inicia ação): roda sempre,
	# inclusive atrás do véu, para nenhum release se perder na transição.
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_dragging_angle = false
		elif (event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE) and not event.pressed:
			_panning = false
	elif event is InputEventScreenTouch:
		if not event.pressed:
			_touch_points.erase(event.index)
			if _touch_points.size() < 2:
				_has_touch_centroid = false
				_last_pinch_distance = 0.0
			if event.index == 0:
				_dragging_angle = false


func _unhandled_input(event: InputEvent) -> void:
	if _is_paused:
		return
	# Véu de entrada: mira/pan/zoom só depois da fase pronta E revelada.
	# Sem isso, o jogador arrastaria a mira sobre o canhão temporário e
	# o ângulo vazaria para a fase real — o "teleporte" voltaria.
	if load_state != LoadState.READY:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging_angle = event.pressed and _press_in_world(event.position)
			if event.pressed and _dragging_angle:
				_panning = false
				_aim_pivot = event.position
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			game_camera.zoom_step_in()
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			game_camera.zoom_step_out()
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			# Pan: botão esquerdo segue exclusivo da mira (§6). Pan e mira
			# nunca ficam ativos ao mesmo tempo.
			if event.pressed and _press_in_world(event.position):
				if event.double_click:
					_reset_camera_view()
				else:
					_panning = true
					_dragging_angle = false
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and (_panning or _dragging_angle):
		if _panning:
			game_camera.pan_by(-event.relative)
		elif SettingsManager.get_control_type() == SettingsManager.CONTROL_ARC:
			# Semicírculo: o giro do cursor ao redor do ponto onde o
			# clique começou vira o delta do canhão.
			var from_pos: Vector2 = event.position - event.relative
			cannon.rotate_cannon(SettingsManager.aim_delta_arc(from_pos, event.position, _aim_pivot))
		else:
			# Vertical / horizontal (inclui inversão do eixo Y): só a
			# interpretação da entrada passa pelo hub; a física nunca
			# é tocada.
			cannon.rotate_cannon(SettingsManager.angle_input(event.relative))
	elif event is InputEventScreenTouch:
		if event.index == 0:
			_dragging_angle = event.pressed and _press_in_world(event.position)
			if event.pressed:
				_touch_points[event.index] = event.position
				if _dragging_angle:
					_aim_pivot = event.position
					_cancel_touch_camera()
		else:
			if event.pressed:
				# Segundo dedo: sai da mira e entra em modo câmera (pan/pinça).
				_touch_points[event.index] = event.position
				_dragging_angle = false
				_begin_touch_camera()
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if _touch_points.has(event.index) and _touch_points.size() >= 2:
			_touch_points[event.index] = event.position
			_update_touch_camera()
		elif event.index == 0 and _dragging_angle:
			if SettingsManager.get_control_type() == SettingsManager.CONTROL_ARC:
				var drag_from: Vector2 = event.position - event.relative
				cannon.rotate_cannon(SettingsManager.aim_delta_arc(drag_from, event.position, _aim_pivot))
			else:
				cannon.rotate_cannon(SettingsManager.angle_input(event.relative))
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_EQUAL or event.keycode == KEY_KP_ADD:
			game_camera.zoom_step_in()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_MINUS or event.keycode == KEY_KP_SUBTRACT:
			game_camera.zoom_step_out()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_R:
			_reset_camera_view()
			get_viewport().set_input_as_handled()


## Região jogável em coordenadas de viewport. Usa `WorldHitArea`, um Control
## invisível dentro de `UILayer` (CanvasLayer, imune à câmera) com a mesma
## geometria do `WorldArea`. O `WorldArea` não serve para isso: por estar no
## canvas padrão, seu `get_global_transform_with_canvas()` inclui a câmera e
## o teste derivaria junto com o pan/zoom.
func _press_in_world(viewport_pos: Vector2) -> bool:
	var local: Vector2 = world_hit_area.get_global_transform_with_canvas().affine_inverse() * viewport_pos
	return Rect2(Vector2.ZERO, world_hit_area.size).has_point(local)


## Centroide dos toques ativos (modo câmera com 2 dedos).
func _touch_centroid() -> Vector2:
	var sum := Vector2.ZERO
	for key in _touch_points:
		sum += _touch_points[key] as Vector2
	return sum / float(maxi(_touch_points.size(), 1))


func _begin_touch_camera() -> void:
	if _touch_points.size() < 2:
		return
	_last_touch_centroid = _touch_centroid()
	_has_touch_centroid = true
	_last_pinch_distance = _touch_span()


func _cancel_touch_camera() -> void:
	_has_touch_centroid = false
	_last_pinch_distance = 0.0


func _update_touch_camera() -> void:
	if _touch_points.size() < 2:
		return
	var centroid := _touch_centroid()
	if _has_touch_centroid:
		game_camera.pan_by(-(centroid - _last_touch_centroid))
	_last_touch_centroid = centroid
	_has_touch_centroid = true
	# Pinça: zoom relativo ancorado no centroide (ordem: zoom -> âncora -> clamp,
	# resolvida dentro de `zoom_by_factor_at_screen_point` + `_process`).
	var span := _touch_span()
	if _last_pinch_distance > 0.0 and span > 0.0:
		game_camera.zoom_by_factor_at_screen_point(span / _last_pinch_distance, centroid)
	_last_pinch_distance = span


## Distância entre os dois primeiros toques (span da pinça).
func _touch_span() -> float:
	var keys := _touch_points.keys()
	if keys.size() < 2:
		return 0.0
	return (_touch_points[keys[0]] as Vector2).distance_to(_touch_points[keys[1]] as Vector2)


## Informa à câmera os limites da fase atual e reenquadra no ponto médio
## canhão↔alvo (docs/plan.md §10). Fallback para `play_bounds` em defs
## antigas/degeneradas.
func _update_camera_bounds() -> void:
	if not is_instance_valid(game_camera) or current_def == null:
		return
	var bounds := current_def.world_bounds
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		bounds = current_def.play_bounds
	game_camera.set_bounds(bounds)
	_reset_camera_view()


## Volta ao enquadramento inicial canhão↔alvo (tecla R, duplo-clique com
## botão direito, toda troca de fase).
func _reset_camera_view() -> void:
	if not is_instance_valid(game_camera):
		return
	if current_target != null:
		game_camera.reset_view(cannon.position, current_target.position)
	elif current_def != null:
		game_camera.reset_view(cannon.position)
	else:
		game_camera.reset_view()


func _on_viewport_size_changed() -> void:
	if is_instance_valid(game_camera):
		game_camera.refresh()
