extends SceneTree
## Teste unitário do CoinWallet — regras de recompensa, idempotência,
## migração de saves antigos, débito, reset e arquivo corrompido.
##
## Rodar:
##   godot --headless --path . -s res://components/systems/wallet/tests/coin_wallet_test.gd
## Saída: "COIN_WALLET_TEST: PASS" (exit 0) ou FAIL com detalhes (exit 1).

const Wallet := preload("res://components/systems/wallet/coin_wallet.gd")
const Store := preload("res://components/systems/score/score_progress_store.gd")

const PATH := "user://coin_wallet_test.json"
const SCORE_PATH := "user://coin_wallet_test_score.json"
const MIG_PATH := "user://coin_wallet_test_mig.json"
const MIG_SCORE_PATH := "user://coin_wallet_test_mig_score.json"
const CORRUPT_PATH := "user://coin_wallet_test_corrupt.json"
const CORRUPT_SCORE_PATH := "user://coin_wallet_test_corrupt_score.json"
## Caminho impossível (diretório inexistente em res://): a escrita falha
## e o teste garante que a concessão não contabiliza nada nesse caso.
const BAD_PATH := "res://__coin_wallet_missing_dir__/wallet.json"

var failures := 0


func _init() -> void:
	_cleanup()
	_test_pure_rules()
	_test_first_completion()
	_test_incremental()
	_test_replay_lower_stars()
	_test_invariant()
	_test_write_failure()
	_test_migration()
	_test_spend()
	_test_credit()
	_test_reset()
	_test_corrupt_file()
	_test_level_guard()
	_cleanup()
	if failures == 0:
		print("COIN_WALLET_TEST: PASS")
	quit(failures)


func _check(cond: bool, label: String) -> void:
	if not cond:
		failures += 1
		printerr("[wallet] %s" % label)


func _test_pure_rules() -> void:
	_check(Wallet.coins_for_victory(0, false, 0) == 5, "pura: base sozinha")
	_check(Wallet.coins_for_victory(0, false, 3) == 50, "pura: 1ª conclusão 3★ = 50")
	_check(Wallet.coins_for_victory(0, true, 0) == 0, "pura: repetir 0★ = 0")
	_check(Wallet.coins_for_victory(0, true, 1) == 10, "pura: base já paga, +1ª estrela")
	_check(Wallet.coins_for_victory(1, true, 3) == 35, "pura: 1★→3★ = 15+20")
	_check(Wallet.coins_for_victory(2, true, 2) == 0, "pura: 2★→2★ = 0")
	_check(Wallet.coins_for_victory(3, true, 1) == 0, "pura: 3★→1★ = 0")


func _test_first_completion() -> void:
	_check(Wallet.claim_victory(1, 0, PATH, SCORE_PATH) == 5, "1ª: 0★ = 5")
	_check(Wallet.balance(PATH, SCORE_PATH) == 5, "1ª: saldo 5")
	_check(Wallet.claim_victory(2, 1, PATH, SCORE_PATH) == 15, "1ª: 1★ = 15")
	_check(Wallet.claim_victory(3, 2, PATH, SCORE_PATH) == 30, "1ª: 2★ = 30")
	_check(Wallet.claim_victory(4, 3, PATH, SCORE_PATH) == 50, "1ª: 3★ = 50")
	_check(Wallet.balance(PATH, SCORE_PATH) == 100, "1ª: saldo 100")


func _test_incremental() -> void:
	_check(Wallet.reset(PATH), "incremental: reset")
	_check(Wallet.claim_victory(5, 1, PATH, SCORE_PATH) == 15, "inc: 1ª conclusão 1★ = 15")
	_check(Wallet.claim_victory(5, 2, PATH, SCORE_PATH) == 15, "inc: 1★→2★ = +15")
	_check(Wallet.claim_victory(5, 3, PATH, SCORE_PATH) == 20, "inc: 2★→3★ = +20")
	_check(Wallet.claim_victory(5, 3, PATH, SCORE_PATH) == 0, "inc: repetir 3★ = 0")
	_check(Wallet.balance(PATH, SCORE_PATH) == 50, "inc: saldo 50 (máx da fase)")
	var levels: Dictionary = Wallet.load_wallet(PATH, SCORE_PATH)["levels"]
	_check(int(Dictionary(levels["5"])["stars"]) == 3, "inc: histórico monotônico (3★)")


