extends SceneTree
## Teste do LevelBuilder (docs/plan.md, Etapa 7): concretiza a composição
## aprovada sem decidir nada — floors, structures, obstáculos, alvo com
## rotação e pose do canhão, mais o contorno do mundo (barreira física
## invisível); rebuild idêntico; def legada sem floors usa a faixa plana
## legada.
## Roda headless, sem framework e sem abrir cena:
##   godot --headless --path . -s res://components/systems/level/tests/builder_test.gd


func _initialize() -> void:
	_run_all() # async: precisa de 1 physics_frame por build


func _run_all() -> void:
	await physics_frame
	var failures: int = 0
	failures += await _case_composition_build()
	failures += await _case_legacy_ground()
	failures += await _case_boundary()
	if failures == 0:
		print("BUILDER_TEST: PASS")
	else:
		printerr("BUILDER_TEST: FAIL (%d checagens falharam)" % failures)
	quit(failures)


## Def de composição: 2 floors + 1 viga + 2 obstáculos + alvo rotacionado.
func _test_def() -> LevelDefinition:
	var def := LevelDefinition.new()
	def.seed = 5
	def.ammo = 3
	def.cannon_position = Vector2(200, 465)
	def.cannon_scale = Vector2(0.2, 0.2)
	def.target = TargetDefinition.new()
	def.target.position = Vector2(1150, 580)
	def.target.rotation_degrees = 90.0
	for fx in [150.0, 250.0]:
		var floor := FloorDefinition.new()
		floor.position = Vector2(fx, 570)
		def.floors.append(floor)
	var glass := ObstacleDefinition.new()
	glass.id = "obs_01"
	glass.kind = ObstacleDefinition.KIND_GLASS
	glass.position = Vector2(800, 573)
	glass.scale = Vector2(0.1, 0.1)
	def.obstacles.append(glass)
	var stone := ObstacleDefinition.new()
	stone.id = "obs_02"
	stone.kind = ObstacleDefinition.KIND_STONE
	stone.position = Vector2(930, 570)
	def.obstacles.append(stone)
	var beam := StructureDefinition.new()
	beam.id = "struct_01"
	beam.position = Vector2(865, 571)
	beam.rotation_degrees = 90.0
	beam.role = StructureDefinition.ROLE_BEAM
	beam.link_a = "obs_01"
	beam.link_b = "obs_02"
	def.structures.append(beam)
	return def


func _case_composition_build() -> int:
	var def := _test_def()
	var builder := LevelBuilder.new()
	root.add_child(builder)
	var world_a := Node2D.new()
	var world_b := Node2D.new()
	root.add_child(world_a)
	root.add_child(world_b)
	var first := await builder.build(world_a, def)
	var second := await builder.build(world_b, def)
	# 2 obstáculos + 1 alvo + 2 floors + 1 viga + 1 contorno = 7 filhos.
	# O contorno (WorldBoundary/Node2D) carrega as torres laterais de
	# `Barrier` + o topo invisível (sem parede na base — embaixo é aberto).
	if world_a.get_child_count() != 7 or world_b.get_child_count() != 7:
		return _fail("filhos: %d/%d (esperado 7/7)" % [world_a.get_child_count(), world_b.get_child_count()])
	for i in 7:
		var node_a := world_a.get_child(i) as Node2D
		var node_b := world_b.get_child(i) as Node2D
		if not node_a.is_in_group("level_spawned"):
			return _fail("filho %d fora do grupo level_spawned" % i)
		if node_a.name == "WorldBoundary" or node_b.name == "WorldBoundary":
			# Contorno: torres de Barrier + topo (sem base), sem pose comparável.
			if node_a.name != node_b.name:
				return _fail("layouts divergem no filho %d" % i)
			if node_a.get_child_count() != node_b.get_child_count():
				return _fail("contorno diverge no filho %d" % i)
			if node_a.get_child_count() < 3:
				return _fail("contorno sem laterais+topo no filho %d" % i)
			continue
		if node_a.position != node_b.position or node_a.scale != node_b.scale:
			return _fail("layouts divergem no filho %d" % i)
	var target_a: Target = first["target"]
	if target_a == null or target_a.position != Vector2(1150, 580):
		return _fail("alvo ausente ou fora de posição")
	if target_a.rotation_degrees != 90.0:
		return _fail("alvo sem a rotação da composição")
	if (second["obstacles"] as Array).size() != 2:
		return _fail("obstáculos: %d (esperado 2)" % (second["obstacles"] as Array).size())
	if (first["floors"] as Array).size() != 2:
		return _fail("floors: %d (esperado 2)" % (first["floors"] as Array).size())
	if (first["structures"] as Array).size() != 1:
		return _fail("structures: %d (esperado 1)" % (first["structures"] as Array).size())
	if first["boundary"] == null or not is_instance_valid(first["boundary"]):
		return _fail("contorno do mundo ausente")
	if first["cannon_position"] != Vector2(200, 465):
		return _fail("pose do canhão divergente")
	if first["cannon_scale"] != Vector2(0.2, 0.2):
		return _fail("escala do canhão divergente")
	# Rebuild no mesmo mundo: limpa antes, contagem estável.
	await builder.build(world_a, def)
	if world_a.get_child_count() != 7:
		return _fail("rebuild deixou %d filhos (esperado 7)" % world_a.get_child_count())
	return 0


