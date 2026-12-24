extends SceneTree
## Regressão do efeito Indestrutível / PowerUp Resistência
## (docs/PLAN.md D1/D2):
##  - sem resistência: `del_bullet(shatter)` mata e estilhaça (baseline);
##  - com resistência: `del_bullet(lethal=true)` NÃO mata, não estilhaça
##    e a bala segue viva;
##  - `del_bullet(..., lethal=false)` mata MESMO com resistência (é o
##    caminho de vitória/limpeza — D2);
##  - `enable_resistance()` é idempotente e troca o sprite preservando
##    o tamanho renderizado;
##  - integração com o espinho REAL: sem resistência a ponta mata e a
##    bala estilhaça (regressão); com resistência a bala atravessa viva,
##    sem shards, e o espinho permanece intacto.
##
## Roda headless, sem framework:
##   godot --headless --path . -s res://components/gameplay/bullet/tests/resistance_test.gd

const BULLET_SCENE: PackedScene = preload("res://components/gameplay/bullet/bullet.tscn")
const SPIKE_SCENE: PackedScene = preload("res://components/gameplay/obstacles/spike/spikeObstacle.tscn")
const RESISTANT_SPRITE: Texture2D = preload("res://assets/sprite/powerups/indestructible/ball.png")

const CELL := 64.0
const SPIKE_W := 616.0 # MaterialRules.base_size(KIND_SPIKE)
const SPIKE_H := 570.0
const CANNON_SCALE := 0.16
const FAST_SPEED := 2000.0 # shots/game.tscn base_shot_speed
const SPAWN_HEIGHT := 150.0

var _failures := 0
var _world: Node2D


func _initialize() -> void:
	_run_all()


func _run_all() -> void:
	await _case_baseline_kill()
	await _case_resistance_blocks_del()
	await _case_cleanup_kills_despite_resistance()
	await _case_sprite_swap()
	await _case_spike_kills_without_resistance()
	await _case_spike_pass_with_resistance()

	if _failures == 0:
		print("RESISTANCE_TEST: PASS")
	else:
		printerr("RESISTANCE_TEST: FAIL (%d checagens falharam)" % _failures)
	quit(_failures)


## Baseline: sem proteção a destruição letal funciona como sempre.
func _case_baseline_kill() -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var bullet := await _spawn_bullet(Vector2.ZERO, Vector2.ZERO)
	bullet.del_bullet(true, Vector2.ZERO)
	_check(bullet.is_broken, "baseline: del_bullet(shatter) marca is_broken")
	await physics_frame
	await physics_frame
	_check(not is_instance_valid(bullet), "baseline: bala liberada")
	_check(_ball_shard_count() > 0, "baseline: estilhaçou em fragmentos (%d)" % _ball_shard_count())
	_teardown()


## Com proteção: a destrução letal (espinho) é bloqueada — bala viva,
## sem shards, flag ligada.
func _case_resistance_blocks_del() -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var bullet := await _spawn_bullet(Vector2.ZERO, Vector2.ZERO)
	bullet.enable_resistance()
	bullet.del_bullet(true, Vector2.ZERO)
	_check(bullet.is_broken == false, "resistência: del_bullet(shatter) NÃO mata")
	await physics_frame
	await physics_frame
	_check(is_instance_valid(bullet), "resistência: bala segue viva")
	_check(not bullet.is_broken, "resistência: is_broken continua false")
	_check(_ball_shard_count() == 0, "resistência: nenhum shard (%d)" % _ball_shard_count())
	_teardown()


## Caminho de limpeza/vitória (lethal = false) remove a bala mesmo com a
## proteção ativa — sem isso a vitória deixaria a bala voando e o cull
## causaria soft-lock na derrota (D2).
func _case_cleanup_kills_despite_resistance() -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var bullet := await _spawn_bullet(Vector2.ZERO, Vector2.ZERO)
	bullet.enable_resistance()
	bullet.del_bullet(false, Vector2.INF, false)
	_check(bullet.is_broken, "limpeza: del_bullet(lethal=false) mata com resistência")
	await physics_frame
	await physics_frame
	_check(not is_instance_valid(bullet), "limpeza: bala liberada")
	_check(_ball_shard_count() == 0, "limpeza: sem shards (não é estilhaço)")
	_teardown()


