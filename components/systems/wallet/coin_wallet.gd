class_name CoinWallet
extends RefCounted
## Carteira de moedas do jogador: saldo, recompensas por fase, débito
## (compras) e estorno (reembolso compensatório de PowerUps).
##
## Arquivo: `user://wallet.json` (JSON, mesmo protocolo atômico do
## ScoreProgressStore: tmp → bak → rename). Dados puros, sem Nodes —
## lido/preloadado pelas telas como os demais stores estáticos.
##
## Regras de recompensa (docs/PLAN.md §3):
## - Concluir a fase (1ª vez): `BASE_COINS` (5).
## - Cada estrela ainda não reivindicada na fase: `STAR_COINS` (10/15/20).
## - A entrada por fase existe desde a 1ª concessão: sua presença marca a
##   base como paga e `stars` guarda o maior nível já reivindicado — a
##   rejogabilidade paga apenas o delta inédito.
##
## Garantias:
## - Concessão idempotente: mesma vitória duas vezes paga 0 na segunda.
## - Saldo e histórico gravados na MESMA escrita atômica — invariante
##   `coins == Σ levels[*].coins`.
## - Falha de escrita ⇒ nenhum estado persiste ⇒ retorna 0 (a próxima
##   vitória re-tenta; nunca duplica nem perde em silêncio).
## - Migração: sem wallet.json válido, semeia o histórico a partir do
##   ScoreProgressStore (jogadores com progresso antigo) sem pagar saldo
##   retroativo. A criação do arquivo É a migração (idempotente).

const ScoreProgressStoreScript := preload("res://components/systems/score/score_progress_store.gd")

const WALLET_PATH := "user://wallet.json"
const WALLET_VERSION := 1

## Recompensa-base por conclusão — paga uma única vez por fase.
const BASE_COINS := 5
## Bônus por estrela: índice 0 = 1ª, 1 = 2ª, 2 = 3ª.
const STAR_COINS := [10, 15, 20]


## Saldo atual. Nunca falha (sem arquivo válido migra/cria com padrões).
static func balance(path: String = WALLET_PATH, score_path: String = "") -> int:
	return int(load_wallet(path, score_path)["coins"])


## Concede as moedas INÉDITAS da vitória em `level` e persiste tudo numa
## única escrita atômica. Retorna o valor concedido (0 = nada novo — sem
## gravação). Idempotente por construção: a fonte da decisão é o próprio
## histórico da carteira.
static func claim_victory(level: int, stars: int, path: String = WALLET_PATH, score_path: String = "") -> int:
	# Fase inválida nunca concede (sandbox usa level_number=0 e é
	# barrado antes, aqui, por defesa).
	if level < 1:
		return 0
	var state := load_wallet(path, score_path)
	var key := str(level)
	var levels: Dictionary = state["levels"]
	var has_claimed := levels.has(key)
	var prior_stars := 0
	var prior_coins := 0
	if has_claimed:
		var entry: Dictionary = levels[key]
		prior_stars = int(entry["stars"])
		prior_coins = int(entry["coins"])
	var grant := coins_for_victory(prior_stars, has_claimed, stars)
	if grant <= 0:
		return 0
	var claimed_stars := clampi(stars, 0, 3)
	if has_claimed:
		claimed_stars = maxi(prior_stars, claimed_stars)
	levels[key] = {"stars": claimed_stars, "coins": prior_coins + grant}
	var next := {"coins": int(state["coins"]) + grant, "levels": levels}
	if not _write(path, next):
		return 0
	return grant


## Função pura (sem I/O): moedas que a vitória atual tem direito,
## considerando exclusivamente as conquistas ainda não reivindicadas.
static func coins_for_victory(prior_stars: int, has_claimed: bool, stars: int) -> int:
	var current := clampi(stars, 0, 3)
	var first_tier := 0
	var total := 0
	if not has_claimed:
		total += BASE_COINS
	else:
		first_tier = clampi(prior_stars, 0, 3)
	for i in range(first_tier, current):
		total += STAR_COINS[i]
	return total


## Débito de compra (PowerUpPurchase.buy). Retorna false sem alterar
## nada quando o valor é inválido ou o saldo é insuficiente.
static func spend(amount: int, path: String = WALLET_PATH, score_path: String = "") -> bool:
	if amount <= 0:
		return false
	var state := load_wallet(path, score_path)
	var coins := int(state["coins"])
	if coins < amount:
		return false
	return _write(path, {"coins": coins - amount, "levels": state["levels"]})


