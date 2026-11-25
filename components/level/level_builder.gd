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

const TARGET_SCENE := preload("res://components/target/target.tscn")
const FLOOR_SCENE := preload("res://components/floor/floor.tscn")
const STRUCTURE_SCENE := preload("res://components/structure/Structure.tscn")

const GROUND_Y := 670.0
const GROUND_FROM_X := 50.0
const GROUND_TO_X := 1250.0
const GROUND_SCALE := Vector2(0.2, 0.2)

## Contorno do mundo: barreira física invisível que prende o disparo na
## fase. Quatro paredes (esquerda/direita/topo/base) com a física do metal
## (PhysicsMaterial bounce 1.0 / friction 0.0 — ricochete pleno, sem perda
## de energia) posicionadas POR FORA de `world_bounds`, com a face interna
## das laterais/base alinhada às bordas. O TOPO é a exceção: fica elevado
## até o limite que o tiro alcança com força máxima (ápice balístico
## `v²/2g` + `CEILING_MARGIN`), então arcos altos voam livres sem
## ricochetear no teto — só tiros além do envelope (impossíveis de
## alcançar jogando) o tocariam. É o que permite fases com ricochetes
## longos e arcos altos: em vez de escapar para o vazio, a bala rebate
## nas laterais/base e volta ao jogo.
## Grupo próprio ("world_boundary") para o feedback de impacto da bala
## (`Bullet._impact_material` => metal) + "level_spawned" para o ciclo de
## vida (limpeza na troca de fase). Sem sprite: invisível de propósito —
## o rebote acontece fora da arena enquadrada pela câmera.
const BOUNDARY_GROUP := "world_boundary"
const BOUNDARY_THICKNESS := 100.0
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


## Contorno do mundo (ver consts acima): um Node2D invisível com 4
## StaticBody2D filhos (esquerda/direita/topo/base) de `BOUNDARY_THICKNESS`
## px. Laterais e base têm a face interna alinhada às bordas da arena
## (`boundary_rect`: `world_bounds` com fallback para `play_bounds`, mesmo
## critério da câmera em `game.gd`); o TOPO é elevado até `sky_rect` (ver
## `max_apex_lift`) para nenhum arco válido encostar lá em cima. Física de
## metal (bounce 1.0 / friction 0.0): o rebote vem do motor + CCD da bala,
## sem código de gameplay — a peça não tem hit(), então `Bullet` trata o
## impacto como metal (onomatopeia + SFX de metal, sem destruir nada).
static func boundary_rect(def: LevelDefinition) -> Rect2:
	var bounds := def.world_bounds
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		bounds = def.play_bounds
	return bounds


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
## construída — laterais/base continuam nas bordas da arena.
static func sky_rect_for(bounds: Rect2, speed: float, power_max: float) -> Rect2:
	var lift := max_apex_lift(speed, power_max)
	return Rect2(bounds.position - Vector2(0.0, lift), bounds.size + Vector2(0.0, lift))


## `sky_rect_for` sobre `boundary_rect(def)` (conveniência para o jogo;
## o solver usa `sky_rect_for` direto sobre `GridState.phase_bounds()`).
static func sky_rect(def: LevelDefinition) -> Rect2:
	var bounds := boundary_rect(def)
	return sky_rect_for(bounds, def.base_shot_speed, def.power_max)


func build_boundary(world: Node2D, def: LevelDefinition) -> Node2D:
	var root := Node2D.new()
	root.name = "WorldBoundary"
	root.add_to_group("level_spawned")
	root.add_to_group(BOUNDARY_GROUP)
	var mat := PhysicsMaterial.new()
	mat.friction = 0.0
	mat.bounce = 1.0
	var bounds := boundary_rect(def)
	# Céu: só o topo sobe (laterais/base ficam nas bordas da arena).
	var sky := sky_rect_for(bounds, def.base_shot_speed, def.power_max)
	var half := BOUNDARY_THICKNESS * 0.5
	var side_center_y := (sky.position.y + bounds.end.y) * 0.5
	var side_height := (bounds.end.y - sky.position.y) + BOUNDARY_THICKNESS * 2.0
	var walls := [
		# Esquerda: face interna na borda, do topo do céu à base.
		[Vector2(bounds.position.x - half, side_center_y),
			Vector2(BOUNDARY_THICKNESS, side_height)],
		# Direita: espelho.
		[Vector2(bounds.end.x + half, side_center_y),
			Vector2(BOUNDARY_THICKNESS, side_height)],
		# Topo: face interna no topo do céu (nenhum tiro válido alcança).
		[Vector2(bounds.get_center().x, sky.position.y - half),
			Vector2(bounds.size.x, BOUNDARY_THICKNESS)],
		# Base: face interna na borda de baixo (rebote real).
		[Vector2(bounds.get_center().x, bounds.end.y + half),
			Vector2(bounds.size.x, BOUNDARY_THICKNESS)],
	]
	for wall in walls:
		var body := StaticBody2D.new()
		body.physics_material_override = mat
		body.position = wall[0]
		body.add_to_group("level_spawned")
		body.add_to_group(BOUNDARY_GROUP)
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = wall[1]
		shape.shape = rect
		body.add_child(shape)
		root.add_child(body)
	world.add_child(root)
	return root
