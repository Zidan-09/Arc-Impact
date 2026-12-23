class_name GridLevelValidator extends RefCounted
## Validação explícita da fase lógica ANTES de aceitar (rejeita e
## regenera; nunca corrige). Opera sobre a grade + posições físicas
## derivadas dela com os parâmetros reais do jogo (gravidade, boca do
## canhão, corpo do alvo) — sem inventar física paralela: o teste de
## alcance é balística pura com os números de `Cannon`/`ProjectSettings`.

const ERR_NO_FLOOR := "NO_FLOOR"
const ERR_FLOOR_GAP := "FLOOR_GAP"
const ERR_FLOOR_FLAT := "FLOOR_FLAT"
const ERR_NO_CANNON := "NO_CANNON"
const ERR_CANNON_SIDE := "CANNON_SIDE"
const ERR_CANNON_FLOATING := "CANNON_FLOATING"
const ERR_NO_TARGET := "NO_TARGET"
const ERR_TARGET_ON_FLOOR := "TARGET_ON_FLOOR"
const ERR_TARGET_TOO_CLOSE := "TARGET_TOO_CLOSE"
const ERR_OBSTACLE_FLOATING := "OBSTACLE_FLOATING"
const ERR_STRUCTURE_ISOLATED := "STRUCTURE_ISOLATED"
const ERR_TRIVIAL := "TRIVIAL"
const ERR_DIRECT_OPEN := "DIRECT_OPEN"
const ERR_UNREACHABLE := "UNREACHABLE"
const ERR_MUZZLE_BLOCKED := "MUZZLE_BLOCKED"
const ERR_WRONG_MATERIAL := "WRONG_MATERIAL"
const ERR_NO_VIABLE_PATH := "NO_VIABLE_PATH"
const ERR_HIGH_ARC_FREE := "HIGH_ARC_FREE"
const ERR_WRONG_BLOCKER := "WRONG_BLOCKER"
## Espinho sem estrutura de apoio (base não é FLOOR/STONE/METAL/STRUCTURE).
const ERR_SPIKE_UNANCHORED := "SPIKE_UNANCHORED"
## Espinho com o ápice bloqueado (célula à frente ocupada ou fora da grade).
const ERR_SPIKE_BLOCKED := "SPIKE_BLOCKED"

const BULLET_RADIUS := 10.0
## Velocidade de saída da bala (Cannon, sem multiplicador de força).
const BULLET_SPEED := 2000.0
## Velocidade retida ao atravessar uma célula: vidro (0.85) e pedra no
## 2º hit (0.85) deixam a bala passar desacelerada — o arco encurta.
const PASS_RETAIN := 0.85
## Ângulo a partir do qual o arco é ALTO: a trajetória de "mire para
## cima e ajuste a força". Abaixo disso, o arco raso é "encontrar a
## abertura" (desafio de mira) — por isso o arco alto é tratado à parte.
const HIGH_ARC_MIN_ANGLE := 45.0
## Limite de arcos ALTOs LIVRES (sem tocar em obstáculo algum) num
## arquétipo que exige bloqueio. 0 = qualquer arco alto livre já é
## rejeitado: ele é a solução de "mire para cima e ajuste a força" que
## homogeneiza as fases. A fase precisa fechar o por-cima e obrigar o
## jogador a encontrar a abertura, destruir ou rebater.
const MAX_FREE_HIGH_ARCS := 0
## Distância mínima canhão↔alvo (Manhattan) EM CÉLULAS-BASE de 128px;
## convertida na hora do teste por `GridState.to_cells()` para valer a
## mesma distância física em qualquer resolução.
const MIN_CANNON_TARGET_CELLS := 5
## Teto de ricochetes simulados por trajetória. O metal devolve a bala
## com restituição 1 / atrito 0 (sem perda de energia), então sem teto a
## simulação poderia quicar indefinidamente; 4 é folgado para as fases
## geradas (a solução típica usa 1 rebote) e mantém o laço finito.
const MAX_BOUNCES := 4
## Empurrão (px) após o ricochete: maior que a divisão de célula para o
## próximo passo nascer FORA do metal e não re-refletir na mesma face.
const CONTACT_EPSILON := 1.0


