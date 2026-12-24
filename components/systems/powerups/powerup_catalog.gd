class_name PowerUpCatalog
extends RefCounted
## Catálogo declarativo de PowerUps — só dados, sem I/O e sem Nodes.
##
## O painel do HUD (PowerUpPanel) e o card da loja (PowerUpCard) montam
## suas slots a partir de `DEFINITIONS`, então adicionar o PowerUp #2 é
## UMA entrada aqui (mais o efeito, se houver): nenhuma cena precisa ser
## reconstruída. `MAX_VISIBLE` limita quantos slots o painel reserva
## (arquitetura preparada para ~5 sem prometer UI infinita).
##
## Chave do dicionário = id persistido em `user://powerups.json`
## (PowerUpStore) e enviado no sinal `powerup_activated(id)`.

## Indestrutível (PowerUp #1): protege os disparos durante toda a fase.
const ID_INDESTRUCTIBLE: StringName = &"indestructible"

## Máximo de slots visíveis no painel do HUD (ver docs/PLAN.md §7).
const MAX_VISIBLE := 5

## Defs: nome de apresentação, descrição (card da loja), preço em moedas
## e ícone (assets existentes — regra §9 do AGENTS.md: nada de arte nova).
const DEFINITIONS: Dictionary = {
	ID_INDESTRUCTIBLE: {
		"name": "Resistência",
		"description": (
			"Seus disparos atravessam ou ricocheteiam em obstáculos "
			+ "destrutivos sem serem destruídos, durante toda a fase."
		),
		"price": 50,
		"icon": preload("res://assets/sprite/powerups/indestructible/icon.jpeg"),
	},
}


## Ids na ordem do catálogo, limitados a `MAX_VISIBLE` — é o que o
## painel itera para construir as slots.
static func ids() -> Array:
	var out: Array = []
	for id in DEFINITIONS:
		out.append(id)
		if out.size() >= MAX_VISIBLE:
			break
	return out


## Def completa de `id` ({} quando o id não existe no catálogo).
static func definition(id: StringName) -> Dictionary:
	var found: Variant = DEFINITIONS.get(id)
	return found as Dictionary if found is Dictionary else {}


static func has_id(id: StringName) -> bool:
	return DEFINITIONS.has(id)


## Preço em moedas; -1 para id desconhecido (o comprador recusa).
static func price(id: StringName) -> int:
	return int(definition(id).get("price", -1))


static func display_name(id: StringName) -> String:
	return str(definition(id).get("name", ""))


static func description(id: StringName) -> String:
	return str(definition(id).get("description", ""))


static func icon(id: StringName) -> Texture2D:
	var found: Variant = definition(id).get("icon")
	return found as Texture2D if found is Texture2D else null
