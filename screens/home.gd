extends Control

## Home — apenas o wiring da pílula de moedas: tocar nela abre a loja na
## seção Moedas. A navegação dos botões de menu continua vivendo nos
## próprios componentes (Play/Levels/Shop/Settings), como sempre.
## Ver docs/PLAN.md §5.3.

const ShopScript := preload("res://screens/shop.gd")


func _ready() -> void:
	$Wallet.shop_pressed.connect(_on_wallet_shop_pressed)


func _on_wallet_shop_pressed() -> void:
	InterfaceSoundManager.pluck()
	ShopScript.requested_section = ShopScript.Section.COINS
	get_tree().change_scene_to_file(ShopScript.SHOP_SCENE)
