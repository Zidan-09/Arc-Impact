class_name LevelBuilder extends Node
## Transforma LevelDefinition em Nodes jogáveis (docs/plan.md, Etapa 7).
## Só CONCRETIZA a composição aprovada: instancia floors, structures,
## obstáculos e alvo rotacionado exatamente como os dados mandam. Não
## escolhe posições, não valida, não resolve. Limpa o grupo
## "level_spawned" antes (queue_free + 1 physics_frame para tirar os
## corpos antigos do espaço físico).
## Cenas dos obstáculos via MaterialRules.scene_for (fonte única com o
## SimulationWorld). Shards usam os fallbacks das cenas (padrão 5).
## A pose do canhão volta no resultado ("cannon_position",
## "cannon_scale") para `game.gd` aplicar — o canhão continua nó da
## cena, só posicionado/escalado pela composição.

const TARGET_SCENE := preload("res://components/gameplay/target/target.tscn")
const FLOOR_SCENE := preload("res://components/environment/floor/floor.tscn")
const STRUCTURE_SCENE := preload("res://components/environment/structure/Structure.tscn")
const BARRIER_SCENE := preload("res://components/environment/barrier/barrier.tscn")

const GROUND_Y := 670.0
const GROUND_FROM_X := 50.0
const GROUND_TO_X := 1250.0
const GROUND_SCALE := Vector2(0.2, 0.2)

## Contorno do mundo: barreira física que prende o disparo na fase.
## Duas laterais (`Barrier`, componente próprio com sprite neon visível
## e física bounce 1.0 / friction 0.0 — ricochete pleno, sem perda de
## energia) + topo (StaticBody2D invisível com a mesma física),
## posicionados POR FORA da arena, com a face interna das laterais
## alinhada às bordas da `barrier_rect` (arena expandida em
## `BARRIER_FLOOR_GAP_CELLS` células para cada lado — pelo menos 5
## posições livres entre o último `Floor` e o início da `Barrier`).
## O TOPO é a exceção: fica elevado até o limite que o tiro alcança com
## força máxima (ápice balístico `v²/2g` + `CEILING_MARGIN`), então arcos
## altos voam livres sem ricochetear no teto — só tiros além do envelope
## (impossíveis de alcançar jogando) o tocariam. A BASE é ABERTA de
## propósito: não há parede embaixo — o tiro que cai sai da fase e é
## descartado (kill embaixo da arena), sem ricochete no chão do mundo.
## Grupo próprio ("world_boundary") para o feedback de impacto da bala
## (`Bullet._impact_material` => metal) + "level_spawned" para o ciclo de
## vida (limpeza na troca de fase). As laterais são VISÍVEIS (sprite neon
## da `Barrier`); o topo segue invisível — fora do foco da câmera.
const BOUNDARY_GROUP := "world_boundary"
const BOUNDARY_THICKNESS := 100.0
## Distância mínima entre o limite do `Floor` e o início da `Barrier`,
## em CÉLULAS da grade (`GridState.CELL_SIZE`): pelo menos 5 posições
## livres de cada lado (5 * 64px = 320px na resolução atual). Em células
## (não em pixels) para valer a mesma distância física em qualquer
## resolução da grade e em qualquer dimensão de fase — sem coordenadas
## fixas. Conta em células discretas da matriz, exatamente como pedido.
const BARRIER_FLOOR_GAP_CELLS := 5
## Folga extra acima do ápice teórico do tiro máximo: cobre o raio da
## bala, o arredondamento da malha do solver e a diferença entre a boca
## real (escalada) e a do solver. Com ela, todo ápice válido passa pelo
## menos ~500px ABAIXO do teto — nenhum arco alto encosta lá em cima.
const CEILING_MARGIN := 500.0
## Quanto a boca do cano pode nascer ACIMA da posição do canhão, no pior
## caso (ângulo máximo). Boca = PIVOT_OFFSET + MUZZLE_OFFSET de `Cannon`
## rotacionados: |MUZZLE_OFFSET| (~363.2px) + |PIVOT| (2px). Constante
## local (sem referenciar `Cannon`) de propósito: `Cannon` referencia
## `Bullet`, que referencia `LevelBuilder` — importar `Cannon` aqui
## fecharia um ciclo entre os três scripts. O teto usa este teto
## conservador em vez da trigonometria exata (diferença de poucos px,
## irrelevante frente aos 500px de folga).
const MAX_MUZZLE_LIFT := 366.0