## Troca de sprite idempotente, preservando o tamanho renderizado
## (textura nova é 1024² contra 500² da original — §6 do plano).
func _case_sprite_swap() -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var bullet := await _spawn_bullet(Vector2.ZERO, Vector2.ZERO)
	var sprite := bullet.get_node("Sprite2D") as Sprite2D
	var before := sprite.texture.get_size() * sprite.scale
	_check(sprite.texture != RESISTANT_SPRITE, "sprite: nasce com a textura original")
	bullet.enable_resistance()
	_check(bullet.resistance_active, "flag: resistance_active ligada")
	_check(sprite.texture == RESISTANT_SPRITE, "sprite: textura trocada")
	var after := sprite.texture.get_size() * sprite.scale
	_check(is_equal_approx(before.x, after.x) and is_equal_approx(before.y, after.y),
		"sprite: tamanho renderizado preservado (antes %s / depois %s)" % [str(before), str(after)])
	# Idempotência: segunda chamada não muda nada (nem escala acumula).
	bullet.enable_resistance()
	_check(sprite.texture == RESISTANT_SPRITE, "idempotente: textura estável na 2ª chamada")
	var twice := sprite.texture.get_size() * sprite.scale
	_check(is_equal_approx(after.x, twice.x) and is_equal_approx(after.y, twice.y),
		"idempotente: escala estável na 2ª chamada")
	_check(bullet.resistance_active, "idempotente: flag segue ligada")
	_teardown()


## Espinho real sem proteção: ponta mata e a bala estilhaça (regressão
## do caminho destrutivo — prova que o guard não mudou o default).
func _case_spike_kills_without_resistance() -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var spike := _make_spike(Vector2.ZERO, 0.0)
	var bullet := await _spawn_bullet(
		Vector2(0.0, -SPAWN_HEIGHT), Vector2(0.0, FAST_SPEED))
	for i in 240:
		await physics_frame
		if not is_instance_valid(bullet):
			break
	_check(not is_instance_valid(bullet), "espinho sem resistência: bala morreu")
	_check(_ball_shard_count() > 0, "espinho sem resistência: estilhaçou (%d)" % _ball_shard_count())
	_check(is_instance_valid(spike), "espinho sem resistência: espinho intacto")
	_teardown()


## Mesma queda COM proteção: a bala atravessa a ponta viva, sem shards e
## sem destruir o espinho (a raiz do espinho não tem shape, então não há
## ricochete possível — só o passo letal é bloqueado).
func _case_spike_pass_with_resistance() -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var spike := _make_spike(Vector2.ZERO, 0.0)
	var bullet := await _spawn_bullet(
		Vector2(0.0, -SPAWN_HEIGHT), Vector2(0.0, FAST_SPEED))
	bullet.enable_resistance()
	var passed := false
	for i in 240:
		await physics_frame
		if not is_instance_valid(bullet):
			break
		if bullet.global_position.y > 120.0:
			passed = true
			break
	_check(passed and is_instance_valid(bullet),
		"espinho com resistência: bala atravessou viva (y=%s)" % (
			str(bullet.global_position.y) if is_instance_valid(bullet) else "mortа"))
	_check(_ball_shard_count() == 0,
		"espinho com resistência: nenhum shard (%d)" % _ball_shard_count())
	_check(is_instance_valid(spike), "espinho com resistência: espinho intacto")
	_teardown()


## Espinho real na escala exata do LevelBuilder (cell_scale_for), com a
## rotação da orientação (0/90/180 = UP/RIGHT/DOWN) — mesmo helper do
## spike_impact_test.gd.
func _make_spike(pos: Vector2, rotation_deg: float) -> SpikeObstacle:
	var spike := SPIKE_SCENE.instantiate() as SpikeObstacle
	spike.position = pos
	spike.rotation_degrees = rotation_deg
	spike.scale = Vector2(CELL / SPIKE_W, CELL / SPIKE_H)
	_world.add_child(spike)
	return spike


func _spawn_bullet(pos: Vector2, vel: Vector2) -> Bullet:
	var bullet := BULLET_SCENE.instantiate() as Bullet
	bullet.position = pos
	# Mesma ordem de produção: escala do canhão ANTES de entrar na árvore
	# (Cannon.shoot chama apply_cannon_scale antes de emitir bullet_fired).
	bullet.apply_cannon_scale(Vector2(CANNON_SCALE, CANNON_SCALE))
	# deferred: o _ready da bala cria o trail no pai (padrão do
	# spike_impact_test.gd). O message queue só é flushado DEPOIS do
	# physics_frame (medido em tests/probes/_probe_dbg_shards), então
	# espera a bala entrar de fato na árvore — com o pai nulo,
	# `del_bullet(shatter)` aborta o spawn adiado dos shards.
	_world.add_child.call_deferred(bullet)
	for i in 8:
		await physics_frame
		if is_instance_valid(bullet) and bullet.get_parent() != null:
			break
	# Velocidade aplicada DEPOIS do add_child, como em Cannon.shoot —
	# o corpo físico já existe na árvore.
	if is_instance_valid(bullet):
		bullet.linear_velocity = vel
	return bullet


## Fragmentos da bala (BallShard) gerados por del_bullet(shatter).
func _ball_shard_count() -> int:
	var n := 0
	for s in get_nodes_in_group("shards"):
		if s is BallShard:
			n += 1
	return n


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("  [FAIL] " + msg)
	else:
		print("  [ok] " + msg)


func _teardown() -> void:
	if is_instance_valid(_world):
		_world.queue_free()
		_world = null
	await physics_frame
