class_name CustomLevel extends RefCounted
const ScoreProfileFactoryScript := preload("res://components/systems/score/score_profile_factory.gd")
## Fase personalizada do Sandbox em dados puros (docs/PLAN.md §6).
## Sem RNG, sem Nodes: só a grade lógica + metadados. A conversão para
## execução ([method to_level_definition]) replica `GridLevelGenerator.to_def`
## SEM sorteio — varredura determinística, ids estáveis, sem arquétipo.

const FORMAT_VERSION := 1
const MAX_NAME_LEN := 40
const MIN_AMMO := 1
const MAX_AMMO := 4
const MAX_LEVELS := 50

var id: String = ""
var name: String = "Minha fase 1"
var cols: int = 26
var rows: int = 16
var ammo: int = 3
var cells: PackedInt32Array = PackedInt32Array()
var created_at: int = 0
var updated_at: int = 0
var format_version: int = FORMAT_VERSION
var seed_cache: String = ""


static func default_dims() -> Vector2i:
	return Vector2i(GridState.to_cells(13), GridState.to_cells(8))


static func create_named(p_name: String = "Minha fase 1", p_ammo: int = 3) -> CustomLevel:
	var lv := CustomLevel.new()
	var dims := default_dims()
	lv.cols = dims.x
	lv.rows = dims.y
	lv.ammo = clampi(p_ammo, MIN_AMMO, MAX_AMMO)
	lv.name = _sanitize_name(p_name)
	lv.id = make_id()
	lv.cells.resize(lv.cols * lv.rows)
	lv.cells.fill(GridState.Cell.EMPTY)
	var now := int(Time.get_unix_time_from_system())
	lv.created_at = now
	lv.updated_at = now
	lv.format_version = FORMAT_VERSION
	_fill_base_floor(lv)
	return lv


static func make_id() -> String:
	# id único local: timestamp + aleatório (sem colisão prática).
	return "c_%d_%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000]


static func _sanitize_name(raw: Variant) -> String:
	var s := str(raw).strip_edges()
	if s.is_empty():
		return "Minha fase 1"
	if s.length() > MAX_NAME_LEN:
		s = s.left(MAX_NAME_LEN)
	return s


static func _fill_base_floor(lv: CustomLevel) -> void:
	# Base cheia na última linha (mínimo jogável; relevo fica com o jogador).
	for col in lv.cols:
		lv.cells[col + (lv.rows - 1) * lv.cols] = GridState.Cell.FLOOR


func idx(col: int, row: int) -> int:
	return row * cols + col


func in_bounds(col: int, row: int) -> bool:
	return col >= 0 and col < cols and row >= 0 and row < rows


func get_cell(col: int, row: int) -> int:
	if not in_bounds(col, row):
		return -1
	return cells[idx(col, row)]


func set_cell(col: int, row: int, value: int) -> void:
	if in_bounds(col, row):
		cells[idx(col, row)] = value
		touch()


func touch() -> void:
	updated_at = int(Time.get_unix_time_from_system())


func to_grid() -> GridState:
	var grid := GridState.new(cols, rows)
	grid.archetype = &"custom"
	grid.cells = cells.duplicate()
	return grid


static func from_grid(grid: GridState, p_name: String = "Minha fase", p_ammo: int = 3, p_id: String = "") -> CustomLevel:
	var lv := CustomLevel.new()
	lv.cols = grid.cols
	lv.rows = grid.rows
	lv.ammo = clampi(p_ammo, MIN_AMMO, MAX_AMMO)
	lv.name = _sanitize_name(p_name)
	lv.id = p_id if not p_id.is_empty() else make_id()
	lv.cells = grid.cells.duplicate()
	var now := int(Time.get_unix_time_from_system())
	lv.created_at = now
	lv.updated_at = now
	lv.format_version = FORMAT_VERSION
	return lv


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"cols": cols,
		"rows": rows,
		"ammo": ammo,
		"cells": Array(cells),
		"created_at": created_at,
		"updated_at": updated_at,
		"format_version": format_version,
		"seed_cache": seed_cache,
	}