func _test_replay_lower_stars() -> void:
	_check(Wallet.reset(PATH), "rejoga: reset")
	# Cenário 3 do plano: 3★ primeiro, depois 1★ → 0.
	_check(Wallet.claim_victory(6, 3, PATH, SCORE_PATH) == 50, "rejoga: 1ª 3★ = 50")
	_check(Wallet.claim_victory(6, 1, PATH, SCORE_PATH) == 0, "rejoga: 3★→1★ = 0")
	_check(Wallet.claim_victory(6, 0, PATH, SCORE_PATH) == 0, "rejoga: 3★→0★ = 0")
	# Cenário 4 do plano: 1★ primeiro, depois 0★ → 0.
	_check(Wallet.claim_victory(7, 1, PATH, SCORE_PATH) == 15, "rejoga: 1ª 1★ = 15")
	_check(Wallet.claim_victory(7, 0, PATH, SCORE_PATH) == 0, "rejoga: 1★→0★ = 0")
	_check(Wallet.balance(PATH, SCORE_PATH) == 65, "rejoga: saldo 50+15")


func _test_invariant() -> void:
	_check(Wallet.reset(PATH), "invariante: reset")
	Wallet.claim_victory(1, 1, PATH, SCORE_PATH)
	Wallet.claim_victory(1, 3, PATH, SCORE_PATH)
	Wallet.claim_victory(2, 0, PATH, SCORE_PATH)
	Wallet.claim_victory(2, 2, PATH, SCORE_PATH)
	var state := Wallet.load_wallet(PATH, SCORE_PATH)
	var sum := 0
	for key in state["levels"]:
		sum += int(Dictionary(state["levels"][key])["coins"])
	_check(sum == int(state["coins"]), "invariante: coins == Σ levels[*].coins (%d != %d)" % [sum, int(state["coins"])])
	_check(int(state["coins"]) == 80, "invariante: saldo 15+35+5+25 = 80")


func _test_write_failure() -> void:
	var grant := Wallet.claim_victory(1, 3, BAD_PATH, SCORE_PATH)
	_check(grant == 0, "escrita falha: concede 0 (não contabiliza)")


func _test_migration() -> void:
	Store.record_best(1, 3000, 3, MIG_SCORE_PATH)
	Store.record_best(2, 1500, 1, MIG_SCORE_PATH)
	_check(Wallet.balance(MIG_PATH, MIG_SCORE_PATH) == 0, "migração: saldo inicial 0")
	var levels: Dictionary = Wallet.load_wallet(MIG_PATH, MIG_SCORE_PATH)["levels"]
	_check(int(Dictionary(levels["1"])["stars"]) == 3, "migração: fase 1 semeada com 3★")
	_check(int(Dictionary(levels["1"])["coins"]) == 0, "migração: sem saldo retroativo")
	_check(int(Dictionary(levels["2"])["stars"]) == 1, "migração: fase 2 semeada com 1★")
	# Deltas continuam valendo para o jogador legado.
	_check(Wallet.claim_victory(2, 3, MIG_PATH, MIG_SCORE_PATH) == 35, "migração: 1★→3★ = +35")
	_check(Wallet.claim_victory(1, 3, MIG_PATH, MIG_SCORE_PATH) == 0, "migração: 3★→3★ = 0")
	_check(Wallet.balance(MIG_PATH, MIG_SCORE_PATH) == 35, "migração: saldo 35")
	# Arquivo da carteira já existe: apagar o score NÃO re-semeia
	# (senão a fase 2 pagaria de novo como se nunca tivesse sido paga).
	DirAccess.remove_absolute(MIG_SCORE_PATH)
	_check(Wallet.claim_victory(2, 3, MIG_PATH, MIG_SCORE_PATH) == 0, "migração: idempotente (não re-semeia)")


