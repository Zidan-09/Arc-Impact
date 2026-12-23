extends SceneTree
## Sonda: gera fases 13-20 e reporta espinhos (contagem, ancoragem,
## orientação) + validação. Uso: godot --headless --path . -s res://tests/probes/_probe_spike_gen.gd


func _init() -> void:
	var failures := 0
	for level in [13, 14, 15, 16, 17, 18, 19, 20]:
		var spike_total := 0
		var levels_with_spike := 0
		var rejects := 0
		for seed_value in [1, 7, 42, 99, 123, 2024, 5, 999]:
			var result := FastLevelGenerator.generate(seed_value, level)
			var def: LevelDefinition = result["def"]
			var ascii := String(result["grid_ascii"])
			var spikes := _spike_cells(ascii)
			spike_total += spikes.size()
			if not spikes.is_empty():
				levels_with_spike += 1
			for line in Array(result["log"]):
				if String(line).begins_with("reject:SPIKE"):
					rejects += 1
			# ancoragem + ápice via validador
			var grid := _grid_from_ascii(ascii)
			var errs := GridLevelValidator.structural_errors(grid)
			for e in errs:
				if String(e).begins_with("SPIKE"):
					printerr("  [gen] fase %d seed %d: %s" % [level, seed_value, String(e)])
					failures += 1
			# espinhos presentes na def com rotação correta
			for ob in def.obstacles:
				if ob.kind == ObstacleDefinition.KIND_SPIKE:
					if ob.rotation_degrees < 0.0 or ob.rotation_degrees >= 360.0 \
							or int(ob.rotation_degrees) % 90 != 0:
						printerr("  [gen] fase %d seed %d: rotação inválida %s" % [
							level, seed_value, str(ob.rotation_degrees)])
						failures += 1
		print("fase %2d: espinhos=%d em %d/8 seeds, rejects_spike=%d, def=%s" % [
			level, spike_total, levels_with_spike, rejects,
			"ok" if failures == 0 else "COM FALHAS"])
	# fases <15: nenhum espinho
	for level in [1, 5, 10, 13, 14]:
		for seed_value in [1, 7, 42, 99, 123, 2024, 5, 999]:
			var ascii := String(FastLevelGenerator.generate(seed_value, level)["grid_ascii"])
			if not _spike_cells(ascii).is_empty():
				printerr("  [gen] fase %d seed %d tem espinho (deveria ser 0)" % [level, seed_value])
				failures += 1
	if failures == 0:
		print("PROBE_SPIKE_GEN: PASS")
	else:
		printerr("PROBE_SPIKE_GEN: FAIL (%d)" % failures)
	quit(failures)


func _spike_cells(ascii: String) -> Array:
	var out := []
	for line in ascii.split("\n"):
		for col in line.length():
			if "^>v<".contains(line.substr(col, 1)):
				out.append(line.substr(col, 1))
	return out


func _grid_from_ascii(ascii: String) -> GridState:
	var lines := ascii.split("\n")
	var grid := GridState.new(lines[0].length(), lines.size())
	for row in lines.size():
		var line: String = lines[row]
		for col in line.length():
			match line.substr(col, 1):
				"#":
					grid.set_cell(col, row, GridState.Cell.FLOOR)
				"C":
					grid.set_cell(col, row, GridState.Cell.CANNON)
				"T":
					grid.set_cell(col, row, GridState.Cell.TARGET)
				"g":
					grid.set_cell(col, row, GridState.Cell.GLASS)
				"s":
					grid.set_cell(col, row, GridState.Cell.STONE)
				"m":
					grid.set_cell(col, row, GridState.Cell.METAL)
				"+":
					grid.set_cell(col, row, GridState.Cell.STRUCTURE)
				"^":
					grid.set_cell(col, row, GridState.Cell.SPIKE_UP)
				">":
					grid.set_cell(col, row, GridState.Cell.SPIKE_RIGHT)
				"v":
					grid.set_cell(col, row, GridState.Cell.SPIKE_DOWN)
				"<":
					grid.set_cell(col, row, GridState.Cell.SPIKE_LEFT)
	return grid