static func from_dict(data: Dictionary) -> CustomLevel:
	var lv := CustomLevel.new()
	lv.id = str(data.get("id", make_id()))
	lv.name = _sanitize_name(data.get("name", "Minha fase 1"))
	var dims := default_dims()
	lv.cols = int(data.get("cols", dims.x))
	lv.rows = int(data.get("rows", dims.y))
	# Teto de segurança: grade absurda nunca entra (evita OOM no decode).
	if lv.cols <= 0 or lv.rows <= 0 or lv.cols * lv.rows > 4096:
		lv.cols = dims.x
		lv.rows = dims.y
	lv.ammo = clampi(int(data.get("ammo", 3)), MIN_AMMO, MAX_AMMO)
	lv.cells.resize(lv.cols * lv.rows)
	lv.cells.fill(GridState.Cell.EMPTY)
	var raw: Array = data.get("cells", [])
	var n := mini(raw.size(), lv.cols * lv.rows)
	for i in n:
		var v := int(raw[i])
		# Célula fora do enum é descartada como EMPTY (nunca crash).
		if v < GridState.Cell.EMPTY or v > GridState.Cell.SPIKE_LEFT:
			v = GridState.Cell.EMPTY
		lv.cells[i] = v
	lv.created_at = int(data.get("created_at", 0))
	lv.updated_at = int(data.get("updated_at", 0))
	lv.format_version = int(data.get("format_version", FORMAT_VERSION))
	lv.seed_cache = str(data.get("seed_cache", ""))
	return lv


## Constrói a LevelDefinition executável SEM RNG (PLAN §6.4).
## Replica GridLevelGenerator.to_def: mesma pose do canhão, mesmos
## tamanhos/escalas, mesmos ids determinísticos — só muda o grupo/tags.
func to_level_definition() -> LevelDefinition:
	var grid := to_grid()
	var def := LevelDefinition.new()
	def.seed = abs(hash(seed_cache)) if not seed_cache.is_empty() else 0
	def.level_number = 0 # marca "não-procedural"
	def.generator_version = LevelDefinition.GENERATOR_VERSION
	def.ammo = ammo
	def.world_bounds = grid.phase_bounds()
	def.play_bounds = Rect2(0, 0, GridState.PLAY_W, GridState.PLAY_H)
	def.cannon_position = GridLevelValidator.cannon_world_pos(grid) + Vector2(0, 30.0 / GridState.RESOLUTION)
	def.cannon_scale = Cannon.CANNON_SCALE / GridState.RESOLUTION
	def.cannon_angle_min = -20.0
	def.cannon_angle_max = 83.0
	def.power_min = 0.3
	def.power_max = 1.0
	def.base_shot_speed = 2000.0
	for row in grid.rows:
		for col in grid.cols:
			if grid.get_cell(col, row) == GridState.Cell.FLOOR:
				var floor := FloorDefinition.new()
				floor.position = grid.world_pos(col, row)
				floor.scale = GridState.cell_scale_for(Vector2(500, 500))
				def.floors.append(floor)
	var id_by_cell := {}
	var n := 0
	for row in grid.rows:
		for col in grid.cols:
			var v := grid.get_cell(col, row)
			if not GridState.is_obstacle(v):
				continue
			n += 1
			var ob := ObstacleDefinition.new()
			ob.id = "obs_%02d" % n
			ob.kind = _kind_for(v)
			ob.position = grid.world_pos(col, row)
			ob.scale = GridState.cell_scale_for(MaterialRules.base_size(_kind_for(v)))
			ob.group = &"custom"
			ob.role = _role_for(grid, col, row)
			ob.anchor = _anchor_for(grid, id_by_cell, col, row)
			ob.mechanic = _mechanic_for(v)
			# Espinho: a orientação mora na célula (SPIKE_UP..SPIKE_LEFT)
			# e vira rotação do Node; os demais nunca rotacionam.
			ob.rotation_degrees = GridState.spike_rotation(v) if GridState.is_spike(v) else 0.0
			def.obstacles.append(ob)
			id_by_cell[Vector2i(col, row)] = ob.id
	var m := 0
	for row in grid.rows:
		for col in grid.cols:
			if grid.get_cell(col, row) != GridState.Cell.STRUCTURE:
				continue
			m += 1
			var links: Array = _links_for(grid, id_by_cell, col, row)
			var st := StructureDefinition.new()
			st.id = "struct_%02d" % m
			st.position = grid.world_pos(col, row)
			st.rotation_degrees = 90.0 if _is_horizontal_link(grid, col, row) else 0.0
			st.scale = GridState.cell_scale_for(Vector2(482, 448))
			if (links[0] as String).is_empty() or (links[1] as String).is_empty():
				st.role = StructureDefinition.ROLE_SUPPORT
				st.link_a = links[0] if not (links[0] as String).is_empty() else links[1]
				st.link_b = ""
			else:
				st.role = StructureDefinition.ROLE_BEAM
				st.link_a = links[0]
				st.link_b = links[1]
			def.structures.append(st)
	var t := grid.find_first(GridState.Cell.TARGET)
	def.target = TargetDefinition.new()
	if t.x >= 0:
		def.target.position = grid.world_pos(t.x, t.y)
	else:
		def.target.position = Vector2(1000, 360)
	def.target.rotation_degrees = 0.0 # MVP: alvo sempre neutro
	def.target.role = &"custom"
	def.target.exception = false
	var tags: Array[StringName] = [&"custom", &"sandbox"]
	def.composition_tags = tags
	def.score_profile = ScoreProfileFactoryScript.for_level(&"sandbox", def.ammo, true)
	return def


