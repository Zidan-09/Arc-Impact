extends SceneTree
## Regressão: o espinho (SpikeObstacle) destrói a bala SÓ nas pontas
## (5 polígonos triangulares), nunca na placa de base, sobrevive ao
## impacto (indestrutível) e funciona em qualquer velocidade (sem
## tunelamento — a detecção é o raio de `_swept_check`, que varre o
## segmento INTEIRO do tick, + `body_entered` do HitBox p/ rasa).
##
## Cada cenário monta o espinho REAL (spikeObstacle.tscn, escala da
## célula como o LevelBuilder) e a bala REAL (bullet.tscn, escala 0.16):
##  - ponta a 2000/6000/400 px/s => bala ANIQUILADA (freed);
##  - descida pela faixa da PLACA (espinho p/ direita, x=-30) => bala
##    SOBREVIVE (a placa não tem colisão — só os triângulos);
##  - rasante em que o CENTRO passa ao lado mas o círculo morde o
##    triângulo => bala morre (via body_entered do HitBox);
##  - espinho pendurado (180°) com bala subindo => morre (rotação
##    altera a colisão);
##  - espinho NUNCA é destruídoo nem solta shards próprios e continua
##    letal num segundo disparo — mas a BALA estilhaça em BallShard ao
##    morrer (del_bullet(shatter)); fragmentos próprios do esinho = 0.
##
## Roda headless, sem framework:
##   godot --headless --path . -s res://components/gameplay/obstacles/spike/tests/spike_impact_test.gd

const BULLET_SCENE: PackedScene = preload("res://components/gameplay/bullet/bullet.tscn")
const SPIKE_SCENE: PackedScene = preload("res://components/gameplay/obstacles/spike/spikeObstacle.tscn")

const CELL := 64.0
const SPIKE_W := 616.0 # MaterialRules.base_size(KIND_SPIKE)
const SPIKE_H := 570.0
const CANNON_SCALE := 0.16
const FAST_SPEED := 2000.0 # shots/game.tscn base_shot_speed
const HIGH_SPEED := 6000.0
const MID_SPEED := 400.0 # passo ~6.7px < raio 9.23: corpo p/ corpo
const SPAWN_HEIGHT := 150.0
# Geometria da ponta central (T3) e da placa, em px de mundo após a
# escala da célula (medida em tests/probes/_probe_spike_fit.gd):
# triângulos y ∈ [-31.9, +17.07], placa y ∈ [+17.07, +31.9].
const TRI_LEFT_X := -17.07 # borda esquerda da faixa de triângulos (90°)

var _failures := 0
var _world: Node2D


func _initialize() -> void:
	_run_all()


func _run_all() -> void:
	# 1. Ponta central, velocidade de jogo: morre (raio + corpo).
	await _case_tip_kill("ponta, %d px/s" % int(FAST_SPEED), FAST_SPEED, 0.0)
	# 2. Altíssima velocidade (100px/tick): sem tunelamento.
	await _case_tip_kill("ponta, %d px/s" % int(HIGH_SPEED), HIGH_SPEED, 0.0)
	# 3. Baixa velocidade: passo < raio — o raio do centro não alcança
	#    a face sozinho; o contato do corpo completa a detecção.
	await _case_tip_kill("ponta, %d px/s" % int(MID_SPEED), MID_SPEED, 0.0)
	# 4. Placa NÃO colide: tiro horizontal na faixa da placa sobrevive.
	await _case_plate_pass("placa, tiro horizontal 2000 px/s")
	# 5. Rasante: centro fora do triângulo, círculo morde => morre.
	await _case_graze("rasante no canto, %d px/s" % int(MID_SPEED))
	# 6. Espinho pendurado (180°): bala subindo morre na ponta.
	await _case_upward("pendurado, %d px/s" % int(FAST_SPEED))
	# 7. Indestrutível: sobrevive, sem shards, letal de novo.
	await _case_spike_survives("sobrevive e segue letal")

	if _failures == 0:
		print("SPIKE_IMPACT_TEST: PASS")
	else:
		printerr("SPIKE_IMPACT_TEST: FAIL (%d checagens falharam)" % _failures)
	quit(_failures)


## Espinho UP em (0,0); bala cai verticalmente sobre `offset_x` com
## `speed` => bala liberada (del_bullet) e espinho intacto.
func _case_tip_kill(msg: String, speed: float, offset_x: float) -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var spike := _make_spike(Vector2.ZERO, 0.0)
	var bullet := await _spawn_bullet(
		Vector2(offset_x, -SPAWN_HEIGHT), Vector2(0.0, speed))
	for i in 240:
		await physics_frame
		if not is_instance_valid(bullet):
			break
	_check(not is_instance_valid(bullet),
		"%s => bala aniquilada na ponta" % msg)
	_check(is_instance_valid(spike),
		"%s => espinho intacto após o impacto" % msg)
	_check(_foreign_shard_count() == 0,
		"%s => espinho não soltou shards próprios (%d)" % [msg, _foreign_shard_count()])
	_check(_ball_shard_count() > 0,
		"%s => bala estilhaçou em fragmentos (%d)" % [msg, _ball_shard_count()])
	_teardown()