## `arcs` opcional: métricas já amostradas por `sample_arcs` (o gerador
## amostra UMA vez com `AmmoBalancer.MAX_AMMO` e reaproveita aqui — sem
## simular o envelope duas vezes por candidato). Quando ausente, a
## amostra é feita com o próprio `ammo`.
static func validate(grid: GridState, ammo: int = 3, arcs: Dictionary = {}) -> Dictionary:
	var errors := structural_errors(grid)
	_check_connectivity(grid, errors)
	_check_challenge(grid, errors)
	if errors.is_empty():
		var metrics := arcs
		if metrics.is_empty():
			metrics = sample_arcs(grid, ammo)
		_check_ballistics(grid, ammo, errors, metrics)
	return {"ok": errors.is_empty(), "errors": errors}


## Checagens ESTRUTURAIS baratas (piso/canhão/alvo/espinho): O(grade), sem BFS
## e, sobretudo, sem `sample_arcs` (a simulação balística, que custa ~19ms no
## desktop e é o gargalo do editor Sandbox no Android — ver
## `components/systems/sandbox/tests/sandbox_perf_probe.gd`). Produzem todos os
## códigos "hard" do `SandboxValidator` (HARD_ERRORS) na MESMA ordem do
## `validate()` — quem precisa só do ok/mensagem por célula usa isto; os
## avisos soft (conectividade/desafio/balística) ficam no validate completo.
static func structural_errors(grid: GridState) -> Array[String]:
	var errors: Array[String] = []
	_check_floor(grid, errors)
	_check_cannon(grid, errors)
	_check_target(grid, errors)
	_check_spikes(grid, errors)
	return errors


## Espinhos: base apoiada em estrutura (FLOOR/STONE/METAL/STRUCTURE) e
## ápice apontando para célula vazia DENTRO da grade. Barato (O(grade), sem
## BFS), por isso mora em `structural_errors` — caminho "hard" do editor
## Sandbox (bloqueia Testar). Para no PRIMEIRO erro, como as demais
## checagens estruturais.
static func _check_spikes(grid: GridState, errors: Array[String]) -> void:
	for row in grid.rows:
		for col in grid.cols:
			var v := grid.get_cell(col, row)
			if not GridState.is_spike(v):
				continue
			var base := GridState.spike_base_offset(v)
			var base_cell := Vector2i(col + base.x, row + base.y)
			if not grid.in_bounds(base_cell.x, base_cell.y) \
					or not GridState.is_spike_anchor(grid.get_cell(base_cell.x, base_cell.y)):
				errors.append(ERR_SPIKE_UNANCHORED)
				return
			var tip := Vector2i(col, row) - base
			if not grid.in_bounds(tip.x, tip.y) \
					or grid.get_cell(tip.x, tip.y) != GridState.Cell.EMPTY:
				errors.append(ERR_SPIKE_BLOCKED)
				return


## Posição física do canhão: centro da célula, exatamente uma célula
## acima do centro do apoio (pé no topo do Floor, sem offsets mágicos).
static func cannon_world_pos(grid: GridState) -> Vector2:
	var c := grid.find_first(GridState.Cell.CANNON)
	if c.x < 0:
		return Vector2.ZERO
	var support_row := c.y + 1
	while support_row < grid.rows and grid.get_cell(c.x, support_row) != GridState.Cell.FLOOR:
		support_row += 1
	if support_row >= grid.rows:
		return grid.world_pos(c.x, c.y)
	var support := grid.world_pos(c.x, support_row)
	return Vector2(support.x, support.y - GridState.CELL_SIZE)


static func target_world_pos(grid: GridState) -> Vector2:
	var t := grid.find_first(GridState.Cell.TARGET)
	if t.x < 0:
		return Vector2.ZERO
	return grid.world_pos(t.x, t.y)


static func _check_floor(grid: GridState, errors: Array[String]) -> void:
	for col in grid.cols:
		if grid.get_cell(col, grid.rows - 1) != GridState.Cell.FLOOR:
			errors.append(ERR_FLOOR_GAP)
			return
	var relief := 0
	for col in grid.cols:
		if grid.floor_height_at(col) > 0:
			relief += 1
	# Piso precisa de relevo em pelo menos 1 célula-base de largura.
	if relief < GridState.to_cells(1):
		errors.append(ERR_FLOOR_FLAT)


