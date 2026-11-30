extends SceneTree

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var failures := 0
	# 1) Modelo cria com base cheia
	var lv := CustomLevel.create_named("Teste", 3)
	if lv.cols != 26 or lv.rows != 16:
		printerr("  [model] dims %dx%d esperado 26x16" % [lv.cols, lv.rows])
		failures += 1
	var base_ok := true
	for col in lv.cols:
		if lv.get_cell(col, lv.rows - 1) != GridState.Cell.FLOOR:
			base_ok = false
	if not base_ok:
		printerr("  [model] base sem floor cheio")
		failures += 1
	# 2) round-trip dict
	var back := CustomLevel.from_dict(lv.to_dict())
	if back.cols != lv.cols or back.name != lv.name or back.ammo != lv.ammo:
		printerr("  [model] dict round-trip divergiu")
		failures += 1
	# 3) seed round-trip
	var seed := CustomSeedCodec.encode(lv)
	print("  seed: %s (len=%d)" % [seed, seed.length()])
	var dec: Dictionary = CustomSeedCodec.decode(seed)
	if not bool(dec.get("ok", false)):
		printerr("  [seed] decode falhou: %s" % str(dec.get("error")))
		failures += 1
	else:
		var lv2: CustomLevel = dec["level"]
		if lv2.cells != lv.cells or lv2.ammo != lv.ammo:
			printerr("  [seed] cells/ammo divergem")
			failures += 1
	# 4) seed inválida rejeitada
	var bad: Dictionary = CustomSeedCodec.decode("lixo")
	if bool(bad.get("ok", false)):
		printerr("  [seed] lixo aceito")
		failures += 1
	# 5) validador: vazia com base => falta canhão/alvo
	var grid := lv.to_grid()
	var res: Dictionary = SandboxValidator.validate(grid, 3)
	if bool(res.get("ok", true)):
		printerr("  [validator] fase sem canhão/alvo passou como ok")
		failures += 1
	else:
		var hard: Array = res.get("hard", [])
		if not ("NO_CANNON" in hard or "NO_TARGET" in hard):
			printerr("  [validator] hard sem NO_CANNON/NO_TARGET: %s" % str(hard))
			failures += 1
	# 6) fase mínima válida: canhão + alvo + base + relevo + obstáculos
	lv.set_cell(2, lv.rows - 2, GridState.Cell.CANNON)
	lv.set_cell(3, lv.rows - 2, GridState.Cell.FLOOR)
	lv.set_cell(2, lv.rows - 1, GridState.Cell.FLOOR)
	lv.set_cell(20, lv.rows - 3, GridState.Cell.TARGET)
	# relevo mínimo (1 célula-base de largura)
	lv.set_cell(10, lv.rows - 2, GridState.Cell.FLOOR)
	# 4 obstáculos (to_cells(2)=4) para passar no TRIVIAL
	lv.set_cell(12, lv.rows - 2, GridState.Cell.GLASS)
	lv.set_cell(13, lv.rows - 2, GridState.Cell.GLASS)
	lv.set_cell(14, lv.rows - 2, GridState.Cell.STONE)
	lv.set_cell(15, lv.rows - 2, GridState.Cell.METAL)
	var grid2 := lv.to_grid()
	var res2: Dictionary = SandboxValidator.validate(grid2, 4)
	print("  hard2=%s soft2=%s" % [str(res2.get("hard")), str(res2.get("soft"))])
	# 7) to_level_definition não crasha e tem pose/bounds
	var def: LevelDefinition = lv.to_level_definition()
	if def.floors.is_empty() or def.target == null:
		printerr("  [def] floors/alvo ausentes")
		failures += 1
	if def.level_number != 0:
		printerr("  [def] level_number deveria ser 0")
		failures += 1
	print("  def: floors=%d obs=%d struct=%d ammo=%d cannon=%s" % [def.floors.size(), def.obstacles.size(), def.structures.size(), def.ammo, str(def.cannon_position)])
	if failures == 0:
		print("SANDBOX_CORE_TEST: PASS")
	else:
		printerr("SANDBOX_CORE_TEST: FAIL (%d)" % failures)
	quit(failures)
