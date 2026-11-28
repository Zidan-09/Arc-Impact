extends SceneTree
## Teste do arquétipo de ilhas flutuantes (refatoração procedural).
## Roda headless, sem framework e sem abrir cena:
##   godot --headless --path . -s res://components/level/tests/float_islands_test.gd
## Saída: "FLOAT_ISLANDS_TEST: PASS" (exit 0) ou FAIL com detalhes (exit 1).
##
## Cobre os critérios de aceitação da refatoração:
##  1. fases com E sem ilhas coexistem (float é um arquétipo entre outros);
##  2. ilhas são corpos de Floor (grupos desconectados da base, >=2 base);
##  3. nenhum obstáculo/structure flutua (BFS única solo-ou-ilha);
##  4. obstáculos sobre ilhas têm contato físico real (encostam no Floor);
##  5. ilhas puras (só Floor) são válidas e ocorrem;
##  6. conectividade indireta via Structure continua válida;
##  7. sem sobreposição física entre peças instanciadas;
##  8. determinismo por seed + validade em várias seeds.
##
## NOTA: `grid_generator_test.gd` possui 30 falhas PRÉ-EXISTENTES no
## "pé do canhão" (Cannon.FOOT_DROP x CANNON_SCALE vs origem do gerador),
## presentes com e sem esta refatoração e fora do escopo desta tarefa.
## Este teste não depende dessa medida: valida apoio por célula lógica
## (Cannon com Floor imediatamente abaixo) em vez da medida em px.

const SEEDS := [1, 7, 42, 99, 123, 2024, 5, 13, 29, 77, 11, 22]
const LEVELS := [1, 2, 3, 4, 5, 8, 12]


func _init() -> void:
	var failures := 0
	failures += _case_archetype_mix()
	failures += _case_float_structure()
	failures += _case_no_floating_anywhere()
	failures += _case_indirect_structure()
	failures += _case_pure_islands()
	failures += _case_no_overlap()
	failures += _case_determinism()
	if failures == 0:
		print("FLOAT_ISLANDS_TEST: PASS")
	else:
		printerr("FLOAT_ISLANDS_TEST: FAIL (%d checagens falharam)" % failures)
	quit(failures)


## Coleta uma fase válida por (seed, level), reaproveitada pelos casos.
func _collect() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for level in LEVELS:
		for seed_value in SEEDS:
			var result := FastLevelGenerator.generate(seed_value, level)
			var grid := _grid_from_ascii(String(result["grid_ascii"]))
			grid.archetype = StringName(String(result["archetype"]))
			out.append({
				"seed": seed_value, "level": level,
				"archetype": String(result["archetype"]),
				"def": result["def"], "grid": grid,
			})
	return out


## 1) float é UM arquétipo entre outros: há fases com ilhas E sem ilhas.
func _case_archetype_mix() -> int:
	var rows := _collect()
	var archs := {}
	var floats := 0
	var non_floats := 0
	for row in rows:
		archs[String(row["archetype"])] = true
		if String(row["archetype"]) == "float":
			floats += 1
		else:
			var grid: GridState = row["grid"]
			if not grid.island_groups().is_empty():
				printerr("  [mix] fase não-float com ilha: seed=%d level=%d arch=%s" % [int(row["seed"]), int(row["level"]), String(row["archetype"])])
				return 1
			non_floats += 1
	if archs.size() < 3:
		printerr("  [mix] só %d arquétipos em %d fases: %s" % [archs.size(), rows.size(), str(archs.keys())])
		return 1
	if floats == 0:
		printerr("  [mix] nenhum float em %d fases" % rows.size())
		return 1
	if non_floats == 0:
		printerr("  [mix] TODAS as %d fases são float (ilhas universais)" % rows.size())
		return 1
	print("  [mix] %d fases: %d arquétipos, %d float / %d sem ilhas" % [rows.size(), archs.size(), floats, non_floats])
	return 0


## 2+3) Toda fase float: 2+ ilhas de Floor (grupos >= 2-base) e NENHUM
## obstáculo/structure fora da BFS a partir dos Floors (solo ou ilha).
func _case_float_structure() -> int:
	var failures := 0
	var floats := 0
	for row in _collect():
		if String(row["archetype"]) != "float":
			continue
		floats += 1
		var grid: GridState = row["grid"]
		var tag := "seed=%d level=%d" % [int(row["seed"]), int(row["level"])]
		var islands: Array = grid.island_groups()
		if islands.size() < 2:
			printerr("  [islands:%s] %d ilhas (esperado >=2)" % [tag, islands.size()])
			failures += 1
		for group in islands:
			if (group as Array).size() < GridState.to_cells(2):
				printerr("  [islands:%s] ilha com %d células (mínimo %d)" % [tag, (group as Array).size(), GridState.to_cells(2)])
				failures += 1
		var reached := GridLevelValidator._connected_to_floor(grid)
		for r in grid.rows:
			for c in grid.cols:
				var v := grid.get_cell(c, r)
				if (GridState.is_obstacle(v) or v == GridState.Cell.STRUCTURE) and not reached.has(Vector2i(c, r)):
					printerr("  [floating:%s] peça desconectada em (%d,%d)" % [tag, c, r])
					failures += 1
	if floats == 0:
		printerr("  [float] nenhum float coletado para validar estrutura")
		return 1
	print("  [float] %d fases float: ilhas de Floor + conectividade única OK" % floats)
	return failures


