class_name PowerUpStore
extends RefCounted
## Inventário persistido de PowerUps (quantidade por id).
##
## Arquivo: `user://powerups.json` — mesmo protocolo dos demais stores
## estáticos (docs/PLAN.md §1.7): leitura com fallback `.bak`,
## sanitização na leitura e escrita `.tmp → flush → bak → rename`
## (remove prévio no Windows). Dados puros, sem Nodes.
##
## Schema:
##   { "version": 1, "powerups": { "indestructible": 2 } }
##
## O store NÃO conhece o catálogo (aceita qualquer id não-vazio) nem as
## moedas: validação de preço é do PowerUpPurchase e débito/estorno são
## do CoinWallet — única dona do saldo (AGENTS.md §5.9).
## Reset da home NÃO zera este arquivo: compras são permanentes.

const STORE_PATH := "user://powerups.json"
const STORE_VERSION := 1


## Contagens por id, só com valores > 0 (ids zerados saem do mapa).
static func counts(path: String = STORE_PATH) -> Dictionary:
	var data := _read(path)
	var raw: Variant = data.get("powerups", {})
	var out := {}
	if raw is Dictionary:
		for key in (raw as Dictionary):
			var value := _sanitize_count((raw as Dictionary)[key])
			if value > 0:
				out[StringName(str(key))] = value
	return out


## Quantidade de `id` (0 quando ausente/zerado/inválido).
static func count(id: StringName, path: String = STORE_PATH) -> int:
	return int(counts(path).get(id, 0))


## Soma `amount` à unidade de `id`. Retorna false sem alterar nada quando
## `amount <= 0` ou quando a escrita falha (protocolo atômico: nenhum
## estado parcial persiste).
static func add(id: StringName, amount: int, path: String = STORE_PATH) -> bool:
	if amount <= 0 or String(id).is_empty():
		return false
	var all := counts(path)
	all[id] = int(all.get(id, 0)) + amount
	return _write(path, all)


## Consome 1 unidade de `id` (ou `amount`, para uso futuro). Retorna
## false sem alterar nada quando o estoque é insuficiente ou a escrita
## falha — o chamador trata como "nada aconteceu".
static func consume(id: StringName, amount: int = 1, path: String = STORE_PATH) -> bool:
	if amount <= 0:
		return false
	var all := counts(path)
	var current := int(all.get(id, 0))
	if current < amount:
		return false
	var remaining := current - amount
	if remaining > 0:
		all[id] = remaining
	else:
		all.erase(id)
	return _write(path, all)


## Lê e valida o arquivo. Retorna {} quando ausente/inválido (o backup
## `.bak` é a segunda tentativa, mesmo protocolo do ScoreProgressStore).
static func _read(path: String) -> Dictionary:
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var file := FileAccess.open(candidate, FileAccess.READ)
		if file == null:
			continue
		var parsed = JSON.parse_string(file.get_as_text())
		file.close()
		if parsed is Dictionary and (parsed as Dictionary).get("powerups") is Dictionary:
			return parsed as Dictionary
	return {}


## Normaliza os contadores lidos do disco (JSON decodifica números como
## float e pode trazer sujeira de versões futuras/antigas).
static func _sanitize_count(value: Variant) -> int:
	if value is bool:
		return 0
	if value is int:
		return maxi(0, value)
	if value is float and value == floor(value):
		return maxi(0, int(value))
	return 0


## Serializa e grava de forma atômica: escreve no `.tmp`, preserva o
## atual como `.bak` e renomeia por cima (remove prévio no Windows).
## Um crash deixa ou o inventário antigo ou o novo — nunca meio escrito.
static func _write(path: String, counts: Dictionary) -> bool:
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		push_warning("PowerUpStore: não foi possível escrever '%s'." % tmp)
		return false
	file.store_string(JSON.stringify({"version": STORE_VERSION, "powerups": counts}))
	file.flush()
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path + ".bak")
		DirAccess.copy_absolute(path, path + ".bak")
		DirAccess.remove_absolute(path)
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		push_warning("PowerUpStore: rename falhou (%s)." % error_string(err))
		return false
	return true