## Monta a fase em `world` (contêiner em (0,0): posição local == global).
## Retorna {"target", "obstacles": Array, "floors": Array,
## "structures": Array, "boundary": Node2D,
## "cannon_position": Vector2, "cannon_scale": ...}.
func build(world: Node2D, def: LevelDefinition) -> Dictionary:
	clear(world)
	await world.get_tree().physics_frame
	var obstacles: Array = []
	for obstacle in def.obstacles:
		if not MaterialRules.is_known(obstacle.kind):
			push_warning("LevelBuilder: kind '%s' ignorado." % String(obstacle.kind))
			continue
		var node := MaterialRules.scene_for(obstacle.kind).instantiate() as Node2D
		if node is Obstacle:
			(node as Obstacle).definition_id = obstacle.id
			(node as Obstacle).definition_kind = obstacle.kind
		node.position = obstacle.position
		node.rotation_degrees = obstacle.rotation_degrees
		node.scale = obstacle.scale
		node.add_to_group("level_spawned")
		world.add_child(node)
		obstacles.append(node)
	var structures: Array = []
	for structure in def.structures:
		var beam := STRUCTURE_SCENE.instantiate() as Node2D
		beam.position = structure.position
		beam.rotation_degrees = structure.rotation_degrees
		beam.scale = structure.scale
		beam.add_to_group("level_spawned")
		world.add_child(beam)
		structures.append(beam)
	var target: Target = null
	if def.target != null:
		target = TARGET_SCENE.instantiate() as Target
		target.position = def.target.position
		# Rotação funcional da composição (Etapa 7).
		target.rotation_degrees = def.target.rotation_degrees
		# Escala vem da fonte única (MaterialRules) e acompanha a
		# resolução da grade: mesma fração da célula em qualquer escala.
		target.scale = MaterialRules.target_scale()
		target.add_to_group("level_spawned")
		world.add_child(target)
	var floors := build_floor(world, def)
	var boundary := build_boundary(world, def)
	return {"target": target, "obstacles": obstacles, "floors": floors,
		"structures": structures, "boundary": boundary,
		"cannon_position": def.cannon_position,
		"cannon_scale": def.cannon_scale}


func clear(world: Node2D) -> void:
	for child in world.get_children():
		if child.is_in_group("level_spawned"):
			world.remove_child(child)
			child.queue_free()


## Piso da composição: cada FloorDefinition vira um tile. Sem floors na
## def (fase legada v1 / fallback ultimate), mantém a faixa plana legada.
func build_floor(world: Node2D, def: LevelDefinition) -> Array:
	if def.floors.is_empty():
		return build_ground(world)
	var floors: Array = []
	for floor in def.floors:
		var tile := FLOOR_SCENE.instantiate() as Node2D
		tile.position = floor.position
		tile.scale = floor.scale
		tile.add_to_group("level_spawned")
		world.add_child(tile)
		floors.append(tile)
	return floors


func build_ground(world: Node2D) -> Array:
	var floors: Array = []
	var x := GROUND_FROM_X
	while x <= GROUND_TO_X:
		var floor := FLOOR_SCENE.instantiate() as Node2D
		floor.position = Vector2(x, GROUND_Y)
		floor.scale = GROUND_SCALE
		floor.add_to_group("level_spawned")
		world.add_child(floor)
		floors.append(floor)
		x += 100.0
	return floors


## Contorno do mundo (ver consts acima): um Node2D com as laterais
## ESQUERDA/DIREITA como `Barrier` (sprite neon visível, física
## bounce 1.0 / friction 0.0) + TOPO como StaticBody2D invisível de
## `BOUNDARY_THICKNESS` px. SEM parede na base: embaixo é aberto — o
## tiro que cai sai da fase e é descartado pelo descarte abaixo da
## arena (ver `Bullet`), sem ricochete. Laterais têm a face interna
## alinhada às bordas da `barrier_rect` (arena expandida — ver
## `barrier_rect`): as `Barrier` começam pelo menos
## `BARRIER_FLOOR_GAP_CELLS` células após o último `Floor`
## (`world_bounds` == área exata da grade, então a borda da arena é o
## limite do `Floor`). O TOPO é elevado até `sky_rect` (ver
## `max_apex_lift`) para nenhum arco válido encostar lá em cima. O rebote
## vem do motor + CCD da bala, sem código de gameplay — `Barrier.hit()`
## é no-op intencional, então `Bullet` trata o impacto como metal
## (onomatopeia + SFX de metal, sem destruir nada).
static func boundary_rect(def: LevelDefinition) -> Rect2:
	var bounds := def.world_bounds
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		bounds = def.play_bounds
	return bounds


## Arena expandida só na HORIZONTAL para as laterais `Barrier`: mesmos
## `position.y`/`end.y` da arena, bordas laterais afastadas em
## `BARRIER_FLOOR_GAP_CELLS` células (`GridState.CELL_SIZE`) para cada
## lado. A conta é em células discretas da matriz — nunca em pixels
## arbitrários — e deriva das dimensões reais da def (sem coordenadas
## fixas), então vale para qualquer tamanho de fase e qualquer
## resolução. Como `world_bounds` == área exata da grade, a borda da
## arena é o limite do `Floor`: afastar a borda em N células garante N
## posições livres entre o último `Floor` e a face interna da `Barrier`.
static func barrier_rect(def: LevelDefinition) -> Rect2:
	var bounds := boundary_rect(def)
	var gap := float(BARRIER_FLOOR_GAP_CELLS) * GridState.CELL_SIZE
	return Rect2(
		bounds.position - Vector2(gap, 0.0),
		bounds.size + Vector2(gap * 2.0, 0.0)
	)