static func _check_cannon(grid: GridState, errors: Array[String]) -> void:
	var cannons := grid.find_all(GridState.Cell.CANNON)
	if cannons.size() != 1:
		errors.append(ERR_NO_CANNON)
		return
	var c: Vector2i = cannons[0]
	# Zona do canhão: 4 células-base a partir da borda esquerda.
	if c.x < 0 or c.x > GridState.to_cells(4) - 1:
		errors.append(ERR_CANNON_SIDE)
	if c.y >= grid.rows - 1:
		errors.append(ERR_CANNON_FLOATING)
		return
	if grid.get_cell(c.x, c.y + 1) != GridState.Cell.FLOOR:
		errors.append(ERR_CANNON_FLOATING)
	# Boca do canhão: as duas células à frente precisam estar livres.
	# Topológico (em volta da própria boca, cuja arte encolhe com a
	# célula), não medida física de arena — não escala com RESOLUTION.
	for dx in [1, 2]:
		var v := grid.get_cell(c.x + dx, c.y)
		if v != GridState.Cell.EMPTY and v != -1:
			errors.append(ERR_MUZZLE_BLOCKED)
			break


static func _check_target(grid: GridState, errors: Array[String]) -> void:
	var targets := grid.find_all(GridState.Cell.TARGET)
	if targets.size() != 1:
		errors.append(ERR_NO_TARGET)
		return
	var t: Vector2i = targets[0]
	if t.y >= grid.rows - 1:
		errors.append(ERR_TARGET_ON_FLOOR)
	var c := grid.find_first(GridState.Cell.CANNON)
	if c.x >= 0 and abs(c.x - t.x) + abs(c.y - t.y) < GridState.to_cells(MIN_CANNON_TARGET_CELLS):
		# Distância de Manhattan mínima canhão↔alvo.
		errors.append(ERR_TARGET_TOO_CLOSE)


static func _connected_to_floor(grid: GridState) -> Dictionary:
	# BFS 4-dir a partir de todas as células de Floor.
	var reached := {}
	var queue: Array[Vector2i] = []
	for row in grid.rows:
		for col in grid.cols:
			var v := grid.get_cell(col, row)
			if v == GridState.Cell.FLOOR:
				var key := Vector2i(col, row)
				reached[key] = true
				queue.append(key)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_back()
		for d in dirs:
			var nxt: Vector2i = cur + d
			if not grid.in_bounds(nxt.x, nxt.y):
				continue
			if reached.has(nxt):
				continue
			var v := grid.get_cell(nxt.x, nxt.y)
			if v == GridState.Cell.FLOOR or GridState.is_obstacle(v) or v == GridState.Cell.STRUCTURE:
				reached[nxt] = true
				queue.append(nxt)
	return reached


static func _check_connectivity(grid: GridState, errors: Array[String]) -> void:
	var reached := GridLevelValidator._connected_to_floor(grid)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for row in grid.rows:
		for col in grid.cols:
			var v := grid.get_cell(col, row)
			if GridState.is_obstacle(v):
				if not reached.has(Vector2i(col, row)):
					errors.append(ERR_OBSTACLE_FLOATING)
					return
			elif v == GridState.Cell.STRUCTURE:
				if not reached.has(Vector2i(col, row)):
					errors.append(ERR_STRUCTURE_ISOLATED)
					return
				var touches := false
				for d in dirs:
					var w := grid.get_cell(col + d.x, row + d.y)
					if w == GridState.Cell.FLOOR or GridState.is_obstacle(w) or w == GridState.Cell.STRUCTURE:
						touches = true
						break
				if not touches:
					errors.append(ERR_STRUCTURE_ISOLATED)
					return


