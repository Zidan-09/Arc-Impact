extends SceneTree
## Teste unitário do PowerUpStore — inventário persistido de PowerUps:
## contagens, decremento, recusa sem estoque, operações inválidas,
## fallback `.bak`, sanitização do arquivo e falha de escrita.
##
## Rodar:
##   godot --headless --path . -s res://components/systems/powerups/tests/powerup_store_test.gd
## Saída: "POWERUP_STORE_TEST: PASS" (exit 0) ou FAIL com detalhes (exit 1).

const Store := preload("res://components/systems/powerups/powerup_store.gd")
const Catalog := preload("res://components/systems/powerups/powerup_catalog.gd")

const PATH := "user://powerup_store_test.json"
## Caminho impossível (diretório inexistente em res://): a escrita falha
## e o teste garante que nada é contabilizado nesse caso.
const BAD_PATH := "res://__powerup_store_missing_dir__/powerups.json"

const ID: StringName = &"indestructible"
const OTHER: StringName = &"outro"

var failures := 0


func _init() -> void:
	_cleanup()
	_test_counts_empty()
	_test_add_and_count()
	_test_consume()
	_test_invalid_ops()
	_test_bak_fallback()
	_test_sanitize()
	_test_write_failure()
	_cleanup()
	if failures == 0:
		print("POWERUP_STORE_TEST: PASS")
	quit(failures)


func _check(cond: bool, label: String) -> void:
	if not cond:
		failures += 1
		printerr("[powerup-store] %s" % label)


func _test_counts_empty() -> void:
	_check(Store.counts(PATH).is_empty(), "arquivo novo: counts vazio")
	_check(Store.count(ID, PATH) == 0, "arquivo novo: count 0")
	_check(Store.count(OTHER, PATH) == 0, "arquivo novo: id desconhecido = 0")


func _test_add_and_count() -> void:
	_check(Store.add(ID, 2, PATH), "add: primeira escrita")
	_check(Store.count(ID, PATH) == 2, "add: count 2 após add(2)")
	_check(Store.add(ID, 3, PATH), "add: acumula")
	_check(Store.count(ID, PATH) == 5, "add: count 5 após add(3)")
	_check(int(Store.counts(PATH).get(ID, 0)) == 5, "add: counts espelha o total")
	_check(Store.add(OTHER, 1, PATH), "add: outro id independente")
	_check(Store.count(ID, PATH) == 5 and Store.count(OTHER, PATH) == 1,
		"add: ids não se misturam")


func _test_consume() -> void:
	_check(Store.consume(ID, 1, PATH), "consume: retira 1")
	_check(Store.count(ID, PATH) == 4, "consume: count 4 (5 - 1)")
	_check(not Store.consume(ID, 10, PATH), "consume: mais do que o estoque recusa")
	_check(Store.count(ID, PATH) == 4, "consume: recusa não altera nada")
	_check(Store.consume(OTHER, 1, PATH), "consume: última unidade sai do mapa")
	_check(not Store.counts(PATH).has(OTHER), "consume: id zerado não fica no counts")
	_check(not Store.consume(OTHER, 1, PATH), "consume: sem estoque retorna false")
	_check(Store.count(OTHER, PATH) == 0, "consume: count 0 após esgotar")
	_check(Store.consume(ID, 4, PATH), "consume: zera o total")
	_check(Store.count(ID, PATH) == 0, "consume: count 0 após zerar")
	_check(not Store.counts(PATH).has(ID), "consume: id zerado some do counts")


func _test_invalid_ops() -> void:
	_check(not Store.add(ID, 0, PATH), "inválido: add(0) recusa")
	_check(not Store.add(ID, -3, PATH), "inválido: add negativo recusa")
	_check(not Store.add(&"", 1, PATH), "inválido: id vazio recusa")
	_check(not Store.consume(ID, 0, PATH), "inválido: consume(0) recusa")
	_check(not Store.consume(ID, -1, PATH), "inválido: consume negativo recusa")
	_check(Store.counts(PATH).is_empty(), "inválido: nada foi contabilizado")


func _test_bak_fallback() -> void:
	_check(Store.add(ID, 1, PATH), "bak: 1ª escrita")
	_check(Store.add(ID, 1, PATH), "bak: 2ª escrita (atual vira bak)")
	# Corrompe o arquivo principal: a leitura cai no `.bak`, que guarda o
	# estado anterior (1 unidade).
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("not-json{{")
	file.close()
	_check(Store.count(ID, PATH) == 1, "bak: leitura cai no backup (veio %d)" % Store.count(ID, PATH))
	# Escrita nova a partir do backup restaura um arquivo válido.
	_check(Store.add(ID, 1, PATH), "bak: regrava a partir do backup")
	_check(Store.count(ID, PATH) == 2, "bak: estado reconstruído (1 + 1)")


func _test_sanitize() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		"version": 1,
		"powerups": {"neg": -3, "frac": 2.5, "bool": true, "str": "x", "ok": 4.0},
	}))
	file.close()
	var counts: Dictionary = Store.counts(PATH)
	_check(not counts.has("neg"), "sanitiza: negativo vira 0 (sai do mapa)")
	_check(not counts.has("frac"), "sanitiza: não-inteiro vira 0")
	_check(not counts.has("bool"), "sanitiza: bool vira 0")
	_check(not counts.has("str"), "sanitiza: string vira 0")
	_check(int(counts.get("ok", 0)) == 4, "sanitiza: 4.0 aceito como 4")


func _test_write_failure() -> void:
	_check(not Store.add(ID, 5, BAD_PATH), "escrita falha: add retorna false")
	_check(Store.count(ID, BAD_PATH) == 0, "escrita falha: nada persistido")
	_check(not Store.consume(ID, 1, BAD_PATH), "escrita falha: consume retorna false")


func _cleanup() -> void:
	for base in [PATH, BAD_PATH]:
		for suffix in ["", ".tmp", ".bak"]:
			if FileAccess.file_exists(base + suffix):
				DirAccess.remove_absolute(base + suffix)