## Espinho UP em (0,0): a placa é a faixa y ∈ [17.07, 31.9] e NÃO tem
## colisão (os 5 triângulos terminam em y=17.07). Uma bala que entra na
## placa pela lateral, na altura da placa, atravessa VIVA — prova de que
## só as pontas matam, a base não.
func _case_plate_pass(msg: String) -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var spike := _make_spike(Vector2.ZERO, 0.0)
	# Tiro horizontal na altura da placa (y=25), vindo da esquerda.
	var bullet := await _spawn_bullet(
		Vector2(-160.0, 25.0), Vector2(2000.0, 0.0))
	var crossed := false
	for i in 120:
		await physics_frame
		if not is_instance_valid(bullet):
			break
		if bullet.global_position.x > 160.0:
			crossed = true
			break
	_check(crossed and is_instance_valid(bullet),
		"%s => bala cruzou a placa viva (x=%s)" % [
			msg, str(bullet.global_position.x) if is_instance_valid(bullet) else "mortа"])
	_check(is_instance_valid(spike), "%s => espinho intacto" % msg)
	_teardown()


## Espinho UP; bala desce LENTAMENTE em x=-38: o CENTRO fica à esquerda
## de todos os triângulos (raio do roteador perde), mas o círculo (raio
## 9.23) morde a base do triângulo esquerdo (x=-32 em y=17) => o
## `body_entered` do HitBox completa a detecção e mata. Velocidade baixa
## p/ o overlap ser registrado em passo discreto (sem tunelar a área).
func _case_graze(msg: String) -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var spike := _make_spike(Vector2.ZERO, 0.0)
	var bullet := await _spawn_bullet(
		Vector2(-38.0, -SPAWN_HEIGHT), Vector2(0.0, MID_SPEED))
	for i in 240:
		await physics_frame
		if not is_instance_valid(bullet):
			break
	_check(not is_instance_valid(bullet),
		"%s => bala morreu no contato do círculo (via HitBox)" % msg)
	_check(is_instance_valid(spike), "%s => espinho intacto" % msg)
	_teardown()


## Espinho DOWN (180°): pontas apontam para baixo. Bala SOBRE do
## centro para cima morre na ponta — a rotação altera a colisão.
func _case_upward(msg: String) -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var spike := _make_spike(Vector2.ZERO, 180.0)
	var bullet := await _spawn_bullet(
		Vector2(0.0, SPAWN_HEIGHT), Vector2(0.0, -FAST_SPEED))
	for i in 240:
		await physics_frame
		if not is_instance_valid(bullet):
			break
	_check(not is_instance_valid(bullet),
		"%s => bala subindo morreu na ponta" % msg)
	_check(is_instance_valid(spike), "%s => espinho intacto" % msg)
	_teardown()


## Dois disparos seguidos na ponta: espinho continua vivo e letal
## (indestrutível, sem notify_destroyed, sem shards).
func _case_spike_survives(msg: String) -> void:
	_teardown()
	_world = Node2D.new()
	root.add_child(_world)
	var spike := _make_spike(Vector2.ZERO, 0.0)
	var first := await _spawn_bullet(Vector2(0.0, -SPAWN_HEIGHT), Vector2(0.0, FAST_SPEED))
	for i in 120:
		await physics_frame
		if not is_instance_valid(first):
			break
	_check(not is_instance_valid(first), "%s => 1º disparo morreu" % msg)
	_check(is_instance_valid(spike), "%s => espinho vivo após 1º" % msg)
	var second := await _spawn_bullet(Vector2(0.0, -SPAWN_HEIGHT), Vector2(0.0, FAST_SPEED))
	for i in 120:
		await physics_frame
		if not is_instance_valid(second):
			break
	_check(not is_instance_valid(second), "%s => 2º disparo morreu (segue letal)" % msg)
	_check(is_instance_valid(spike), "%s => espinho vivo após 2º" % msg)
	_check(_foreign_shard_count() == 0,
		"%s => nenhum shard próprio do esinho na troca (%d)" % [msg, _foreign_shard_count()])
	_check(_ball_shard_count() >= 11,
		"%s => disparos estilhaçaram a bala em fragmentos (%d)" % [msg, _ball_shard_count()])
	_teardown()


## Espinho real na escala exata do LevelBuilder (cell_scale_for), com a
## rotação da orientação (0/90/180 = UP/RIGHT/DOWN).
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
	bullet.apply_cannon_scale(Vector2(CANNON_SCALE, CANNON_SCALE))
	bullet.linear_velocity = vel
	# deferred: o _ready da bala cria o trail no pai (padrão do
	# stone_impact_test.gd).
	_world.add_child.call_deferred(bullet)
	await physics_frame
	return bullet


## Shards que NÃO são fragmentos da bala: o esinho próprio nunca solta
## nenhum (indestrutível) — qualquer shard estranho seria regressão.
func _foreign_shard_count() -> int:
	var n := 0
	for s in get_nodes_in_group("shards"):
		if not (s is BallShard):
			n += 1
	return n


## Fragmentos da bala gerados por del_bullet(shatter) no impacto.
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
