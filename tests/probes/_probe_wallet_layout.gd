extends SceneTree
## Sonda de layout: a cápsula com retângulo zero (âncora direita) cresce
## para o tamanho mínimo da conteúdo?

const WALLET_SCENE := preload("res://components/ui/wallet/WalletControl.tscn")

var failures := 0


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var wallet = WALLET_SCENE.instantiate()
	root.add_child(wallet)
	for _i in range(3):
		await process_frame
	print("WALLET_SIZE: ", wallet.size, " min: ", wallet.get_combined_minimum_size())
	print("WALLET_RECT: ", wallet.get_global_rect())
	print("WALLET_VISIBLE: ", wallet.visible)
	_check(wallet.size.x > 40.0, "largura > 40")
	_check(wallet.size.y > 30.0, "altura > 30")
	# Canto direito encostado em right -76 da janela (1280 => x = 1204).
	var rect: Rect2 = wallet.get_global_rect()
	_check(is_equal_approx(rect.end.x, 1280.0 - 76.0), "borda direita em 1204 (veio %s)" % rect.end.x)
	_check(is_equal_approx(rect.position.y, 24.0), "topo em 24 (veio %s)" % rect.position.y)
	wallet.queue_free()
	if failures == 0:
		print("WALLET_LAYOUT_PROBE: PASS")
	else:
		printerr("WALLET_LAYOUT_PROBE: FAIL (%d)" % failures)
	quit(failures)


func _check(cond: bool, label: String) -> void:
	if not cond:
		printerr("  [check] %s" % label)
		failures += 1