## Coerência do desafio: arquétipo precisa dos materiais certos e a
## fase não pode ser trivial (direta aberta quando o arquétipo exige
## bloqueio; mínimo de peças sempre).
## Limiares de CONTAGEM (peças) e de ALTURA são em unidades-base de
## 128px, convertidos por `GridState.to_cells()`; presença de material
## (>=1 peça de um kind) e diversidade de kinds são topológicas e ficam
## como estão.
static func _check_challenge(grid: GridState, errors: Array[String]) -> void:
	var n_glass := grid.count(GridState.Cell.GLASS)
	var n_stone := grid.count(GridState.Cell.STONE)
	var n_metal := grid.count(GridState.Cell.METAL)
	var total := n_glass + n_stone + n_metal
	if total < GridState.to_cells(2):
		errors.append(ERR_TRIVIAL)
		return
	match grid.archetype:
		&"break":
			if n_glass < 1:
				errors.append(ERR_WRONG_MATERIAL)
				return
		&"ricochet":
			if n_metal < 1:
				errors.append(ERR_WRONG_MATERIAL)
				return
		&"maze":
			if total < GridState.to_cells(4):
				errors.append(ERR_TRIVIAL)
				return
		&"vertical":
			var c := grid.find_first(GridState.Cell.CANNON)
			var t := grid.find_first(GridState.Cell.TARGET)
			if c.y + GridState.to_cells(2) > t.y:
				errors.append(ERR_TRIVIAL)
				return
		&"tower":
			if total < GridState.to_cells(3):
				errors.append(ERR_TRIVIAL)
				return
		&"mixed":
			var kinds := 0
			if n_glass > 0:
				kinds += 1
			if n_stone > 0:
				kinds += 1
			if n_metal > 0:
				kinds += 1
			if total < GridState.to_cells(3) or kinds < 2:
				errors.append(ERR_TRIVIAL)
				return
	# Bloqueio da reta canhão→alvo (Bresenham na grade) quando exigido.
	var direct := direct_kinds(grid)
	if _needs_blocked_direct(grid.archetype) and direct.is_empty():
		errors.append(ERR_DIRECT_OPEN)
		return
	# O MATERIAL do bloqueio precisa ser o da intenção do arquétipo:
	# ricochete com parede de vidro/pedra não é ricochete (o jogador só
	# destrói e passa); break com metal não abre destruindo.
	match grid.archetype:
		&"ricochet":
			if GridState.Cell.METAL not in direct:
				errors.append(ERR_WRONG_BLOCKER)
		&"break":
			if GridState.Cell.METAL in direct:
				errors.append(ERR_WRONG_BLOCKER)


static func _needs_blocked_direct(archetype: StringName) -> bool:
	return archetype == &"break" or archetype == &"ricochet" or archetype == &"maze" or archetype == &"mixed"


## Reta canhão→alvo atravessa alguma célula de obstáculo?
static func _direct_is_blocked(grid: GridState) -> bool:
	return not direct_kinds(grid).is_empty()


## Materiais distintos que cruzam a reta canhão→alvo (Bresenham na
## grade). É o bloqueio que o arquétipo enxerga: metal => parede
## impossível de atravessar (só ricochete); destrutível (vidro/pedra)
## => caminho que abre destruindo. Metal numa fase de "quebra" seria
## outra coisa — por isso o material do bloqueio importa.
static func direct_kinds(grid: GridState) -> Array[int]:
	var out: Array[int] = []
	for cell in _direct_cells(grid):
		var v := grid.get_cell(cell.x, cell.y)
		if v not in out:
			out.append(v)
	return out


## Células que a reta canhão→alvo atravessa (Bresenham), EXCLUINDO as
## extremidades canhão e alvo. Fonte única do traçado: quem precisa da
## linha (o gerador, p/ ancorar o bloqueio na célula exata) reutiliza.
static func _direct_cells(grid: GridState) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var c := grid.find_first(GridState.Cell.CANNON)
	var t := grid.find_first(GridState.Cell.TARGET)
	if c.x < 0 or t.x < 0:
		return out
	var x0 := c.x
	var y0 := c.y
	var x1 := t.x
	var y1 := t.y
	var dx: int = absi(x1 - x0)
	var dy: int = -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var x := x0
	var y := y0
	while not (x == x1 and y == y1):
		if not (x == x0 and y == y0):
			var cell := Vector2i(x, y)
			if cell not in out:
				out.append(cell)
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy
	return out


## Linha que a reta direta visita na coluna `col` (-1 se não passa lá).
## O gerador usa isto para posicionar o bloqueio do arquétipo EXATAMENTE
## na célula que a reta atravessa — aí o teste "metal na reta direta"
## passa por construção em vez de por sorteio.
static func direct_row_at(grid: GridState, col: int) -> int:
	for cell in _direct_cells(grid):
		if cell.x == col:
			return cell.y
	return -1


