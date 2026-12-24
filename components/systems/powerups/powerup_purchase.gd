class_name PowerUpPurchase
extends RefCounted
## Transação de compra de PowerUps (loja): orquestra CoinWallet +
## PowerUpStore com reembolso compensatório (docs/PLAN.md D4).
##
## Transação entre DOIS arquivos não é atômica, então o invariante é
## garantido por sequência:
##   1. validação de saldo (CoinWallet.balance) e de preço (catálogo);
##   2. CoinWallet.spend — false aborta sem nada mudado;
##   3. PowerUpStore.add — se a escrita do inventário falhar,
##      CoinWallet.credit devolve o débito e a compra retorna false.
##
## Invariantes: nunca item sem débito e nunca moeda debitada sem item.
## Caminhos injetáveis para teste (nenhum leitor direto dos .json).

static func buy(
	id: StringName,
	wallet_path: String = CoinWallet.WALLET_PATH,
	wallet_score_path: String = "",
	store_path: String = PowerUpStore.STORE_PATH
) -> bool:
	var price := PowerUpCatalog.price(id)
	if price <= 0:
		# Id desconhecido ou preço inválido: nada de débito.
		return false
	if CoinWallet.balance(wallet_path, wallet_score_path) < price:
		return false
	if not CoinWallet.spend(price, wallet_path, wallet_score_path):
		return false
	if not PowerUpStore.add(id, 1, store_path):
		# Débito ok, inventário falhou: estorna para não perder a moeda.
		CoinWallet.credit(price, wallet_path, wallet_score_path)
		return false
	return true