static func _kind_for(v: int) -> StringName:
	if GridState.is_spike(v):
		return ObstacleDefinition.KIND_SPIKE
	match v:
		GridState.Cell.GLASS:
			return ObstacleDefinition.KIND_GLASS
		GridState.Cell.METAL:
			return ObstacleDefinition.KIND_METAL
	return ObstacleDefinition.KIND_STONE


static func _mechanic_for(v: int) -> StringName:
	if GridState.is_spike(v):
		return &"lethal"
	match v:
		GridState.Cell.GLASS:
			return &"breakable"
		GridState.Cell.METAL:
			return &"ricochet"
	return &"wear"


static func _role_for(grid: GridState, col: int, row: int) -> String:
	var v := grid.get_cell(col, row)
	if GridState.is_spike(v):
		return "hazard"
	var below := grid.get_cell(col, row + 1)
	if below == GridState.Cell.FLOOR:
		return "base"
	if v == GridState.Cell.METAL:
		return "mirror"
	if GridState.is_obstacle(grid.get_cell(col, row - 1)):
		return "shaft"
	return "top"


static func _anchor_for(grid: GridState, id_by_cell: Dictionary, col: int, row: int) -> String:
	var v := grid.get_cell(col, row)
	if GridState.is_spike(v):
		# A base do espinho fica no lado oposto ao ápice: a âncora é o
		# vizinho nessa direção (FLOOR/STONE/METAL/STRUCTURE).
		var base := GridState.spike_base_offset(v)
		var base_key := Vector2i(col + base.x, row + base.y)
		if grid.get_cell(base_key.x, base_key.y) == GridState.Cell.FLOOR:
			return "floor"
		if id_by_cell.has(base_key):
			return String(id_by_cell[base_key])
		return "floor"
	var below_key := Vector2i(col, row + 1)
	if grid.get_cell(col, row + 1) == GridState.Cell.FLOOR:
		return "floor"
	if id_by_cell.has(below_key):
		return String(id_by_cell[below_key])
	return "floor"


static func _links_for(grid: GridState, id_by_cell: Dictionary, col: int, row: int) -> Array:
	var found: Array = []
	var dirs := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]
	for d in dirs:
		var key := Vector2i(col + d.x, row + d.y)
		if id_by_cell.has(key):
			found.append(String(id_by_cell[key]))
		elif grid.get_cell(key.x, key.y) == GridState.Cell.FLOOR:
			found.append("floor")
		if found.size() >= 2:
			break
	while found.size() < 2:
		found.append("")
	return found


static func _is_horizontal_link(grid: GridState, col: int, row: int) -> bool:
	var l := grid.get_cell(col - 1, row)
	var r := grid.get_cell(col + 1, row)
	var horiz := (GridState.is_obstacle(l) or l == GridState.Cell.STRUCTURE) or (GridState.is_obstacle(r) or r == GridState.Cell.STRUCTURE)
	var u := grid.get_cell(col, row - 1)
	var d := grid.get_cell(col, row + 1)
	var vert := (GridState.is_obstacle(u) or u == GridState.Cell.STRUCTURE) or (GridState.is_obstacle(d) or d == GridState.Cell.STRUCTURE)
	if horiz and not vert:
		return true
	if vert and not horiz:
		return false
	return abs(grid.world_pos(col - 1, row).x - grid.world_pos(col + 1, row).x) >= abs(grid.world_pos(col, row - 1).y - grid.world_pos(col, row + 1).y)