## Solubilidade e qualidade do desafio com a física real sobre a GRADE.
## O arco que IGNORA obstáculos (regra antiga) não basta: ele existe
## sempre que o jogador pode mirar para cima e ajustar a força, e é
## exatamente isso que homogeneiza as fases. As regras daqui pedem um
## caminho que caiba na MUNIÇÃO e, nos arquétipos de bloqueio, que o
## arco alto LIVRE esteja fechado.
static func _check_ballistics(grid: GridState, ammo: int, errors: Array[String], arcs: Dictionary) -> void:
	if int(arcs["reachable"]) == 0:
		errors.append(ERR_UNREACHABLE)
		return
	# Ricochete é modelado de verdade em `sample_arcs` (face do metal =
	# espelho perfeito), então TODOS os arquétipos — inclusive
	# `ricochet` — precisam de um caminho que caiba na munição. Antes o
	# ricochete ficava fora do teste de viabilidade e fases sem nenhuma
	# solução (ex.: nível 17, semente 17: viable=0) eram aceitas.
	# "Cabe na munição" = o caminho mais barato (`min_cost`) não custa
	# mais que `ammo`: equivalente a contar `viable > 0`, mas vale
	# também para amostras feitas com outro `ammo` (o gerador amostra
	# com MAX_AMMO e reaproveita a mesma amostra na validação).
	if int(arcs["min_cost"]) == 0 or int(arcs["min_cost"]) > ammo:
		errors.append(ERR_NO_VIABLE_PATH)
		return
	# "Mire para cima e ajuste a força": nos arquétipos que exigem
	# bloqueio da reta direta, nenhum arco alto pode chegar LIVRE.
	# `high_clean` não depende do ammo (arco limpo custa 1 tiro, sempre
	# viável com qualquer munição >= 1).
	if _needs_blocked_direct(grid.archetype) and int(arcs["high_clean"]) > MAX_FREE_HIGH_ARCS:
		errors.append(ERR_HIGH_ARC_FREE)


## Afina uma malha de amostras (ângulos/potências) em RESOLUTION
## intervalos entre vizinhos consecutivos. Em RESOLUTION = 1 devolve a
## lista intacta; em N, o passo cai para 1/N — a mesma fidelidade de
## captura do alvo, que passa a ocupar 1/N da célula.
static func _refine(values: Array) -> Array:
	var res := GridState.RESOLUTION
	if res <= 1 or values.size() < 2:
		return values
	var out: Array = []
	for i in range(values.size() - 1):
		var a := float(values[i])
		var b := float(values[i + 1])
		for step in res:
			out.append(lerpf(a, b, float(step) / float(res)))
	out.append(float(values[values.size() - 1]))
	return out


## Segmento adentra o círculo de captura do alvo? (método do ponto mais
## próximo: projeta from→to no centro e testa a distância.)
static func _segment_hits_circle(from: Vector2, to: Vector2, center: Vector2, radius: float) -> bool:
	var d := to - from
	var len_sq := d.length_squared()
	var t := 0.0
	if len_sq > 0.000001:
		t = clampf((center - from).dot(d) / len_sq, 0.0, 1.0)
	var closest := from + d * t
	return closest.distance_squared_to(center) <= radius * radius


## Ponto e normal da face por onde o segmento (from→to) ENTROU na célula
## `cell` (o centro anterior estava fora dela). Método dos slabs: a face
## que produz o maior t de entrada é a atingida; empate exato (canto)
## soma as duas normais — mesma resposta de canto do CCD do jogo
## (`Bullet._probe_solids` soma as normais dos sólidos tocados).
## Retorna {} quando a geometria não dá uma face definível (o caller
## aborta o arco: conservador, nunca inventa ricochete).
static func _cell_entry(from: Vector2, to: Vector2, grid: GridState, cell: Vector2i) -> Dictionary:
	var half := Vector2(GridState.CELL_SIZE, GridState.CELL_SIZE) * 0.5
	var center := grid.world_pos(cell.x, cell.y)
	var rect := Rect2(center - half, half * 2.0)
	var d := to - from
	var tx_min := -INF
	var tx_max := INF
	if absf(d.x) > 0.000001:
		var a := (rect.position.x - from.x) / d.x
		var b := (rect.end.x - from.x) / d.x
		tx_min = minf(a, b)
		tx_max = maxf(a, b)
	elif from.x < rect.position.x or from.x > rect.end.x:
		return {} # paralelo ao eixo e fora: não cruza esta face
	var ty_min := -INF
	var ty_max := INF
	if absf(d.y) > 0.000001:
		var a := (rect.position.y - from.y) / d.y
		var b := (rect.end.y - from.y) / d.y
		ty_min = minf(a, b)
		ty_max = maxf(a, b)
	elif from.y < rect.position.y or from.y > rect.end.y:
		return {}
	var t_enter := maxf(tx_min, ty_min)
	if t_enter > minf(tx_max, ty_max) or t_enter > 1.0:
		return {} # sem interseção no trecho (não deveria acontecer)
	t_enter = clampf(t_enter, 0.0, 1.0)
	var normal: Vector2
	if absf(tx_min - ty_min) <= 0.000001:
		# Canto: resposta combinada (normais somadas), como no CCD.
		normal = Vector2(-signf(d.x), -signf(d.y)).normalized()
	elif tx_min > ty_min:
		normal = Vector2(-signf(d.x), 0.0)
	else:
		normal = Vector2(0.0, -signf(d.y))
	if normal == Vector2.ZERO:
		return {}
	return {"point": from + d * t_enter, "normal": normal}