## Quanto o teto precisa subir acima do topo da arena para que nenhum
## tiro com força máxima o alcance: ápice balístico do tiro vertical
## (`v²/2g`, onde `v = speed * power_max`) + boca do cano no pior caso
## (`MAX_MUZZLE_LIFT`) + folga (`CEILING_MARGIN`). Fonte única da altura
## do teto — `build_boundary` e o solver (`GridLevelValidator.sample_arcs`)
## usam a mesma conta, então física e previsão concordam.
static func max_apex_lift(speed: float, power_max: float) -> float:
	var v := maxf(0.0, speed * power_max)
	var g := float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0))
	if g <= 0.0:
		g = 980.0
	return v * v / (2.0 * g) + MAX_MUZZLE_LIFT + CEILING_MARGIN


## Arena estendida só para cima: mesmos `position.x`/`end` da arena, topo
## em `arena.top - max_apex_lift(...)`. É o retângulo que o solver espelha
## (`GridLevelValidator._phase_wall_entry`) e onde a parede do topo é
## construída. As laterais ficam nas bordas da `barrier_rect` (não
## mais na arena): recebem o `gap` horizontal das `Barrier`. Embaixo é
## ABERTO — sem parede na base: o tiro que cai sai da fase (descarte
## abaixo da arena em `Bullet`), sem espelho no solver.
static func sky_rect_for(bounds: Rect2, speed: float, power_max: float) -> Rect2:
	var lift := max_apex_lift(speed, power_max)
	return Rect2(bounds.position - Vector2(0.0, lift), bounds.size + Vector2(0.0, lift))


## `sky_rect_for` sobre `barrier_rect(def)` (conveniência para o jogo;
## o solver usa `sky_rect_for` direto sobre a arena expandida — ver
## `GridLevelValidator.sample_arcs`).
static func sky_rect(def: LevelDefinition) -> Rect2:
	var bounds := barrier_rect(def)
	return sky_rect_for(bounds, def.base_shot_speed, def.power_max)


func build_boundary(world: Node2D, def: LevelDefinition) -> Node2D:
	var root := Node2D.new()
	root.name = "WorldBoundary"
	root.add_to_group("level_spawned")
	root.add_to_group(BOUNDARY_GROUP)
	var mat := PhysicsMaterial.new()
	mat.friction = 0.0
	mat.bounce = 1.0
	# Laterais afastadas da arena (barrier_rect): a face interna de cada
	# torre fica BARRIER_FLOOR_GAP_CELLS células após o último Floor.
	var arena := barrier_rect(def)
	# Céu: só o topo sobe (laterais ficam nas bordas expandidas; embaixo
	# é aberto — sem parede na base).
	var sky := sky_rect_for(arena, def.base_shot_speed, def.power_max)
	var half := BOUNDARY_THICKNESS * 0.5
	# Laterais: duas TORRES de `Barrier` (componente próprio, sprite neon
	# visível, física bounce 1.0 / friction 0.0 por construção, hit no-op
	# sem animação nem destruição). Cada peça tem o MESMO tamanho em mundo
	# que um tile do `Floor` (uma célula: `GridState.cell_scale_for` sobre
	# `Barrier.BASE_SIZE`), empilhada verticalmente do topo do céu até a
	# base — como uma pilha de Floor subindo, sem esticar nenhuma peça.
	var barrier_scale := GridState.cell_scale_for(Barrier.BASE_SIZE)
	var barrier_cells := int(ceil((arena.end.y - sky.position.y) / GridState.CELL_SIZE))
	barrier_cells = maxi(barrier_cells, 1)
	var side_centers_x := [arena.position.x, arena.end.x]
	for center_x in side_centers_x:
		for i in barrier_cells:
			var cell_top := sky.position.y + float(i) * GridState.CELL_SIZE
			var cell_center := Vector2(center_x, cell_top + GridState.CELL_SIZE * 0.5)
			var barrier := BARRIER_SCENE.instantiate() as Barrier
			barrier.position = cell_center
			barrier.scale = barrier_scale
			barrier.add_to_group("level_spawned")
			barrier.add_to_group(BOUNDARY_GROUP)
			root.add_child(barrier)
	# Só o TOPO: face interna no topo do céu (nenhum tiro válido alcança).
	# SEM parede na base — embaixo é aberto: o tiro que cai sai da fase
	# e o descarte abaixo da arena (`Bullet` fora dos limites) o remove.
	var top := StaticBody2D.new()
	top.physics_material_override = mat
	top.position = Vector2(arena.get_center().x, sky.position.y - half)
	top.add_to_group("level_spawned")
	top.add_to_group(BOUNDARY_GROUP)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(arena.size.x, BOUNDARY_THICKNESS)
	shape.shape = rect
	top.add_child(shape)
	root.add_child(top)
	world.add_child(root)
	return root
