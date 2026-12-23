extends SceneTree
## Sonda temporária: congelar o estado atual das fases 1..14 (+17) antes
## da implementação dos Espinhos, para comparar bit-a-bit depois.
## Uso: godot --headless --path . -s res://tests/probes/_probe_spike_baseline.gd


func _init() -> void:
	var out := ""
	for level in range(1, 15):
		for seed_value in [1, 7, 42, 99, 1234, 777]:
			var result := FastLevelGenerator.generate(seed_value, level)
			out += "=== level=%d seed=%d arch=%s ammo=%d fb=%s\n%s\n" % [
				level, seed_value, String(result["archetype"]),
				(result["def"] as LevelDefinition).ammo,
				str(result["fallback_used"]), String(result["grid_ascii"])]
	for level in [15, 17, 20]:
		for seed_value in [1, 7, 42, 99]:
			var result := FastLevelGenerator.generate(seed_value, level)
			out += "=== level=%d seed=%d arch=%s ammo=%d fb=%s\n%s\n" % [
				level, seed_value, String(result["archetype"]),
				(result["def"] as LevelDefinition).ammo,
				str(result["fallback_used"]), String(result["grid_ascii"])]
	var f := FileAccess.open("user://spike_baseline.txt", FileAccess.WRITE)
	f.store_string(out)
	f.close()
	print("SPIKE_BASELINE: escrito user://spike_baseline.txt (%d chars)" % out.length())
	quit(0)