## Ponto e normal da parede do contorno do mundo atingida pelo segmento
## (from→to) que escapa de `phase` (as faces internas das LATERAIS e do
## TOPO coincidem com as bordas de `phase`; EMBAIXO É ABERTO — ver
## LevelBuilder.build_boundary e `sample_arcs`). Método dos slabs no
## retângulo, invertido: o ponto de partida está DENTRO e o de chegada
## FORA, então a face é a de menor t de SAÍDA. Canto (saída exata pela
## quina) soma as normais, como `_cell_entry`/CCD. Retorna {} quando o
## segmento não escapa (nada a refletir).
static func _phase_wall_entry(from: Vector2, to: Vector2, phase: Rect2) -> Dictionary:
	if phase.has_point(to):
		return {}
	var d := to - from
	if d == Vector2.ZERO:
		return {}
	var tx := INF
	var ty := INF
	if absf(d.x) > 0.000001:
		var t_edge := (phase.position.x - from.x) / d.x if d.x < 0.0 else (phase.end.x - from.x) / d.x
		var y_at := from.y + d.y * t_edge
		if t_edge >= 0.0 and t_edge <= 1.0 and y_at >= phase.position.y and y_at <= phase.end.y:
			tx = t_edge
	if absf(d.y) > 0.000001:
		# Só o TOPO rebate: embaixo é aberto (sem parede na base) — o
		# tiro que cai sai da fase em vez de espelhar.
		if d.y < 0.0:
			var t_edge := (phase.position.y - from.y) / d.y
			var x_at := from.x + d.x * t_edge
			if t_edge >= 0.0 and t_edge <= 1.0 and x_at >= phase.position.x and x_at <= phase.end.x:
				ty = t_edge
	if is_inf(tx) and is_inf(ty):
		return {}
	var normal: Vector2
	if absf(tx - ty) <= 0.000001:
		normal = Vector2(-signf(d.x), -signf(d.y)).normalized()
	elif tx < ty:
		normal = Vector2(-signf(d.x), 0.0)
	else:
		normal = Vector2(0.0, -signf(d.y))
	if normal == Vector2.ZERO:
		return {}
	var t_hit := minf(tx, ty)
	return {"point": from + d * t_hit, "normal": normal}


