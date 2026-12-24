extends SceneTree
## Teste da transação de compra de PowerUps (PowerUpPurchase.buy):
## saldo insuficiente não mexe em nada, saldo suficiente debita o preço
## e soma 1 unidade, id desconhecido é recusado e a FALHA de escrita do
## inventário reembolsa o débito (reembolso compensatório, docs/PLAN.md
## D4) — as invariantes "nunca item sem débito / nunca moeda sem item".
##
## Rodar:
##   godot --headless --path . -s res://components/systems/powerups/tests/powerup_purchase_test.gd
## Saída: "POWERUP_PURCHASE_TEST: PASS" (exit 0) ou FAIL com detalhes (exit 1).

const Purchase := preload("res://components/systems/powerups/powerup_purchase.gd")
const Store := preload("res://components/systems/powerups/powerup_store.gd")
const Catalog := preload("res://components/systems/powerups/powerup_catalog.gd")
const Wallet := preload("res://components/systems/wallet/coin_wallet.gd")

const WALLET_PATH := "user://powerup_purchase_wallet.json"
const SCORE_PATH := "user://powerup_purchase_score.json"
const STORE_PATH := "user://powerup_purchase_store.json"
## Caminho impossível p/ o inventário: o débito passa e a gravação do
## item falha — é o caso do reembolso compensatório.
const BAD_STORE_PATH := "res://__powerup_purchase_missing_dir__/powerups.json"

const ID: StringName = &"indestructible"
const PRICE := 50

var failures := 0


func _init() -> void:
	_cleanup()
	_test_catalog_price()
	_test_insufficient_balance()
	_test_success()
	_test_unknown_id()
	_test_write_failure_refunds()
	_cleanup()
	if failures == 0:
		print("POWERUP_PURCHASE_TEST: PASS")
	quit(failures)


func _check(cond: bool, label: String) -> void:
	if not cond:
		failures += 1
		printerr("[powerup-buy] %s" % label)


func _balance() -> int:
	return Wallet.balance(WALLET_PATH, SCORE_PATH)


func _stock() -> int:
	return Store.count(ID, STORE_PATH)


func _set_balance(coins: int) -> void:
	_check(Wallet.reset(WALLET_PATH), "setup: zera carteira")
	if coins > 0:
		_check(Wallet.credit(coins, WALLET_PATH, SCORE_PATH), "setup: seed de saldo")


func _test_catalog_price() -> void:
	_check(Catalog.price(ID) == PRICE, "catálogo: preço do indestructible = %d" % PRICE)
	_check(Catalog.price(&"nao-existe") == -1, "catálogo: id desconhecido = -1")
	_check(Catalog.ids().size() == 1, "catálogo: 1 item hoje (veio %d)" % Catalog.ids().size())


func _test_insufficient_balance() -> void:
	_set_balance(0)
	_check(not Purchase.buy(ID, WALLET_PATH, SCORE_PATH, STORE_PATH),
		"saldo 0: compra recusa")
	_check(_balance() == 0, "saldo 0: saldo intacto")
	_check(_stock() == 0, "saldo 0: inventário intacto")

	_set_balance(PRICE - 1)
	_check(not Purchase.buy(ID, WALLET_PATH, SCORE_PATH, STORE_PATH),
		"saldo 49: compra recusa")
	_check(_balance() == PRICE - 1, "saldo 49: saldo intacto (não debita)")
	_check(_stock() == 0, "saldo 49: inventário intacto")


func _test_success() -> void:
	_set_balance(PRICE)
	_check(Purchase.buy(ID, WALLET_PATH, SCORE_PATH, STORE_PATH), "saldo 50: compra ok")
	_check(_balance() == 0, "saldo 50: debita exatamente 50")
	_check(_stock() == 1, "saldo 50: soma 1 unidade")
	# Segunda compra sem saldo: recusa e não duplica nada.
	_check(not Purchase.buy(ID, WALLET_PATH, SCORE_PATH, STORE_PATH),
		"saldo 0 pós-compra: recusa")
	_check(_stock() == 1, "saldo 0 pós-compra: inventário não muda")
	# Acumula quando há saldo de novo.
	_set_balance(0)
	_check(Wallet.credit(2 * PRICE, WALLET_PATH, SCORE_PATH), "setup: 100 moedas")
	_check(Purchase.buy(ID, WALLET_PATH, SCORE_PATH, STORE_PATH), "100 moedas: 1ª compra")
	_check(Purchase.buy(ID, WALLET_PATH, SCORE_PATH, STORE_PATH), "100 moedas: 2ª compra")
	_check(_balance() == 0, "100 moedas: saldo esgotado")
	_check(_stock() == 3, "100 moedas: 3 unidades no total")


func _test_unknown_id() -> void:
	_set_balance(100)
	_check(not Purchase.buy(&"nao-existe", WALLET_PATH, SCORE_PATH, STORE_PATH),
		"id desconhecido: recusa")
	_check(_balance() == 100, "id desconhecido: saldo intacto")
	_check(_stock() == 3, "id desconhecido: inventário intacto")


func _test_write_failure_refunds() -> void:
	_set_balance(PRICE)
	_check(not Purchase.buy(ID, WALLET_PATH, SCORE_PATH, BAD_STORE_PATH),
		"escrita falha: compra retorna false")
	_check(_balance() == PRICE, "escrita falha: 50 moedas REEMBOLSADAS")
	_check(_stock() == 3, "escrita falha: inventário real intacto")
	# Idempotência do erro: repetir a falha não desconta nem duplica.
	_check(not Purchase.buy(ID, WALLET_PATH, SCORE_PATH, BAD_STORE_PATH),
		"escrita falha: repetição continua false")
	_check(_balance() == PRICE, "escrita falha: saldo segue reembolsado")
	_check(_stock() == 3, "escrita falha: inventário segue intacto")


func _cleanup() -> void:
	for base in [WALLET_PATH, SCORE_PATH, STORE_PATH, BAD_STORE_PATH]:
		for suffix in ["", ".tmp", ".bak"]:
			if FileAccess.file_exists(base + suffix):
				DirAccess.remove_absolute(base + suffix)