## Def legada (v1: sem floors/structures, alvo neutro) usa a faixa plana
## legada: 13 tiles + peças.
func _case_legacy_ground() -> int:
	var def := LevelDefinition.new()
	def.seed = 5
	def.ammo = 3
	def.target = TargetDefinition.new()
	def.target.position = Vector2(1000, 200)
	var glass := ObstacleDefinition.new()
	glass.id = "obs_01"
	glass.kind = ObstacleDefinition.KIND_GLASS
	glass.position = Vector2(600, 400)
	glass.scale = Vector2(0.1, 0.1)
	def.obstacles.append(glass)
	var builder := LevelBuilder.new()
	root.add_child(builder)
	var world := Node2D.new()
	root.add_child(world)
	var built := await builder.build(world, def)
	# 1 obstáculo + 1 alvo + 13 tiles legados + 1 contorno = 16 filhos.
	if world.get_child_count() != 16:
		return _fail("legado: %d filhos (esperado 16)" % world.get_child_count())
	if (built["floors"] as Array).size() != 13:
		return _fail("legado: %d floors (esperado 13)" % (built["floors"] as Array).size())
	if built["boundary"] == null or not is_instance_valid(built["boundary"]):
		return _fail("legado: contorno do mundo ausente")
	var target: Target = built["target"]
	if target == null or target.rotation_degrees != 0.0:
		return _fail("legado: alvo ausente ou rotacionado")
	return 0