## Amostra o envelope do canhão sobre a GRADE (não só a geometria) e
## classifica cada arco pelo que ele ENCONTRA no caminho. Física real do
## jogo, sem simulação paralela: gravidade do projeto, boca via
## Cannon.muzzle_state_for, captura do alvo pelo GravityArea, desaceleração
## de travessia, piso que segura a bala, ricochete no metal e contorno do
## mundo (só as LATERAIS de LevelBuilder.build_boundary rebatem em
## espelho perfeito via `_phase_wall_entry`; o TOPO fica no céu elevado
## e nenhum arco válido o alcança, então arcos altos voam livres; EMBAIXO
## É ABERTO — o tiro que cai sai da fase e o arco aborta, sem rebote).
##
## Regras de munição usadas (as mesmas do jogo):
##  - vidro: 1 hit e quebra => atravessa NO MESMO disparo, x0.85;
##  - pedra: 1º hit racha e mata o disparo, 2º atravessa => cada célula
##    de pedra no caminho custa 2 tiros;
##  - metal: indestrutível => NÃO atravessa: o PhysicsMaterial dele
##    (restituição 1, atrito 0) devolve a bala em espelho perfeito
##    (`_cell_entry` + reflexão). Ricochete não custa munição (vale para
##    o metal do cenário E para as paredes do contorno).
##
## Métricas:
##  - reachable: arcos que chegam ao alvo (campo de captura);
##  - min_cost: custo do CAMINHO MAIS BARATO entre os alcançáveis
##    (`1 + pedras` no arco; ricochete e vidro são gratuitos). É a
##    MUNIÇÃO MÍNIMA comprovável da fase — independe do `ammo` passado,
##    0 quando nenhum arco alcança o alvo. É a entrada do balanceamento
##    (`AmmoBalancer`);
##  - viable: reachable cabendo na munição (solucionável de verdade,
##    não só geometricamente);
##  - clean: viable sem pedra, sem vidro e sem ricochete (tiro LIVRE);
##  - viable_ricochet: viable que só chega rebatendo no metal;
##  - high_*: idem contando SÓ arcos altos (>= HIGH_ARC_MIN_ANGLE) — a
##    solução universal de "mirar para cima e achar a força";
##  - direct: materiais que cruzam a reta direta.
static func sample_arcs(grid: GridState, ammo: int) -> Dictionary:
	var total := 0
	var reachable := 0
	var min_cost := 0 # 0 = nenhum arco alcançável (ver doc de métricas)
	var viable := 0
	var clean := 0
	var high_total := 0
	var high_reachable := 0
	var high_viable := 0
	var high_clean := 0
	var viable_glass := 0
	var viable_stone := 0
	var viable_ricochet := 0
	var cannon_pos := GridLevelValidator.cannon_world_pos(grid)
	var target_pos := GridLevelValidator.target_world_pos(grid)
	var gravity := float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0))
	# Vitória = adentrar o GravityArea do alvo (círculo), que segundo
	# Target._attract torna a fuga geometricamente impossível; o raio do
	# campo já dilatado + raio da bala cobre a captura por sobreposição.
	var capture := MaterialRules.target_gravity_radius() + BULLET_RADIUS
	var arena := grid.phase_bounds()
	# Céu elevado (LevelBuilder.sky_rect_for): o topo sobe até o limite do
	# tiro com força máxima (ápice v²/2g + folga), então nenhum arco válido
	# encosta lá em cima — só as laterais rebatem de verdade. Mesma conta
	# da física (`build_boundary`, espelhando os padrões de LevelDefinition:
	# base_shot_speed/power_max), então solver e jogo concordam. A arena
	# aqui é expandida como na física (`LevelBuilder.barrier_rect` sobre
	# `phase_bounds`): as laterais ficam BARRIER_FLOOR_GAP_CELLS células
	# além do Floor, e o solver espelha na mesma linha — física e previsão
	# continuam concordando. Embaixo é ABERTO (sem parede na base): o
	# tiro que cai sai da fase e o arco aborta, sem espelho.
	# Nota: o ponto de partida (boca do cano) pode nascer ACIMA da arena
	# (canhão alto + ângulo máximo), mas sempre DENTRO do céu — com o teto
	# baixo antigo ele nascia fora e o espelho da primeira iteração era
	# espúrio; o céu corrige isso de quebra.
	var expanded := Rect2(
		arena.position - Vector2(float(LevelBuilder.BARRIER_FLOOR_GAP_CELLS) * GridState.CELL_SIZE, 0.0),
		arena.size + Vector2(float(LevelBuilder.BARRIER_FLOOR_GAP_CELLS) * GridState.CELL_SIZE * 2.0, 0.0)
	)
	var phase := LevelBuilder.sky_rect_for(expanded, BULLET_SPEED, 1.0)
	var dt := 1.0 / 60.0
	# Malha densa só em cima de ~45°: é ali que existe (ou não) o "arco
	# alto livre" — banda estreita de força que a malha grossa atravessa e
	# deixa a fase passar. Abaixo disso a trajetória é rasa por
	# construção, então a faixa baixa fica esparsa (a abertura rasada é
	# larga; não precisa de tantas amostras para encontrá-la).
	var angles := _refine([-15.0, 0.0, 15.0, 30.0, 45.0, 55.0, 65.0, 75.0])
	var powers_low := _refine([0.35, 0.5, 0.7, 0.9])
	var powers_high := _refine([0.55, 0.7, 0.8, 0.9, 1.0])
	for angle in angles:
		var high := float(angle) >= HIGH_ARC_MIN_ANGLE
		var powers := powers_high if high else powers_low
		for power in powers:
			total += 1
			if high:
				high_total += 1
			var muzzle := Cannon.muzzle_state_for(cannon_pos, angle)
			var pos: Vector2 = muzzle["origin"]
			var vel: Vector2 = (muzzle["direction"] as Vector2) * BULLET_SPEED * float(power)
			var stones := 0
			var glass := 0
			var bounces := 0
			var passed := {}
			var hit := false
			# Teto de passos = voo completo do arco mais alto (tiro vertical
			# a 2000 px/s leva ~2.04s só para o ápice e ~4.1s para voltar
			# à altura inicial — 245 passos; 300 dá folga para o alvo
			# abaixo da boca + eventuais rebotes nas laterais).
			for _step in 300:
				vel += Vector2(0, gravity) * dt
				var nxt := pos + vel * dt
				if _segment_hits_circle(pos, nxt, target_pos, capture):
					hit = true
					break
				# Contorno do mundo (só laterais + topo de
				# LevelBuilder.build_boundary): as faces internas coincidem
				# com `phase` e rebatem com física de metal (espelho
				# perfeito). O solver reflete o segmento que cruzaria a
				# borda lateral e segue a simulação — o tiro nunca escapa
				# pelos lados. O TOPO fica no céu elevado (`phase` já
				# inclui a elevação): nenhum arco válido o alcança, então
				# arcos altos voam livres sem ricochete. EMBAIXO É ABERTO:
				# sair por baixo não espelha — o tiro cai da fase e o arco
				# aborta (ver o `break` no `nxt.y` abaixo).
				var wall := _phase_wall_entry(pos, nxt, phase)
				if not wall.is_empty():
					var normal: Vector2 = wall["normal"]
					var vn := vel.dot(normal)
					if vn >= 0.0:
						break # raspando/saindo: arco degenerado
					vel -= normal * (2.0 * vn)
					bounces += 1
					if bounces > MAX_BOUNCES:
						break
					pos = (wall["point"] as Vector2) + vel.normalized() * CONTACT_EPSILON
					continue
				# Base aberta: caiu abaixo da arena = tiro perdido.
				if nxt.y > phase.end.y:
					break
				var cell := grid.cell_of(nxt)
				if cell.x < 0:
					# Região livre do céu (acima/ao lado da grade, mas dentro
					# do `sky_rect`): sem células, sem obstáculos — o voo
					# continua. Só sairia do céu pelo espelho acima, que
					# nenhum arco válido alcança.
					pos = nxt
					continue
				var v := grid.get_cell(cell.x, cell.y)
				if v == GridState.Cell.FLOOR:
					# O floor.tscn real ricocheeteia (bounce 0.7 / atrito 0),
					# mas o solver é conservador: trata o chão como absorvedor
					# (arco aborta) — só conta como alcançado o arco que ele
					# consegue PROVAR, nunca um que dependeria do ricochete
					# no chão. Pior caso: subconta arcos, não superconta.
					break
				if GridState.is_spike(v):
					# Espinho letal: a bala morre ao tocar as pontas, sem
					# ricochete e sem atravessar. O solver aborta o arco na
					# célula INTEIRA (conservador: a colisão real são só os
					# triângulos, mas nenhum arco que cruza a célula conta
					# como viável) — nunca superconta viabilidade.
					break
				if v == GridState.Cell.METAL:
					# Ricochete REAL: metal tem PhysicsMaterial com
					# restituição 1 / atrito 0 e a bala não tem material
					# => a combinação do motor (Bullet._apply_solid_bounce)
					# é espelho perfeito: só a normal da face inverte, |v|
					# é preservado. Sem custo de munição (só o metal é
					# indestrutível; rebater não o destrói nem a bala).
					var contact := _cell_entry(pos, nxt, grid, cell)
					if contact.is_empty():
						break # sem face definível: arco degenerado
					var normal: Vector2 = contact["normal"]
					var vn := vel.dot(normal)
					if vn >= 0.0:
						break # raspando/saindo: não há contato, aborta
					vel -= normal * (2.0 * vn)
					bounces += 1
					if bounces > MAX_BOUNCES:
						break
					pos = (contact["point"] as Vector2) + vel.normalized() * CONTACT_EPSILON
					continue
				pos = nxt
				if GridState.is_obstacle(v) and not passed.has(cell):
					passed[cell] = true
					vel *= PASS_RETAIN
					if v == GridState.Cell.STONE:
						stones += 1
					else:
						glass += 1
			if not hit:
				continue
			reachable += 1
			var arc_cost := 1 + stones
			if min_cost == 0 or arc_cost < min_cost:
				min_cost = arc_cost
			if high:
				high_reachable += 1
			if arc_cost > ammo:
				continue
			viable += 1
			if high:
				high_viable += 1
			if glass > 0:
				viable_glass += 1
			elif stones > 0:
				viable_stone += 1
			elif bounces > 0:
				viable_ricochet += 1
			else:
				clean += 1
				if high:
					high_clean += 1
	return {
		"total": total, "reachable": reachable, "min_cost": min_cost,
		"viable": viable, "clean": clean,
		"high_total": high_total, "high_reachable": high_reachable,
		"high_viable": high_viable, "high_clean": high_clean,
		"viable_glass": viable_glass, "viable_stone": viable_stone,
		"viable_ricochet": viable_ricochet,
		"direct": direct_kinds(grid),
	}
