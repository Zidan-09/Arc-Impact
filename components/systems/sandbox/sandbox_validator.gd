class_name SandboxValidator extends RefCounted
## Particiona GridLevelValidator.validate em hard (bloqueiam Teste) e
## soft (avisos). Sem RNG, sem Nodes — só leitura da grade.

const HARD_ERRORS: Array[String] = [
	GridLevelValidator.ERR_NO_CANNON,
	GridLevelValidator.ERR_CANNON_SIDE,
	GridLevelValidator.ERR_CANNON_FLOATING,
	GridLevelValidator.ERR_MUZZLE_BLOCKED,
	GridLevelValidator.ERR_NO_TARGET,
	GridLevelValidator.ERR_TARGET_ON_FLOOR,
	GridLevelValidator.ERR_TARGET_TOO_CLOSE,
	GridLevelValidator.ERR_NO_FLOOR,
	GridLevelValidator.ERR_FLOOR_GAP,
	GridLevelValidator.ERR_SPIKE_UNANCHORED,
	GridLevelValidator.ERR_SPIKE_BLOCKED,
]

const HARD_MESSAGES := {
	"NO_CANNON": "Falta o canhão (pinte 1 na zona esquerda)",
	"NO_TARGET": "Falta o alvo (pinte 1 no lado direito)",
	"CANNON_SIDE": "Canhão fora da zona esquerda",
	"CANNON_FLOATING": "Canhão sem Floor embaixo",
	"MUZZLE_BLOCKED": "Boca do canhão bloqueada (2 células à frente)",
	"TARGET_ON_FLOOR": "Alvo na linha do Floor",
	"TARGET_TOO_CLOSE": "Alvo perto demais do canhão",
	"NO_FLOOR": "Sem Floor",
	"FLOOR_GAP": "Base do Floor com buraco",
	"SPIKE_UNANCHORED": "Espinho sem estrutura de apoio",
	"SPIKE_BLOCKED": "Espinho bloqueado na frente",
}

const SOFT_MESSAGES := {
	"FLOOR_FLAT": "Floor sem relevo (fase plana)",
	"OBSTACLE_FLOATING": "Peça flutuando (sem conexão com o Floor)",
	"STRUCTURE_ISOLATED": "Viga isolada",
	"TRIVIAL": "Fase pode estar fácil demais",
	"DIRECT_OPEN": "Reta canhão→alvo aberta",
	"WRONG_MATERIAL": "Material fora do desafio",
	"WRONG_BLOCKER": "Bloqueio com material inadequado",
	"UNREACHABLE": "Alvo pode estar inalcançável",
	"NO_VIABLE_PATH": "Pode não caber na munição",
	"HIGH_ARC_FREE": "Arco alto livre (mirar p/ cima resolve)",
}


static func validate(grid: GridState, ammo: int = 3) -> Dictionary:
	var result := GridLevelValidator.validate(grid, ammo)
	var errors: Array = result.get("errors", [])
	var hard: Array[String] = []
	var soft: Array[String] = []
	for e in errors:
		var code := String(e)
		if code in HARD_ERRORS:
			hard.append(code)
		else:
			soft.append(code)
	var msgs: Array[String] = []
	for code in hard:
		msgs.append(String(HARD_MESSAGES.get(code, code)))
	return {"ok": hard.is_empty(), "hard": hard, "soft": soft, "message": "\n".join(msgs) if not msgs.is_empty() else "Pronta para testar"}


## Caminho BARATO: só as checagens estruturais (piso/canhão/alvo, O(grade),
## SEM `sample_arcs`) — o que o editor precisa a cada célula pintada. `ok`,
## `hard` e `message` saem IDÊNTICOS aos do validate() completo (os códigos
## soft nunca entram em ok nem na mensagem); `soft` volta vazio — quem
## completa os avisos é o validate() completo, agendado em debounce pelo
## editor. Motivo (medido em tests/sandbox_perf_probe.gd): validate completo
## com estrutura limpa = ~19ms no desktop (bem mais no Android) rodando
## dentro do handler de toque, várias vezes por frame em arrastos.
static func validate_hard(grid: GridState) -> Dictionary:
	var hard: Array[String] = []
	for e in GridLevelValidator.structural_errors(grid):
		var code := String(e)
		if code in HARD_ERRORS:
			hard.append(code)
	var msgs: Array[String] = []
	for code in hard:
		msgs.append(String(HARD_MESSAGES.get(code, code)))
	return {"ok": hard.is_empty(), "hard": hard, "soft": [], "message": "\n".join(msgs) if not msgs.is_empty() else "Pronta para testar"}


static func hard_message(code: String) -> String:
	return String(HARD_MESSAGES.get(code, code))


static func soft_message(code: String) -> String:
	return String(SOFT_MESSAGES.get(code, code))
