extends SceneTree
## Teste da tabela de materiais da Etapa 2 (DoD: tabela por tipo).
## Roda headless, sem framework e sem abrir cena:
##   godot --headless --path . -s res://components/systems/level/tests/material_rules_test.gd
## Saída: "MATERIAL_RULES_TEST: PASS" (exit 0) ou FAIL (exit 1).
## Pré-requisito: abrir o projeto no editor ao menos uma vez para o
## cache de global classes (class_name) estar atualizado.


func _init() -> void:
	var failures: int = 0
	failures += _check_glass()
	failures += _check_stone()
	failures += _check_metal()
	failures += _check_spike()
	failures += _check_unknown()
	failures += _check_geometry() # Etapa 2 (geometria de referência)
	if failures == 0:
		print("MATERIAL_RULES_TEST: PASS")
	else:
		printerr("MATERIAL_RULES_TEST: FAIL (%d checagens falharam)" % failures)
	quit(failures)


func _check_glass() -> int:
	# glass_obstacle.gd: 1HP, retain 0.85, atravessa (Area2D), sem rebote.
	if MaterialRules.max_hp(ObstacleDefinition.KIND_GLASS) != 1:
		return _fail("glass max_hp != 1")
	if MaterialRules.velocity_retain(ObstacleDefinition.KIND_GLASS) != 0.85:
		return _fail("glass retain != 0.85")
	if not MaterialRules.passes_through(ObstacleDefinition.KIND_GLASS):
		return _fail("glass deveria atravessar")
	if MaterialRules.bounces(ObstacleDefinition.KIND_GLASS):
		return _fail("glass não deveria rebotar")
	return 0


func _check_stone() -> int:
	# stone_obstacle.gd: stoneLife 2, retain 0.85, 1º hit rebate, 2º atravessa.
	if MaterialRules.max_hp(ObstacleDefinition.KIND_STONE) != 2:
		return _fail("stone max_hp != 2")
	if MaterialRules.velocity_retain(ObstacleDefinition.KIND_STONE) != 0.85:
		return _fail("stone retain != 0.85")
	if not MaterialRules.passes_through(ObstacleDefinition.KIND_STONE):
		return _fail("stone deveria atravessar ao destruir")
	if not MaterialRules.bounces(ObstacleDefinition.KIND_STONE):
		return _fail("stone deveria rebotar (bounce 1.0)")
	return 0


func _check_metal() -> int:
	# metal_obstacle.gd: indestrutível, bounce 1.0, sem atenuação por código.
	if MaterialRules.max_hp(ObstacleDefinition.KIND_METAL) != MaterialRules.INF_HP:
		return _fail("metal deveria ser indestrutível (INF_HP)")
	if MaterialRules.velocity_retain(ObstacleDefinition.KIND_METAL) != 1.0:
		return _fail("metal retain != 1.0 (código não atenua)")
	if MaterialRules.passes_through(ObstacleDefinition.KIND_METAL):
		return _fail("metal não deveria atravessar")
	if not MaterialRules.bounces(ObstacleDefinition.KIND_METAL):
		return _fail("metal deveria rebotar")
	return 0


func _check_spike() -> int:
	# spike_obstacle.gd: indestrutível (INF_HP), o projétil é ANIQUILADO
	# em hit() antes de qualquer resposta de física — sem ricochete e sem
	# atravessar declarados (nunca aplicados; ver material_rules.gd).
	if MaterialRules.max_hp(ObstacleDefinition.KIND_SPIKE) != MaterialRules.INF_HP:
		return _fail("spike deveria ser indestrutível (INF_HP)")
	if MaterialRules.velocity_retain(ObstacleDefinition.KIND_SPIKE) != 1.0:
		return _fail("spike retain != 1.0 (nunca aplicado)")
	if MaterialRules.passes_through(ObstacleDefinition.KIND_SPIKE):
		return _fail("spike não deveria atravessar")
	if MaterialRules.bounces(ObstacleDefinition.KIND_SPIKE):
		return _fail("spike não deveria rebotar (bala morre no contato)")
	return 0


func _check_unknown() -> int:
	if MaterialRules.is_known(&"adamantium"):
		return _fail("kind desconhecido reportado como conhecido")
	if MaterialRules.kinds().size() != 4:
		return _fail("kinds() deveria ter exatamente 4 materiais")
	return 0


## Geometria de referência: cenas casam com a arte e a escala de
## instanciação preenche exatamente CELL_SIZE (fonte única: GridState).
func _check_geometry() -> int:
	# structure.png 482x448; floor 500x500 (tscn + png).
	if MaterialRules.structure_size() != Vector2(482, 448):
		return _fail("structure_size != (482, 448)")
	if MaterialRules.floor_size() != Vector2(500, 500):
		return _fail("floor_size != (500, 500)")
	# Colisores casam com a arte: metal 547x547, vidro 952x935,
	# espinho 616x570 (bbox do alpha de spine.png).
	if MaterialRules.base_size(ObstacleDefinition.KIND_METAL) != Vector2(547, 547):
		return _fail("metal base != (547, 547)")
	if MaterialRules.base_size(ObstacleDefinition.KIND_GLASS) != Vector2(952, 935):
		return _fail("glass base != (952, 935)")
	if MaterialRules.base_size(ObstacleDefinition.KIND_SPIKE) != Vector2(616, 570):
		return _fail("spike base != (616, 570)")
	# Cada material preenche exatamente uma célula na escala instanciada.
	for kind in MaterialRules.kinds():
		var filled := MaterialRules.base_size(kind) * GridState.cell_scale_for(MaterialRules.base_size(kind))
		if not filled.is_equal_approx(Vector2(GridState.CELL_SIZE, GridState.CELL_SIZE)):
			return _fail("kind %s não preenche a célula: %s" % [String(kind), str(filled)])
	var floor_filled := MaterialRules.floor_size() * GridState.cell_scale_for(MaterialRules.floor_size())
	if not floor_filled.is_equal_approx(Vector2(GridState.CELL_SIZE, GridState.CELL_SIZE)):
		return _fail("floor não preenche a célula: %s" % str(floor_filled))
	# Pé do canhão = fundo da célula na escala canônica.
	var foot := Cannon.foot_position(Vector2.ZERO, Cannon.CANNON_SCALE)
	if absf(foot.y - GridState.CELL_SIZE * 0.5) > 0.01 or absf(foot.x) > 0.001:
		return _fail("pé deveria ser meia célula abaixo da origem, veio %s" % str(foot))
	return 0


func _fail(message: String) -> int:
	printerr("  [material_rules] " + message)
	return 1