func _test_spend() -> void:
	_check(Wallet.reset(PATH), "spend: reset")
	Wallet.claim_victory(1, 3, PATH, SCORE_PATH)
	_check(Wallet.spend(30, PATH, SCORE_PATH), "spend: débito válido")
	_check(Wallet.balance(PATH, SCORE_PATH) == 20, "spend: saldo 20 após débito")
	var levels: Dictionary = Wallet.load_wallet(PATH, SCORE_PATH)["levels"]
	_check(levels.has("1"), "spend: histórico preservado")
	_check(not Wallet.spend(30, PATH, SCORE_PATH), "spend: saldo insuficiente recusa")
	_check(Wallet.balance(PATH, SCORE_PATH) == 20, "spend: saldo intacto após recusa")
	_check(not Wallet.spend(0, PATH, SCORE_PATH), "spend: zero recusa")
	_check(not Wallet.spend(-5, PATH, SCORE_PATH), "spend: negativo recusa")


func _test_credit() -> void:
	_check(Wallet.reset(PATH), "credit: reset")
	_check(not Wallet.credit(0, PATH, SCORE_PATH), "credit: zero recusa")
	_check(not Wallet.credit(-5, PATH, SCORE_PATH), "credit: negativo recusa")
	_check(Wallet.credit(50, PATH, SCORE_PATH), "credit: reembolso válido")
	_check(Wallet.balance(PATH, SCORE_PATH) == 50, "credit: saldo 50 após estorno")
	var levels: Dictionary = Wallet.load_wallet(PATH, SCORE_PATH)["levels"]
	_check(levels.is_empty(), "credit: histórico preservado (vazio)")
	# Espelho do spend: débito seguido de estorno restaura o saldo exato
	# (é o caminho do reembolso compensatório de PowerUpPurchase).
	_check(Wallet.reset(PATH), "credit: reset p/ ciclo espelho")
	_check(Wallet.claim_victory(8, 3, PATH, SCORE_PATH) == 50, "credit: seed 50 via vitória")
	_check(Wallet.spend(30, PATH, SCORE_PATH), "credit: débito p/ teste")
	_check(Wallet.credit(30, PATH, SCORE_PATH), "credit: estorno p/ teste")
	_check(Wallet.balance(PATH, SCORE_PATH) == 50, "credit: saldo restaurado ao centavo")


func _test_reset() -> void:
	_check(Wallet.reset(PATH), "reset: grava")
	_check(Wallet.balance(PATH, SCORE_PATH) == 0, "reset: saldo 0")
	var levels: Dictionary = Wallet.load_wallet(PATH, SCORE_PATH)["levels"]
	_check(levels.is_empty(), "reset: histórico vazio")


func _test_corrupt_file() -> void:
	var file := FileAccess.open(CORRUPT_PATH, FileAccess.WRITE)
	file.store_string("not-json{{")
	file.close()
	_check(Wallet.balance(CORRUPT_PATH, CORRUPT_SCORE_PATH) == 0, "corrompido: volta ao padrão")
	var levels: Dictionary = Wallet.load_wallet(CORRUPT_PATH, CORRUPT_SCORE_PATH)["levels"]
	_check(levels.is_empty(), "corrompido: sem histórico fantasma")


func _test_level_guard() -> void:
	_check(Wallet.claim_victory(0, 3, PATH, SCORE_PATH) == 0, "guarda: fase 0 (sandbox) não concede")
	_check(Wallet.claim_victory(-1, 3, PATH, SCORE_PATH) == 0, "guarda: fase negativa não concede")


func _cleanup() -> void:
	for base in [PATH, SCORE_PATH, MIG_PATH, MIG_SCORE_PATH, CORRUPT_PATH, CORRUPT_SCORE_PATH]:
		for suffix in ["", ".tmp", ".bak"]:
			if FileAccess.file_exists(base + suffix):
				DirAccess.remove_absolute(base + suffix)