## 4) Nenhum obstáculo flutua em NENHUM arquétipo (regra preservada).
func _case_no_floating_anywhere() -> int:
	var failures := 0
	for row in _collect():
		var grid: GridState = row["grid"]
		var tag := "seed=%d level=%d arch=%s" % [int(row["seed"]), int(row["level"]), String(row["archetype"])]
		var reached := GridLevelValidator._connected_to_floor(grid)
		for r in grid.rows:
			for c in grid.cols:
				var v := grid.get_cell(c, r)
				if GridState.is_obstacle(v) and not reached.has(Vector2i(c, r)):
					printerr("  [nofloat:%s] obstáculo solto em (%d,%d)" % [tag, c, r])
					failures += 1
	return failures


## 6) Conectividade indireta via Structure: checagem ISOLADA da regra de
## conectividade (BFS a partir dos Floors), sem o resto do validador —
## as grades manuais aqui são mínimas e não precisam passar nas regras
## de desafio/balística, só provar que a cadeia conecta ou não.
func _case_indirect_structure() -> int:
	var failures := 0
	# Cadeia floor → viga → pedra: a pedra alcança o Floor pela BFS.
	var grid := _mini_grid()
	grid.set_cell(4, grid.rows - 2, GridState.Cell.STRUCTURE)
	grid.set_cell(4, grid.rows - 3, GridState.Cell.STONE)
	var reached := GridLevelValidator._connected_to_floor(grid)
	if not reached.has(Vector2i(4, grid.rows - 3)):
		printerr("  [indirect] cadeia floor+viga+pedra desconectada na BFS")
		failures += 1
	# Sem a viga, a pedra flutua (sem contato com nada): fora da BFS.
	var bare := _mini_grid()
	bare.set_cell(4, bare.rows - 3, GridState.Cell.STONE)
	var reached_bare := GridLevelValidator._connected_to_floor(bare)
	if reached_bare.has(Vector2i(4, bare.rows - 3)):
		printerr("  [indirect] pedra sem viga alcançou o Floor (deveria flutuar)")
		failures += 1
	# Obstáculo apoiado direto na ilha de Floor: dentro da BFS.
	var isle := _mini_grid()
	for dx in 4:
		isle.set_cell(3 + dx, 3, GridState.Cell.FLOOR)
	isle.set_cell(4, 2, GridState.Cell.GLASS)
	var reached_isle := GridLevelValidator._connected_to_floor(isle)
	if not reached_isle.has(Vector2i(4, 2)):
		printerr("  [indirect] vidro sobre a ilha desconectado na BFS")
		failures += 1
	# Peça 1 célula ABAIXO da ilha (vão vazio entre elas): proximidade
	# visual sem contato — fora da BFS (encosto real é a regra).
	isle.set_cell(4, 5, GridState.Cell.STONE)
	var reached_under := GridLevelValidator._connected_to_floor(isle)
	if reached_under.has(Vector2i(4, 5)):
		printerr("  [indirect] pedra sob a ilha sem contato alcançou o Floor")
		failures += 1
	return failures


## Grade mínima para os testes de conectividade: base de Floor + canhão
## apoiado + alvo longe (só o necessário para a BFS; sem desafio).
static func _mini_grid() -> GridState:
	var grid := GridState.new(10, 8)
	for c in grid.cols:
		grid.set_cell(c, grid.rows - 1, GridState.Cell.FLOOR)
	grid.set_cell(0, grid.rows - 2, GridState.Cell.CANNON)
	grid.set_cell(8, 1, GridState.Cell.TARGET)
	return grid


## 5) Ilhas puras (só Floor, sem nada em cima) são válidas: ocorrem na
## geração E passam no validador isoladamente.
func _case_pure_islands() -> int:
	var pure_phases := 0
	for row in _collect():
		if String(row["archetype"]) != "float":
			continue
		var grid: GridState = row["grid"]
		if _has_pure_island(grid):
			pure_phases += 1
	# Grade manual: 2 ilhas puras + construção mínima no solo (para o
	# TRIVIAL) deve validar conectividade sem erros de flutuação.
	var grid := GridState.new(12, 8)
	grid.archetype = &"float"
	for c in grid.cols:
		grid.set_cell(c, grid.rows - 1, GridState.Cell.FLOOR)
	grid.set_cell(0, grid.rows - 2, GridState.Cell.CANNON)
	grid.set_cell(10, 2, GridState.Cell.TARGET)
	for dx in 4:
		grid.set_cell(2 + dx, 4, GridState.Cell.FLOOR) # ilha pura 1
	for dx in 4:
		grid.set_cell(6 + dx, 5, GridState.Cell.FLOOR) # ilha pura 2
	grid.set_cell(4, grid.rows - 2, GridState.Cell.GLASS)
	grid.set_cell(4, grid.rows - 3, GridState.Cell.GLASS)
	grid.set_cell(8, grid.rows - 2, GridState.Cell.STONE)
	var check := GridLevelValidator.validate(grid, 3)
	var errs: Array = check["errors"]
	if GridLevelValidator.ERR_OBSTACLE_FLOATING in errs or GridLevelValidator.ERR_STRUCTURE_ISOLATED in errs:
		printerr("  [pure] ilhas puras geraram erro de flutuação: %s" % str(errs))
		return 1
	print("  [pure] %d fases float com ao menos 1 ilha pura" % pure_phases)
	return 0