## Contorno do mundo: laterais (`Barrier` visível) + topo invisível de
## metal, SEM parede na base (embaixo é aberto — o tiro que cai sai da
## fase e é descartado). Laterais de face interna alinhada a
## `world_bounds` (fallback: `play_bounds`), TOPO elevado até o céu
## (`sky_rect`: limite do tiro com força máxima, onde nenhum arco válido
## alcança), física de ricochete pleno e ciclo de vida no grupo
## "level_spawned".
func _case_boundary() -> int:
	var def := LevelDefinition.new()
	def.world_bounds = Rect2(100, 50, 1280, 720)
	def.play_bounds = Rect2(0, 0, 1280, 720)
	def.target = TargetDefinition.new()
	def.target.position = Vector2(1000, 200)
	var builder := LevelBuilder.new()
	root.add_child(builder)
	var world := Node2D.new()
	root.add_child(world)
	var built := await builder.build(world, def)
	var root_node: Node2D = built["boundary"]
	if root_node == null or not is_instance_valid(root_node):
		return _fail("contorno ausente no retorno do build")
	if root_node.name != "WorldBoundary":
		return _fail("contorno com nome '%s' (esperado WorldBoundary)" % root_node.name)
	if not root_node.is_in_group("level_spawned") or not root_node.is_in_group(LevelBuilder.BOUNDARY_GROUP):
		return _fail("contorno fora dos grupos level_spawned/world_boundary")
	var bounds := LevelBuilder.boundary_rect(def)
	if not bounds.is_equal_approx(def.world_bounds):
		return _fail("boundary_rect ignorou world_bounds: %s" % str(bounds))
	var sky := LevelBuilder.sky_rect(def)
	# Teto no limite do tiro máximo: acima do ápice balístico (v²/2g) com
	# folga — nenhum arco válido encosta lá em cima.
	var apex := (def.base_shot_speed * def.base_shot_speed) / (2.0 * 980.0)
	if not sky.position.y < bounds.position.y - LevelBuilder.MAX_MUZZLE_LIFT - apex:
		return _fail("teto baixo demais para o tiro máximo: %s" % str(sky))
	if not is_equal_approx(sky.position.x, bounds.position.x) or not is_equal_approx(sky.end.x, bounds.end.x):
		return _fail("céu desalinhado na horizontal: %s" % str(sky))
	var tops := 0
	var barriers := 0
	for body in root_node.get_children():
		if body is Barrier:
			# Torres laterais: física de metal por construção, hit no-op.
			var barrier := body as Barrier
			if barrier.physics_material_override == null:
				return _fail("barreira lateral sem physics_material_override")
			if barrier.physics_material_override.bounce != 1.0 or barrier.physics_material_override.friction != 0.0:
				return _fail("barreira lateral sem física de metal")
			barriers += 1
			continue
		if not (body is StaticBody2D):
			return _fail("parede '%s' não é StaticBody2D" % body.name)
		var solid := body as StaticBody2D
		if solid.physics_material_override == null:
			return _fail("parede sem physics_material_override")
		if solid.physics_material_override.bounce != 1.0 or solid.physics_material_override.friction != 0.0:
			return _fail("parede sem física de metal (bounce=%s friction=%s)" % [
				str(solid.physics_material_override.bounce),
				str(solid.physics_material_override.friction)])
		var rect := _wall_rect(solid)
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			return _fail("parede sem shape retangular válido")
		# Só o topo: face interna no teto do céu (nenhum tiro válido
		# alcança). Embaixo é ABERTO — nenhuma parede na base.
		if is_equal_approx(rect.end.y, sky.position.y):
			tops += 1
		else:
			return _fail("parede %s fora do contorno %s / céu %s" % [str(rect), str(bounds), str(sky)])
	if tops != 1 or barriers < 2:
		return _fail("contorno sem topo/laterais (topo=%d barreiras=%d)" % [tops, barriers])
	# Fallback: bounds degenerados usam play_bounds (mesmo critério da câmera).
	var legacy := LevelDefinition.new()
	legacy.world_bounds = Rect2(0, 0, 0, 0)
	legacy.play_bounds = Rect2(0, 0, 1280, 720)
	if not LevelBuilder.boundary_rect(legacy).is_equal_approx(legacy.play_bounds):
		return _fail("boundary_rect sem fallback para play_bounds")
	return 0


## AABB mundial da parede (shape retangular único).
func _wall_rect(body: StaticBody2D) -> Rect2:
	for child in body.get_children():
		if child is CollisionShape2D:
			var shape := (child as CollisionShape2D).shape
			if shape is RectangleShape2D:
				var size: Vector2 = (shape as RectangleShape2D).size
				return Rect2(body.global_position - size * 0.5, size)
	return Rect2(0, 0, 0, 0)


func _fail(message: String) -> int:
	printerr("  [builder] " + message)
	return 1