## Estorno/reembolso — espelho de `spend`. Usado pela transação de
## PowerUps (PowerUpPurchase) quando o débito foi bem-sucedido mas a
## gravação do inventário falhou: devolve as moedas para nunca haver
## "moeda debitada sem item". Retorna false sem alterar nada quando o
## valor é inválido ou a escrita falha.
static func credit(amount: int, path: String = WALLET_PATH, score_path: String = "") -> bool:
	if amount <= 0:
		return false
	var state := load_wallet(path, score_path)
	var coins := int(state["coins"])
	return _write(path, {"coins": coins + amount, "levels": state["levels"]})


## Zera saldo e histórico (botão Reset da home, junto com SaveManager e
## ScoreProgressStore). Diferente de claim, regrava sempre: o arquivo
## precisa existir com os padrões para a migração não repetir.
static func reset(path: String = WALLET_PATH) -> bool:
	return _write(path, {"coins": 0, "levels": {}})


## Carrega o estado {coins, levels}. Sem carteira válida (ausente ou
## corrompida) migra do histórico de estrelas e grava — a criação do
## arquivo é a migração, então uma segunda chamada não a repete.
static func load_wallet(path: String = WALLET_PATH, score_path: String = "") -> Dictionary:
	var data := _read(path)
	if not data.is_empty():
		return _sanitize(data)
	var state := _migrate_legacy(score_path)
	_write(path, state)
	return state


## Semente de compatibilidade: fases já concluídas (ScoreProgressStore)
## entram com as estrelas reivindicadas e coins = 0 — conquistas
## anteriores ao sistema nunca pagaram, logo não geram windfall
## retroativo, mas continuam valendo como base para deltas futuros.
static func _migrate_legacy(score_path: String) -> Dictionary:
	var resolved := score_path if not score_path.is_empty() else ScoreProgressStoreScript.STORE_PATH
	var records := ScoreProgressStoreScript.load_all(resolved)
	var levels := {}
	for key in records:
		var record := Dictionary(records[key])
		levels[str(key)] = {
			"stars": clampi(int(record.get("best_stars", 0)), 0, 3),
			"coins": 0,
		}
	return {"coins": 0, "levels": levels}


## Lê e valida um arquivo. Retorna {} quando ausente/inválido (o backup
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
		if parsed is Dictionary and (parsed as Dictionary).get("levels") is Dictionary:
			return parsed as Dictionary
	return {}


## Normaliza os campos lidos do disco (JSON decodifica números como
## float e pode trazer sujeira de versões futuras/antigas).
static func _sanitize(data: Dictionary) -> Dictionary:
	var levels := {}
	var raw: Variant = data.get("levels", {})
	if raw is Dictionary:
		for key in (raw as Dictionary):
			var entry: Variant = raw[key]
			if not (entry is Dictionary):
				continue
			levels[str(key)] = {
				"stars": clampi(int(entry.get("stars", 0)), 0, 3),
				"coins": _sanitize_coins(entry.get("coins", 0)),
			}
	return {"coins": _sanitize_coins(data.get("coins", 0)), "levels": levels}


## Saldo válido: inteiro >= 0 (aceita 2.0 como 2; rejeita bool).
static func _sanitize_coins(value: Variant) -> int:
	if value is bool:
		return 0
	if value is int:
		return maxi(0, value)
	if value is float and value == floor(value):
		return maxi(0, int(value))
	return 0


## Serializa e grava de forma atômica: escreve no `.tmp`, preserva o
## atual como `.bak` e renomeia por cima (remove prévio no Windows).
## Um crash deixa ou a carteira antiga ou a nova — nunca meio escrito.
static func _write(path: String, state: Dictionary) -> bool:
	var payload := {
		"version": WALLET_VERSION,
		"coins": int(state["coins"]),
		"levels": state["levels"],
	}
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		push_warning("CoinWallet: não foi possível escrever '%s'." % tmp)
		return false
	file.store_string(JSON.stringify(payload))
	file.flush()
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path + ".bak")
		DirAccess.copy_absolute(path, path + ".bak")
		DirAccess.remove_absolute(path)
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		push_warning("CoinWallet: rename falhou (%s)." % error_string(err))
		return false
	return true
