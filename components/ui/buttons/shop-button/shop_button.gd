extends TextureButton

## Botão "Loja" da home: abre a tela da loja na seção padrão (Skins).
## Não toca em saldo nem em compras — apenas troca de cena; quem exibe o
## saldo é a própria pílula (WalletControl) instanciada na loja.

const SHOP_SCENE := "res://screens/shop.tscn"


func _ready() -> void:
	pressed.connect(_on_pressed)


func _on_pressed() -> void:
	InterfaceSoundManager.pluck()
	get_tree().change_scene_to_file(SHOP_SCENE)