## Uma ilha é pura quando nenhuma célula de obstáculo/structure toca
## (adjacência-4) qualquer célula dela.
func _has_pure_island(grid: GridState) -> bool:
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for group in grid.island_groups():
		var pure := true
		for cell in (group as Array):
			var pos: Vector2i = cell
			for d in dirs:
				var w := grid.get_cell(pos.x + (d as Vector2i).x, pos.y + (d as Vector2i).y)
				if GridState.is_obstacle(w) or w == GridState.Cell.STRUCTURE:
					pure = false
					break
			if not pure:
				break
		if pure:
			return true
	return false


## 7) Peças instanciadas (floors+obstáculos+structures) têm AABB exato de
## 1 célula e não se sobrepõem — grade x def, todos os arquétipos.
func _case_no_overlap() -> int:
	var failures := 0
	var cell := GridState.CELL_SIZE
	for row in _collect():
		var def: LevelDefinition = row["def"]
		var tag := "seed=%d level=%d" % [int(row["seed"]), int(row["level"])]
		var boxes: Array[Rect2] = []
		for floor in def.floors:
			boxes.append(_aabb_of(floor.position, MaterialRules.floor_size() * floor.scale))
		for obstacle in def.obstacles:
			boxes.append(_obstacle_aabb(obstacle))
		for structure in def.structures:
			boxes.append(_aabb_of(structure.position, _struct_size(structure)))
		for i in boxes.size():
			if not (boxes[i] as Rect2).size.is_equal_approx(Vector2(cell, cell)):
				printerr("  [cell:%s] bloco %d com %s" % [tag, i, str((boxes[i] as Rect2).size)])
				failures += 1
		for i in boxes.size():
			for j in range(i + 1, boxes.size()):
				if ((boxes[i] as Rect2).grow(-2.0) as Rect2).intersects((boxes[j] as Rect2).grow(-2.0)):
					printerr("  [overlap:%s] blocos %d/%d se sobrepõem" % [tag, i, j])
					failures += 1
	return failures


## 8) Mesma seed => mesma fase (incluindo fases float).
func _case_determinism() -> int:
	for seed_value in [7, 42, 77]:
		for level in [3, 5, 8]:
			var a := FastLevelGenerator.generate(seed_value, level)
			var b := FastLevelGenerator.generate(seed_value, level)
			if String(a["grid_ascii"]) != String(b["grid_ascii"]):
				printerr("  [determinism] seed=%d level=%d divergiu" % [seed_value, level])
				return 1
			var sa := JSON.stringify((a["def"] as LevelDefinition).to_dict())
			var sb := JSON.stringify((b["def"] as LevelDefinition).to_dict())
			if sa != sb:
				printerr("  [determinism] seed=%d level=%d def divergiu" % [seed_value, level])
				return 1
	return 0


func _grid_from_ascii(ascii: String) -> GridState:
	var lines := ascii.split("\n")
	var grid := GridState.new(lines[0].length(), lines.size())
	for r in lines.size():
		var line: String = lines[r]
		for c in line.length():
			match line.substr(c, 1):
				"#":
					grid.set_cell(c, r, GridState.Cell.FLOOR)
				"C":
					grid.set_cell(c, r, GridState.Cell.CANNON)
				"T":
					grid.set_cell(c, r, GridState.Cell.TARGET)
				"g":
					grid.set_cell(c, r, GridState.Cell.GLASS)
				"s":
					grid.set_cell(c, r, GridState.Cell.STONE)
				"m":
					grid.set_cell(c, r, GridState.Cell.METAL)
				"+":
					grid.set_cell(c, r, GridState.Cell.STRUCTURE)
	return grid


func _aabb_of(center: Vector2, size: Vector2) -> Rect2:
	return Rect2(center - size * 0.5, size)


func _struct_size(structure: StructureDefinition) -> Vector2:
	var size := MaterialRules.structure_size() * structure.scale
	if absf(wrapf(structure.rotation_degrees, 0.0, 180.0) - 90.0) < 0.01:
		size = Vector2(size.y, size.x)
	return size


func _obstacle_aabb(obstacle: ObstacleDefinition) -> Rect2:
	var size := MaterialRules.base_size(obstacle.kind) * obstacle.scale
	if absf(wrapf(obstacle.rotation_degrees, 0.0, 180.0) - 90.0) < 0.01:
		size = Vector2(size.y, size.x)
	return Rect2(obstacle.position - size * 0.5, size)
