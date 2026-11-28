class_name GridLevelGenerator extends RefCounted
## Gerador procedural em grade discreta (substitui por completo a lógica
## anterior de composição/arquétipos-places/solver).
##
## Fluxo intencional (nunca `for célula: random()` como estratégia):
## seed -> arquétipo -> dimensões -> grade -> Floor -> Cannon ->
## Target -> desafio -> Structures -> validação -> LevelDefinition.
##
## Aleatoriedade só DENTRO das regras do arquétipo, com um único
## RandomNumberGenerator com seed explícita: mesma
## (seed, versão, fase) => mesma fase. Não instancia Nodes (só dados
## puros); a instanciação é do LevelBuilder existente.

const MAX_CANDIDATES := 50

const ARCH_BREAK := &"break"
const ARCH_RICOCHET := &"ricochet"
const ARCH_MAZE := &"maze"
const ARCH_VERTICAL := &"vertical"
const ARCH_TOWER := &"tower"
const ARCH_FLOAT := &"float"
const ARCH_MIXED := &"mixed"

## Raio de isolamento do alvo em células da matriz: o contorno imediato
## (8 vizinhos) deve ficar vazio. "1 bloco" == 1 célula da matriz.
const TARGET_RING := 1


## Porta de entrada. Retorna {"def", "grid_ascii", "archetype",
## "candidates", "ms", "fallback_used", "ultimate", "log"}.
##
## A munição NÃO vem fixa da banda: cada candidato é medido pelo
## `AmmoBalancer` (patamar da banda + complexidade do cenário) e o
## validador confirma a solubilidade com EXATAMENTE essa munição —
## gerador e balanceamento nunca trabalham com parâmetros diferentes.
static func generate(seed_value: int, level_number: int, cfg: DifficultyConfig = null) -> Dictionary:
	var baseline: int = cfg.ammo if cfg != null else DifficultyTable.get_config(level_number).ammo
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:%d:%d" % [seed_value, LevelDefinition.GENERATOR_VERSION, level_number])
	var log: Array[String] = []
	var start := Time.get_ticks_msec()
	var tried := 0
	for _attempt in MAX_CANDIDATES:
		tried += 1
		var grid := _build_candidate(rng, level_number)
		# Amostra ÚNICA com o teto da RN-03: métricas independentes da
		# munição (min_cost, arcos limpos) alimentam o balanceamento e a
		# validação reaproveita a mesma amostra (sem simular duas vezes).
		var arcs := GridLevelValidator.sample_arcs(grid, AmmoBalancer.MAX_AMMO)
		var ammo := AmmoBalancer.ammo_for(grid, arcs, baseline)
		var result := GridLevelValidator.validate(grid, ammo, arcs)
		if not bool(result["ok"]):
			log.append("reject:%s:%s" % [String(grid.archetype), str((result["errors"] as Array).front())])
			continue
		var def := to_def(grid, seed_value, level_number, ammo)
		log.append("accept:%s:%dx%d" % [String(grid.archetype), grid.cols, grid.rows])
		return {
			"def": def, "grid_ascii": grid.to_ascii(),
			"archetype": String(grid.archetype), "candidates": tried,
			"ms": Time.get_ticks_msec() - start, "score": 0.0,
			"fallback_used": false, "ultimate": false, "log": log,
		}
	# Rede final: fase curada mínima (passa no validador, jogável).
	# A munição do fallback é medida com a MESMA régua dos candidatos.
	var fallback := _ultimate_grid(level_number)
	var fallback_arcs := GridLevelValidator.sample_arcs(fallback, AmmoBalancer.MAX_AMMO)
	var fallback_ammo := AmmoBalancer.ammo_for(fallback, fallback_arcs, baseline)
	var def := to_def(fallback, seed_value, level_number, fallback_ammo)
	log.append("ultimate:%s" % String(fallback.archetype))
	return {
		"def": def, "grid_ascii": fallback.to_ascii(),
		"archetype": String(fallback.archetype), "candidates": tried,
		"ms": Time.get_ticks_msec() - start, "score": -1.0,
		"fallback_used": true, "ultimate": true, "log": log,
	}


## Um candidato completo: intenção -> espaço -> peças.
static func _build_candidate(rng: RandomNumberGenerator, level_number: int) -> GridState:
	var archetype := _pick_archetype(rng, level_number)
	var dims := _pick_dimensions(rng, archetype)
	var grid := GridState.new(dims.x, dims.y)
	grid.archetype = archetype
	_build_floor(grid, rng)
	_place_cannon(grid, rng, archetype)
	_place_target(grid, rng, archetype)
	match archetype:
		ARCH_BREAK:
			_build_break(grid, rng)
		ARCH_RICOCHET:
			_build_ricochet(grid, rng)
		ARCH_MAZE:
			_build_maze(grid, rng)
		ARCH_VERTICAL:
			_build_vertical(grid, rng)
		ARCH_TOWER:
			_build_tower(grid, rng)
		ARCH_FLOAT:
			_build_float(grid, rng, level_number >= 4)
		_:
			_build_mixed(grid, rng, level_number >= 4)
	_add_cap_structures(grid, rng)
	_add_ground_details(grid, rng)
	# Higiene final: garante as invariantes duras por construção em vez
	# de torcer para o sorteio acertar (robustez: menos rejeição boba).
	_sanitize(grid)
	return grid


## Limpeza determinística pós-construção (sem RNG): desobstrui a boca do
## canhão, esvazia o contorno do alvo e remove qualquer peça que tenha
## caído dentro do anel do alvo. Roda DEPOIS de tudo (inclusive vigas e
## detalhes), então o validador nunca recebe um candidato com
## MUZZLE_BLOCKED ou TARGET_CROWDED por acidente de posicionamento.
static func _sanitize(grid: GridState) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	if c.x >= 0:
		for dx in [1, 2]:
			if grid.in_bounds(c.x + dx, c.y) and GridState.is_obstacle(grid.get_cell(c.x + dx, c.y)):
				grid.set_cell(c.x + dx, c.y, GridState.Cell.EMPTY)
	_clear_target_ring(grid)


## Esvazia o contorno imediato do alvo (anel de 1 célula): o alvo fica
## sempre a 1 bloco de distância de qualquer obstáculo/viga. Floor e
## Cannon não contam (não bloqueiam o arco de chegada); o suporte do
## alvo (tower/float) ancora a 2+ células, fora do anel.
static func _clear_target_ring(grid: GridState) -> void:
	var t := grid.find_first(GridState.Cell.TARGET)
	if t.x < 0:
		return
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			var col: int = t.x + dx
			var row: int = t.y + dy
			if not grid.in_bounds(col, row):
				continue
			var v := grid.get_cell(col, row)
			if GridState.is_obstacle(v) or v == GridState.Cell.STRUCTURE:
				grid.set_cell(col, row, GridState.Cell.EMPTY)


## true quando (col,row) cai no anel de 1 célula do alvo. `_put_ob` e
## as vigas recusam essas células por construção (o alvo respira).
static func _in_target_ring(grid: GridState, col: int, row: int) -> bool:
	var t := grid.find_first(GridState.Cell.TARGET)
	if t.x < 0:
		return false
	return absi(col - t.x) <= TARGET_RING and absi(row - t.y) <= TARGET_RING and not (col == t.x and row == t.y)


## Arquétipo intencional, pesado pela progressão (vidro cedo, metal e
## verticalidade tarde). Nunca sorteio cego de peças: só do conceito.
static func _pick_archetype(rng: RandomNumberGenerator, level_number: int) -> StringName:
	var bag: Array[StringName] = [ARCH_BREAK, ARCH_BREAK, ARCH_TOWER]
	if level_number >= 2:
		bag.append(ARCH_MAZE)
		bag.append(ARCH_MIXED)
	if level_number >= 3:
		bag.append(ARCH_VERTICAL)
		bag.append(ARCH_FLOAT)
	if level_number >= 4:
		bag.append(ARCH_RICOCHET)
		bag.append(ARCH_FLOAT)
	if level_number >= 5:
		bag.append(ARCH_RICOCHET)
		bag.append(ARCH_MIXED)
	# Anti-repetição: o sorteio é guiado pela seed da tentativa (o RNG
	# avança a cada candidato), então tentativas rejeitadas naturalmente
	# variam o conceito em vez de repetir a mesma mão.
	return bag[rng.randi_range(0, bag.size() - 1)]


## Dimensões controladas, compatíveis com o desafio (ricochete e
## labirinto pedem área maior; vertical pede altura).
## Os intervalos são da resolução-base (128px); a volta para a
## resolução atual preserva a área física da fase para QUALQUER grade.
static func _pick_dimensions(rng: RandomNumberGenerator, archetype: StringName) -> Vector2i:
	var base: Vector2i
	match archetype:
		ARCH_BREAK:
			base = Vector2i(rng.randi_range(12, 13), rng.randi_range(7, 8))
		ARCH_RICOCHET:
			base = Vector2i(rng.randi_range(13, 14), rng.randi_range(8, 9))
		ARCH_MAZE:
			base = Vector2i(rng.randi_range(13, 14), rng.randi_range(8, 10))
		ARCH_VERTICAL:
			base = Vector2i(rng.randi_range(12, 13), rng.randi_range(9, 10))
		ARCH_TOWER:
			base = Vector2i(rng.randi_range(12, 14), rng.randi_range(8, 9))
		ARCH_FLOAT:
			base = Vector2i(rng.randi_range(13, 15), rng.randi_range(8, 10))
		_:
			base = Vector2i(rng.randi_range(12, 14), rng.randi_range(7, 10))
	return Vector2i(base.x * GridState.RESOLUTION, base.y * GridState.RESOLUTION)


## Floor: base contínua na última linha + relevo procedural (2-4
## lombadas de 1-3 colunas x 1-2 de altura, degraus de no máx. 1).
## Lombadas são medida FÍSICA da arena: contagem e tamanho vêm em
## células-base e entram na grade já convertidos por `to_cells()`.
static func _build_floor(grid: GridState, rng: RandomNumberGenerator) -> void:
	for col in grid.cols:
		grid.set_cell(col, grid.rows - 1, GridState.Cell.FLOOR)
	var humps := GridState.to_cells(rng.randi_range(2, 4))
	for _i in humps:
		var w := GridState.to_cells(rng.randi_range(1, 3))
		var h := GridState.to_cells(rng.randi_range(1, 2))
		var start_col := rng.randi_range(GridState.to_cells(4), maxi(GridState.to_cells(4), grid.cols - w - 1))
		for dx in w:
			for dy in h:
				var row := grid.rows - 2 - dy
				if grid.in_bounds(start_col + dx, row) and grid.is_empty(start_col + dx, row):
					grid.set_cell(start_col + dx, row, GridState.Cell.FLOOR)


## Cannon sempre nas 4 primeiras colunas-base; o Floor SOBE até ele
## (coluna/plataforma), nunca flutuando.
static func _place_cannon(grid: GridState, rng: RandomNumberGenerator, archetype: StringName) -> void:
	var ccol := rng.randi_range(0, GridState.to_cells(4) - 1)
	var crow := grid.rows - 2
	if archetype == ARCH_VERTICAL:
		crow = rng.randi_range(GridState.to_cells(1), GridState.to_cells(2))
	else:
		var roll := rng.randf()
		if roll < 0.45:
			crow = grid.rows - 2 # baixo, integrado ao plano
		elif roll < 0.8:
			crow = maxi(2, grid.rows - 1 - GridState.to_cells(3)) # meia altura
		else:
			crow = rng.randi_range(GridState.to_cells(1), maxi(2, grid.rows - 1 - GridState.to_cells(3))) # alto
	# Sobe o Floor até o canhão (largura 2-base quando elevado).
	var width := GridState.to_cells(1) if crow >= grid.rows - 2 else GridState.to_cells(2)
	for dx in width:
		var col := mini(ccol + dx, grid.cols - 1)
		for row in range(crow + 1, grid.rows):
			if grid.get_cell(col, row) != GridState.Cell.FLOOR:
				grid.set_cell(col, row, GridState.Cell.FLOOR)
	grid.set_cell(ccol, crow, GridState.Cell.CANNON)


## Target no lado direito por padrão; vertical pede alvo baixo.
static func _place_target(grid: GridState, rng: RandomNumberGenerator, archetype: StringName) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	var tcol := 0
	var trow := 0
	for _try in 8:
		tcol = rng.randi_range(maxi(GridState.to_cells(5), grid.cols - GridState.to_cells(4)), grid.cols - 1)
		if archetype == ARCH_VERTICAL:
			trow = rng.randi_range(maxi(1, grid.rows - 1 - GridState.to_cells(2)), grid.rows - 2)
		else:
			trow = rng.randi_range(0, grid.rows - 2)
		if not grid.is_empty(tcol, trow):
			continue
		var dist: int = absi(tcol - c.x) + absi(trow - c.y)
		if dist >= GridState.to_cells(5):
			break
	if not grid.is_empty(tcol, trow):
		# Varredura determinística de reserva: primeira livre à direita.
		for row in grid.rows - 1:
			for col in range(grid.cols - 1, GridState.to_cells(4), -1):
				if grid.is_empty(col, row):
					tcol = col
					trow = row
					break
			if grid.get_cell(tcol, trow) == GridState.Cell.EMPTY:
				break
	grid.set_cell(tcol, trow, GridState.Cell.TARGET)


# ---- Desafios intencionais (materiais com função) ----

static func _put_ob(grid: GridState, col: int, row: int, kind: int) -> bool:
	if not grid.in_bounds(col, row) or not grid.is_empty(col, row):
		return false
	# Anel do alvo é sagrado: nenhuma peça nasce colada no alvo.
	if _in_target_ring(grid, col, row):
		return false
	grid.set_cell(col, row, kind)
	return true


## Empilha uma pilha a partir do Floor ANCORADO ao solo (base
## conectada). Usa `ground_top_row_at` de propósito: com ilhas no céu,
## `floor_top_row_at` retornaria a ilha e a pilha nasceria flutuando —
## aqui a construção parte sempre do chão.
## `kinds` é o DESENHO da pilha em células-base (128px): cada camada do
## desenho vira `GridState.RESOLUTION` células atuais. Assim a altura
## física, a proporção de materiais e a ordem das camadas ficam idênticas
## à resolução-base — só a contagem em células muda.
static func _stack(grid: GridState, col: int, kinds: Array) -> int:
	var top_row := grid.ground_top_row_at(col)
	if top_row < 0:
		return 0
	var placed := 0
	var row := top_row - 1
	for kind in _layers(kinds):
		if not _put_ob(grid, col, row, kind):
			break
		placed += 1
		row -= 1
	return placed


## Expande o desenho de uma pilha: cada camada-base ocupa RESOLUTION
## células atuais (mesma altura física da fase).
static func _layers(kinds: Array) -> Array:
	var out: Array = []
	for kind in kinds:
		for _i in GridState.RESOLUTION:
			out.append(kind)
	return out


## Silhueta: várias colunas com ALTURAS DIFERENTES ancoradas no piso
## ANCORADO ao solo de cada uma (`ground_top_row_at`: com ilhas no céu
## a pilha parte do chão, nunca da ilha). É a primitiva que quebra o
## paredes escalonadas, dentes, formatos assimétricos. As alturas vêm em
## CÉLULAS-BASE (128px), então a mesma silhueta desenha o mesmo fisco em
## qualquer resolução, só com mais células de precisão.
## `base`/`body`/`cap` definem o material por camada (de baixo p/ cima).
static func _silhouette(grid: GridState, col0: int, heights: Array, base: int, body: int, cap: int = -1) -> void:
	if cap < 0:
		cap = base
	for i in heights.size():
		var h := int(heights[i])
		if h <= 0:
			continue
		var kinds: Array = []
		for layer in h:
			if layer == 0:
				kinds.append(base)
			elif layer == h - 1:
				kinds.append(cap)
			else:
				kinds.append(body)
		_stack(grid, col0 + i, kinds)


## Braço horizontal ancorado no topo de uma pilha existente: cria
## beiradas, telhados e portais CONECTADOS (a base do braço encosta na
## coluna que o originou, então nunca fica flutuante). É a peça que
## fecha a zona superior e faz o arco alto deixar de ser livre.
## `len_cells` vem em CÉLULAS (já convertido): conta passos na grade.
## Retorna quantas células foram posicionadas. Nunca invade o anel do
## alvo (para antes dele).
static func _arm(grid: GridState, col: int, row: int, dir: int, len_cells: int, kind: int) -> int:
	var placed := 0
	var c := col
	for _i in len_cells:
		c += dir
		if _in_target_ring(grid, c, row):
			break
		if not _put_ob(grid, c, row, kind):
			break
		placed += 1
	return placed


## Alvo protegido: pilar ao lado do alvo + beirada pendurada sobre ele.
## É a peça que fecha o arco alto NA DESCIDA (o arremesso por cima morre
## no teto), mantendo a abertura rasa — o jogador passa a ter de achar o
## vão ou destruir o obstáculo. Ancorada no pilar, nunca flutua.
## Usada nos arquétipos de DESTRUIÇÃO/CORREDOR; os de ricochete ficam
## de fora de propósito (o rebote precisa descer livre até o alvo).
## Respeita o anel do alvo (pilar a 2+ células, beirada encosta no pilar,
## nunca no alvo).
static func _add_target_shelter(grid: GridState, rng: RandomNumberGenerator) -> void:
	var t := grid.find_first(GridState.Cell.TARGET)
	var roof_row := t.y - GridState.to_cells(1)
	if roof_row < 0:
		return
	# Pilar do lado que sobra espaço (preferência: depois do alvo), a 2+
	# células para não invadir o anel de isolamento do alvo.
	var pillar := t.x + GridState.to_cells(2)
	if pillar >= grid.cols - 1:
		pillar = t.x - GridState.to_cells(2)
	if pillar <= 0 or not grid.in_bounds(pillar, 0):
		return
	if absi(pillar - t.x) <= TARGET_RING:
		return
	var floor_top := grid.ground_top_row_at(pillar)
	if floor_top < 0:
		return
	var h_cells := floor_top - roof_row
	if h_cells < GridState.RESOLUTION:
		return # nada a pendurar: o pilar já chega à beirada
	var h_base := ceili(float(h_cells) / float(GridState.RESOLUTION))
	_silhouette(grid, pillar, [h_base], GridState.Cell.STONE, GridState.Cell.STONE, GridState.Cell.GLASS)
	var toward := -1 if pillar > t.x else 1
	# A beirada para 1 célula ANTES do alvo: encosta no pilar, paira ao
	# lado do alvo sem invadir o anel (a peça que fecha o por-cima sem
	# colar no alvo).
	var arm_len := absi(pillar - t.x) - TARGET_RING - 1
	if arm_len <= 0:
		return
	_arm(grid, pillar, roof_row, toward, arm_len, GridState.Cell.STONE)


## Barreira destrutível entre canhão e alvo: caminho só abre destruindo
## ou achando o vão — nunca um tiro reto livre. 4 VARIANTES de
## macroformato (mesma intenção "quebre para passar", rotas distintas):
##   1 MURALHA  - parede alta com silhueta (o arco por cima é fechado).
##   2 DEGRAUS  - parede escalonada + anexo curto (desnível legível).
##   3 BRECHA   - dois postes com vão (o jogador encontra a abertura).
##   4 CASAMATA - parede dupla com corredor interno (duas linhas de
##     destruição, rota por cima E por dentro).
## `height`/gaps são desenho em células-base (cada camada vira
## RESOLUTION células — ver `_stack`); vão livre mínimo é topológico.
static func _build_break(grid: GridState, rng: RandomNumberGenerator) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	var t := grid.find_first(GridState.Cell.TARGET)
	var mid := clampi((c.x + t.x) / 2, c.x + 2, t.x - 1)
	var variant := rng.randi_range(0, 3)
	match variant:
		0: # MURALHA: silhueta alta, topo irregular, fecha o arco por cima.
			var h := rng.randi_range(4, 6)
			_silhouette(grid, mid, [h, h - 1], GridState.Cell.STONE, GridState.Cell.GLASS, GridState.Cell.GLASS)
		1: # DEGRAUS: altura caindo para a direita + base de desgaste.
			var hl := rng.randi_range(3, 4)
			_silhouette(grid, mid, [hl, hl - 1, maxi(1, hl - 2)], GridState.Cell.STONE, GridState.Cell.GLASS, GridState.Cell.GLASS)
			_stack(grid, mid + GridState.to_cells(3), [GridState.Cell.GLASS])
		2: # JANELA: parede com um vão rasa (o jogador acha a abertura).
			var h := rng.randi_range(3, 5)
			_silhouette(grid, mid, [h, h], GridState.Cell.STONE, GridState.Cell.GLASS, GridState.Cell.GLASS)
			# Vão em células-base, ABAIXO da reta direta: a reta continua
			# bloqueada (o arquétipo exige) mas a abertura rasa existe.
			var win_base := rng.randi_range(1, 2)
			var win_row := mini(t.y + GridState.to_cells(win_base), grid.rows - 2)
			for dx in GridState.to_cells(1):
				for dy in GridState.to_cells(1):
					if GridState.is_obstacle(grid.get_cell(mid + 1 + dx, win_row + dy)):
						grid.set_cell(mid + 1 + dx, win_row + dy, GridState.Cell.EMPTY)
		_: # CASAMATA: parede dupla — duas linhas de destruição com vão
			# interno entre elas (rota por dentro OU por cima do anexo).
			var h := rng.randi_range(3, 5)
			_silhouette(grid, mid, [h, h], GridState.Cell.STONE, GridState.Cell.GLASS, GridState.Cell.STONE)
			var inner := clampi(mid + GridState.to_cells(2), c.x + 2, grid.cols - 1)
			_silhouette(grid, inner, [maxi(2, h - 1), maxi(2, h - 2)], GridState.Cell.STONE, GridState.Cell.GLASS, GridState.Cell.GLASS)
	# Alvo protegido (fecha o arremesso por cima; sobra a abertura rasa).
	if rng.randf() < 0.7:
		_add_target_shelter(grid, rng)


## Espelho de metal + placa de ricochete. A reta direta morre no metal
## e o arco ALTO livre é fechado pela placa no alto — a superfície que
## devolve o projétil para BAIXO (um espelho vertical só rebate para
## trás, então a placa horizontal é a peça que torna o rebote real).
## 4 VARIANTES:  1 ALTO  - espelho alto + placa pendurada.
##              2 LARGO - parede de metal anexa ao piso + placa.
##              3 CANAL - espelho alto + pilar curto = janela rasa.
##              4 FUNIL - espelho alto + espelho baixo à frente (vão entre
##                eles: rebote duplo ou janela rasa).
static func _build_ricochet(grid: GridState, rng: RandomNumberGenerator) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	var t := grid.find_first(GridState.Cell.TARGET)
	var mid := clampi(t.x - GridState.to_cells(2), c.x + 2, grid.cols - 1)
	var toward := 1 if t.x > mid else -1
	match rng.randi_range(0, 3):
		1: # LARGO: parede larga de metal ancorada no piso.
			var hl := rng.randi_range(3, 5)
			_silhouette(grid, mid, [hl, hl - 1, hl - 2], GridState.Cell.STONE, GridState.Cell.METAL, GridState.Cell.METAL)
		2: # CANAL: espelho + pilar curto, deixando janela rasa entre eles.
			var hm := rng.randi_range(3, 4)
			_silhouette(grid, mid, [hm, hm], GridState.Cell.STONE, GridState.Cell.METAL, GridState.Cell.METAL)
			_silhouette(grid, mid + GridState.to_cells(2), [rng.randi_range(1, 2)],
					GridState.Cell.STONE, GridState.Cell.STONE, GridState.Cell.GLASS)
		3: # FUNIL: espelho alto + segundo espelho baixo à frente — o vão
			# entre eles pede rebote duplo ou janela rasa (decisão real).
			var hf := rng.randi_range(4, 5)
			_silhouette(grid, mid, [hf, hf], GridState.Cell.STONE, GridState.Cell.METAL, GridState.Cell.METAL)
			var low := clampi(mid + GridState.to_cells(2), c.x + 2, grid.cols - 1)
			_silhouette(grid, low, [rng.randi_range(1, 2)], GridState.Cell.STONE, GridState.Cell.METAL, GridState.Cell.METAL)
		_: # ALTO: espelho alto (a parede que mata a reta).
			var h := rng.randi_range(4, 6)
			_silhouette(grid, mid, [h, h], GridState.Cell.STONE, GridState.Cell.METAL, GridState.Cell.METAL)
	# Placa horizontal no topo do espelho, pendurada para o lado do alvo:
	# é ela que rebate o projétil para baixo (e fecha o arco alto livre).
	var top := _top_obstacle_row(grid, mid)
	if top >= 0:
		_arm(grid, mid, top, toward, GridState.to_cells(2), GridState.Cell.METAL)
	# Poste baixo à esquerda do alvo (moldura, nunca raspão alto).
	# Longe do anel do alvo (o `_put_ob` já recusa, o `_sanitize` garante).
	var post_col := maxi(c.x + 1, t.x - GridState.to_cells(4))
	_put_ob(grid, post_col, grid.rows - 2, GridState.Cell.GLASS)


## Arquétipo de ILHAS FLUTUANTES: plataformas independentes de Floor
## suspensas no cenário, com comprimentos/alturas/formatos variados
## (pequenas, médias ou grandes; próximas ou distantes; várias por fase).
## Cada ilha é um corpo próprio de Floor (nunca obstáculo solto no ar):
## obstáculos nascem APOIADOS sobre a ilha (`_stack_on_row`) e structures
## podem ligar ilhas ou ilha↔solo quando fizer sentido. Ilha sem nada em
## cima é válida (plataforma pura de ricochete/posicionamento).
## 4 VARIANTES de macroformato (mesma intenção "trajetória entre ilhas"):
##   ARQUIPÉLAGO - 3-4 ilhas espalhadas em alturas/larguras distintas.
##   PONTE       - 2 ilhas + viga de Structure ligando (ponte no céu).
##   ESCADA      - ilhas em degraus ascendentes até perto do alvo.
##   TORRE Céu   - ilha alta com construção em cima + apoio no solo.
## Metal no topo só a partir da fase 4 (mesma progressão do resto).
static func _build_float(grid: GridState, rng: RandomNumberGenerator, allow_metal: bool) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	var t := grid.find_first(GridState.Cell.TARGET)
	var span_l := c.x + 3
	var span_r := mini(t.x - 1, grid.cols - 1)
	if span_r - span_l < 4:
		span_l = maxi(c.x + 2, t.x - 6)
		span_r = t.x - 1
	if span_l >= span_r or span_l < 0 or span_r >= grid.cols:
		return # grade estreita demais: valida o vazio (vira rejeição honesta)
	var sky_top := maxi(1, mini(t.y - GridState.to_cells(1), grid.rows - 5))
	var sky_bottom := maxi(sky_top + 1, grid.rows - 4)
	var mirror := GridState.Cell.METAL if allow_metal else GridState.Cell.STONE
	# Crescimento com a fase: cedo 2 ilhas simples; tarde até 4, maiores
	# e com mais construção em cima (dificuldade por composição, não por
	# quantidade solta).
	var heat := _float_heat(grid, allow_metal)
	match rng.randi_range(0, 3):
		1: # PONTE: duas ilhas de Floor + viga de Structure ligando no céu.
			# Só veste e liga o que NASCEU: ilha que não vingou não ganha
			# construção em cima nem viga para o nada.
			var left_col := rng.randi_range(span_l, maxi(span_l, span_r - 3))
			var left_row := rng.randi_range(sky_top, sky_bottom)
			var left_len := _float_len(rng, heat)
			var left_ok := _float_island(grid, left_col, left_row, left_len) > 0
			if left_ok:
				_float_dress(grid, rng, left_col, left_row - 1, left_len, GridState.Cell.STONE, heat)
			var right_col := mini(span_r - left_len + 1, left_col + left_len + rng.randi_range(0, GridState.to_cells(1)))
			right_col = clampi(right_col, span_l, maxi(span_l, span_r - left_len + 1))
			var right_row := clampi(left_row + rng.randi_range(-GridState.RESOLUTION, GridState.RESOLUTION), sky_top, sky_bottom)
			var right_len := _float_len(rng, heat)
			var right_ok := _float_island(grid, right_col, right_row, right_len) > 0
			if right_ok:
				_float_dress(grid, rng, right_col, right_row - 1, right_len, mirror, heat)
			if left_ok and right_ok:
				_float_beam(grid, left_col, left_row, left_len, right_col, right_row, right_len)
		2: # ESCADA: ilhas de Floor subindo em degraus até perto do alvo.
			var steps := 2 + (1 if heat >= 2 else 0) + (1 if rng.randf() < 0.5 and heat >= 1 else 0)
			var step_w := maxi(left_len_min(), (span_r - span_l + 1) / maxi(steps, 1))
			var row := sky_bottom
			for s in steps:
				var col := mini(span_r - left_len_min() + 1, span_l + s * step_w)
				var isle_len := _float_len(rng, heat)
				col = clampi(col, span_l, maxi(span_l, span_r - isle_len + 1))
				var mat := GridState.Cell.GLASS if s == 0 else (mirror if (s == steps - 1 and allow_metal) else GridState.Cell.STONE)
				if _float_island(grid, col, row, isle_len) > 0:
					_float_dress(grid, rng, col, row - 1, isle_len, mat, heat)
				row = maxi(sky_top, row - GridState.RESOLUTION)
		3: # TORRE Céu: ilha alta com construção em cima + pilar de apoio.
			var col := rng.randi_range(span_l, maxi(span_l, span_r - GridState.to_cells(2)))
			var row := rng.randi_range(sky_top, mini(sky_top + GridState.RESOLUTION, sky_bottom))
			var isle_len := maxi(_float_len(rng, heat), GridState.to_cells(3))
			col = clampi(col, span_l, maxi(span_l, span_r - isle_len + 1))
			if _float_island(grid, col, row, isle_len) > 0:
				_float_dress(grid, rng, col, row - 1, isle_len, mirror if allow_metal else GridState.Cell.STONE, maxi(heat, 1))
				_float_pillar(grid, col + isle_len / 2, row)
		_: # ARQUIPÉLAGO: 3-4 ilhas isoladas de Floor, alturas e tamanhos variados.
			var count := 3 + (1 if heat >= 2 and rng.randf() < 0.5 else 0)
			var mats: Array = [GridState.Cell.GLASS, GridState.Cell.STONE, mirror]
			# Uma das ilhas nasce PURA (só Floor, sem construção): plataforma
			# de ricochete/trajetória — composição válida e intencional.
			var pure_idx := rng.randi_range(0, count - 1)
			for i in count:
				var frac := float(i) / float(maxi(count - 1, 1))
				var col := span_l + int(float(span_r - span_l) * frac * 0.85) + rng.randi_range(0, GridState.RESOLUTION)
				var isle_len := _float_len(rng, heat)
				col = clampi(col, span_l, maxi(span_l, span_r - isle_len + 1))
				var row := rng.randi_range(sky_top, sky_bottom)
				if _float_island(grid, col, row, isle_len) == 0:
					continue
				if i == pure_idx:
					continue # ilha pura: sem construção em cima
				# Nas demais, ~3 em 4 ganham construção (a 4ª fica pura).
				if rng.randf() < 0.75:
					_float_dress(grid, rng, col, row - 1, isle_len, mats[i % mats.size()], heat)
	# Âncora baixa opcional (degrau no solo perto do alvo, sem colar nele).
	# `_stack` ancora no solo por construção.
	if rng.randf() < 0.6:
		var post_col := maxi(c.x + 1, t.x - GridState.to_cells(4))
		_stack(grid, post_col, [GridState.Cell.GLASS])


## Calor do arquétipo float (0 cedo .. 2 tarde): controla tamanho das
## ilhas e densidade da construção em cima. `allow_metal` já carrega a
## progressão (metal só fase 4+), então o calor deriva dele + largura da
## grade (fases altas têm mais céu para compor).
static func _float_heat(grid: GridState, allow_metal: bool) -> int:
	var heat := 1 if allow_metal else 0
	if grid.cols >= GridState.to_cells(14):
		heat += 1
	return mini(heat, 2)


## Largura mínima de uma ilha (2 células-base: plataforma legível).
static func left_len_min() -> int:
	return GridState.to_cells(2)


## Comprimento sorteado de uma ilha de Floor em células atuais:
## pequena (2-base) / média (3-base) / grande (4-base, só com calor 2).
static func _float_len(rng: RandomNumberGenerator, heat: int) -> int:
	var top := 2 + mini(heat, 1) + (1 if heat >= 2 and rng.randf() < 0.5 else 0)
	return GridState.to_cells(rng.randi_range(2, top))


## Uma ILHA de Floor: `length` células de Floor LADO A LADO na mesma
## linha, suspensas no céu (plataforma independente, nunca obstáculo
## solto). ATÔMICA: primeiro confere o vão inteiro (livre + fora do anel
## do alvo e da linha do focinho) e só então posiciona — ou a ilha nasce
## inteira ou não nasce (nunca fragmento de 1 célula, nunca poeira).
## Retorna quantas células de Floor foram posicionadas (0 = sem vão).
static func _float_island(grid: GridState, col: int, row: int, length: int) -> int:
	if length < left_len_min():
		return 0
	for dx in length:
		var cc := col + dx
		if not grid.in_bounds(cc, row) or not grid.is_empty(cc, row):
			return 0
		if _in_target_ring(grid, cc, row):
			return 0
		if _in_muzzle_lane(grid, cc, row):
			return 0
	for dx in length:
		grid.set_cell(col + dx, row, GridState.Cell.FLOOR)
	return length


## Veste uma ilha com construção em cima: 1-2 obstáculos APOIADOS na
## superfície da ilha (base encostada no Floor da ilha, nunca flutuando)
## + viga curta opcional com calor alto. `top_row` é a linha ACIMA da
## ilha; `mat` é o material do topo (progressão do arquétipo).
static func _float_dress(grid: GridState, rng: RandomNumberGenerator, col: int, top_row: int, length: int, mat: int, heat: int) -> void:
	if length <= 0:
		return
	# Peça principal: pilha curta apoiada na ilha (base no Floor dela).
	var px := clampi(col + rng.randi_range(0, maxi(0, length - 1)), col, col + length - 1)
	var design: Array = [GridState.Cell.STONE, mat] if heat >= 1 else [mat]
	if rng.randf() < 0.35:
		design = [mat]
	_stack_on_row(grid, px, top_row, design)
	# Segunda peça na outra ponta (com calor): cria assimetria legível.
	if heat >= 1 and length >= GridState.to_cells(3) and rng.randf() < 0.6:
		var qx := col if px > col else col + length - 1
		_stack_on_row(grid, qx, top_row, [GridState.Cell.GLASS])
	# Coroamento curto sobre a ilha (calor 2): viga apoiada nos topos.
	if heat >= 2 and length >= GridState.to_cells(3) and rng.randf() < 0.5:
		var a := _top_obstacle_row_in(grid, col, col + length - 1)
		if a.x >= 0:
			_arm(grid, a.x, a.y, 1, mini(length - 1, GridState.to_cells(2)), GridState.Cell.STONE)


## Viga de Structure ligando duas ilhas de Floor (ponte no céu): linha
## na altura da ilha mais ALTA, do fim da primeira ao começo da segunda.
## Só posiciona quando o caminho está vazio e fora do anel do alvo — a
## viga encosta nas duas ilhas, nunca flutua entre elas.
static func _float_beam(grid: GridState, col_a: int, row_a: int, len_a: int, col_b: int, row_b: int, len_b: int) -> void:
	var left_end := col_a + len_a - 1
	if col_b <= left_end:
		return # ilhas sobrepostas/coladas: sem vão para a ponte
	var row := mini(row_a, row_b)
	var cc := left_end + 1
	while cc < col_b:
		if not grid.in_bounds(cc, row) or not grid.is_empty(cc, row):
			return
		if _in_target_ring(grid, cc, row):
			return
		if _in_muzzle_lane(grid, cc, row):
			return
		cc += 1
	cc = left_end + 1
	while cc < col_b:
		grid.set_cell(cc, row, GridState.Cell.STRUCTURE)
		cc += 1


## Empilha `kinds` (desenho em células-base, como `_stack`) com a BASE na
## linha `base_row`: a primeira peça nasce EXATAMENTE em `base_row`, de
## modo que ela encosta no Floor que está em `base_row + 1` (solo ou
## ilha). É a primitiva de construção SOBRE plataformas: garante contato
## físico real peça↔Floor por construção, não por proximidade visual.
static func _stack_on_row(grid: GridState, col: int, base_row: int, kinds: Array) -> int:
	var placed := 0
	var row := base_row
	for kind in _layers(kinds):
		if not _put_ob(grid, col, row, kind):
			break
		placed += 1
		row -= 1
	return placed


## Pilar de apoio sob uma ilha alta: coluna de Floor do solo em direção
## à ilha, parando 1 célula ANTES de encostá-la (estalagmite que quase
## alcança o céu — leitura visual de sustentação intencional, sem fundir
## a ilha ao solo: se encostasse, a ilha viraria relevo e deixaria de
## contar como grupo flutuante). Usa o solo ANCORADO
## (`ground_top_row_at`) e para antes de encostar em peça existente ou no
## anel do alvo — nunca fura construção.
static func _float_pillar(grid: GridState, col: int, island_row: int) -> void:
	if not grid.in_bounds(col, island_row):
		return
	var ground := grid.ground_top_row_at(col)
	if ground < 0:
		return
	# Precisa de vão para pilar + 1 célula de respiro (senão a ilha já
	# quase encosta no solo: sem pilar, segue flutuante por pouco).
	if ground - island_row < 3:
		return
	var row := island_row + 1
	while row < ground - 1:
		if not grid.is_empty(col, row):
			return # caminho ocupado: sem pilar (ilha segue flutuante)
		if _in_target_ring(grid, col, row):
			return
		row += 1
	for r in range(island_row + 1, ground - 1):
		grid.set_cell(col, r, GridState.Cell.FLOOR)


## Linha da boca do canhão: as 2 células à frente do Cannon na mesma
## linha. Ilha nunca nasce tampando o tiro de saída.
static func _in_muzzle_lane(grid: GridState, col: int, row: int) -> bool:
	var c := grid.find_first(GridState.Cell.CANNON)
	if c.x < 0:
		return false
	return row == c.y and (col == c.x + 1 or col == c.x + 2)


## Topo de obstáculo mais alto dentro do intervalo [col_a, col_b]:
## retorna Vector2i(col, row) ou (-1,-1) sem obstáculo no vão.
static func _top_obstacle_row_in(grid: GridState, col_a: int, col_b: int) -> Vector2i:
	var lo := mini(col_a, col_b)
	var hi := maxi(col_a, col_b)
	for row in grid.rows:
		for col in range(lo, hi + 1):
			if grid.in_bounds(col, row) and GridState.is_obstacle(grid.get_cell(col, row)):
				return Vector2i(col, row)
	return Vector2i(-1, -1)


## Corredor: o projétil precisa descobrir a passagem. 4 VARIANTES de
## macroformato (mesma intenção "ache o vão", rotas distintas):
##   1 CORREDOR - duas colunas + viga de topo (portal).
##   2 COLMEIA  - pilares alternados com janelas em alturas diferentes.
##   3 ESCADA   - degraus ascendentes (o vão fica no alto/lado).
##   4 GALERIA  - três pilares + duas vigas em níveis opostos (rota alta
##     E rota baixa: o jogador escolhe por onde passar).
static func _build_maze(grid: GridState, rng: RandomNumberGenerator) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	var t := grid.find_first(GridState.Cell.TARGET)
	var left := clampi((c.x + t.x) / 2 - 1, c.x + 2, grid.cols - 1 - GridState.to_cells(2))
	var weak := GridState.Cell.GLASS if rng.randf() < 0.5 else GridState.Cell.STONE # junta fraca
	match rng.randi_range(0, 3):
		1: # COLMEIA: pilares de alturas trocadas, janelas em níveis distintos.
			_silhouette(grid, left, [3, 0, 2, 0, 1], GridState.Cell.STONE, GridState.Cell.STONE, weak)
		2: # ESCADA: degraus subindo — a janela boa fica alta e ao lado.
			_silhouette(grid, left, [1, 2, 3, 4], GridState.Cell.STONE, GridState.Cell.STONE, weak)
		3: # GALERIA: três pilares + viga alta de um lado e viga baixa do
			# outro — duas rotas reais (por cima da viga baixa, por baixo
			# da viga alta). Vigas ancoradas nos topos por construção.
			_silhouette(grid, left, [4, 0, 3, 0, 4], GridState.Cell.STONE, GridState.Cell.STONE, weak)
			_gallery_beam(grid, left, left + 4, true)
			_gallery_beam(grid, left + 2, left + 4, false)
		_: # CORREDOR: duas colunas + viga de topo (portal).
			_stack(grid, left, _repeat(GridState.Cell.STONE, rng.randi_range(2, 3)))
			var h2 := rng.randi_range(3, 4)
			_stack(grid, left + 2, _repeat(GridState.Cell.STONE, h2))
			# Viga no topo unindo as colunas (ponte/corredor): `h2` é
			# desenho em células-base, então a altura empilhada é to_cells.
			# Âncora no solo (`ground_top_row_at`): com ilhas no céu, o
			# topo genérico retornaria a ilha e a viga nasceria no ar.
			var top_row := grid.ground_top_row_at(left + 2) - GridState.to_cells(h2)
			if grid.in_bounds(left + 1, top_row) and grid.is_empty(left + 1, top_row):
				grid.set_cell(left + 1, top_row, GridState.Cell.STRUCTURE)
	# Alvo protegido: o corredor existe, mas o por-cima está fechado.
	if rng.randf() < 0.7:
		_add_target_shelter(grid, rng)


## Array de `n` cópias do mesmo kind (desenho de pilha em células-base).
static func _repeat(kind: int, n: int) -> Array:
	var out: Array = []
	for _i in n:
		out.append(kind)
	return out


## Viga da GALERIA entre dois topos de pilar: `high=true` usa a linha do
## topo mais BAIXO (teto — rota por baixo); `high=false` desce 2-base
## (peitoril — rota por cima). Encaixa horizontalmente nos dois pilares
## (conectada por construção) e recusa o anel do alvo. Retorna se colocou.
static func _gallery_beam(grid: GridState, col_a: int, col_b: int, high: bool) -> bool:
	var top_a := _top_obstacle_row(grid, col_a)
	var top_b := _top_obstacle_row(grid, col_b)
	if top_a < 0 or top_b < 0:
		return false
	var row := maxi(top_a, top_b)
	if not high:
		row += GridState.to_cells(2)
		var floor_a := grid.ground_top_row_at(col_a)
		var floor_b := grid.ground_top_row_at(col_b)
		if row >= mini(floor_a, floor_b):
			return false # peitoril enterrado no solo: sem galeria baixa
	if absi(col_a - col_b) < 2:
		return false
	var step := 1 if col_b > col_a else -1
	var cc := col_a + step
	while cc != col_b:
		if not grid.in_bounds(cc, row) or not grid.is_empty(cc, row):
			return false
		if _in_target_ring(grid, cc, row):
			return false
		cc += step
	cc = col_a + step
	while cc != col_b:
		grid.set_cell(cc, row, GridState.Cell.STRUCTURE)
		cc += step
	return true


## Torre alta no meio: arco cheio por cima + mergulho sobre o alvo.
static func _build_vertical(grid: GridState, rng: RandomNumberGenerator) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	var t := grid.find_first(GridState.Cell.TARGET)
	var mid := clampi((c.x + t.x) / 2, c.x + 2, t.x - 1)
	var h := rng.randi_range(3, 5)
	var weak := GridState.Cell.GLASS # topo fraco
	match rng.randi_range(0, 2):
		1: # FENDA: torre partida em dois — o mergulho tem de passar na fenda.
			_silhouette(grid, mid, [h, 0, h - 1], GridState.Cell.STONE, GridState.Cell.STONE, weak)
		2: # RAMPAS: plataformas descendentes em direção ao alvo.
			_silhouette(grid, mid, [h, h - 1, maxi(1, h - 2)], GridState.Cell.STONE, GridState.Cell.STONE, weak)
		_: # TORRE: coluna única no meio (o mergulho clássico).
			var kinds := _repeat(GridState.Cell.STONE, h)
			kinds[kinds.size() - 1] = weak
			_stack(grid, mid, kinds)


## Fortificação sobre o alvo. 3 VARIANTES de macroformato (mesma
## intenção "o alvo está protegido"):
##   1 TORRE    - torre portante + ala + viga de coroamento.
##   2 CASEMATE - torre lateral alta + beirada pendurada sobre o alvo.
##   3 ZIGURATE - ala assimétrica (uma lateral mais alta que a outra).
static func _build_tower(grid: GridState, rng: RandomNumberGenerator) -> void:
	var t := grid.find_first(GridState.Cell.TARGET)
	var variant := rng.randi_range(0, 2)
	# Torre portante sob o alvo (pirâmide/zigurate simplificada).
	var under: Array = [GridState.Cell.STONE, GridState.Cell.STONE]
	if rng.randf() < 0.5:
		under.append(GridState.Cell.STONE)
	# Limpa a coluna do alvo e reconstrói como torre. Com ilhas no
	# céu, a limpeza preserva Floor (solo E ilha) e esvazia o resto.
	for row in range(t.y + 1, grid.rows):
		if grid.get_cell(t.x, row) == GridState.Cell.FLOOR:
			continue
		grid.set_cell(t.x, row, GridState.Cell.EMPTY)
	var cursor := grid.rows - 2
	# Âncora no solo (relevo ancorado): `floor_top_row_at` retornaria a
	# ilha quando houver uma acima, e a torre nasceria flutuando.
	if grid.ground_top_row_at(t.x) < grid.rows - 1:
		cursor = grid.ground_top_row_at(t.x) - 1
	for kind in _layers(under):
		if cursor <= t.y:
			break
		if grid.is_empty(t.x, cursor):
			grid.set_cell(t.x, cursor, kind)
		cursor -= 1
	# Ala lateral (prédio anexo). A viga de coroamento vai na linha do
	# topo mais BAIXO dos dois (maxi, não mini-1): encosta nos dois
	# lados e nasce conectada, virando telhado/ponte de verdade.
	# O vão respeita o anel do alvo (a viga para antes dele).
	var wing_gap := GridState.to_cells(2)
	var wing := t.x - wing_gap if t.x - wing_gap > GridState.to_cells(3) else t.x + wing_gap
	if not grid.in_bounds(wing, 0):
		return
	match variant:
		1: # CASEMATE: ala alta + beirada pendurada sobre o alvo.
			var roof_row := maxi(0, t.y - GridState.to_cells(1))
			var h_cells := grid.ground_top_row_at(wing) - roof_row
			if h_cells > 0:
				var h_base := ceili(float(h_cells) / float(GridState.RESOLUTION))
				_silhouette(grid, wing, [maxi(2, h_base)], GridState.Cell.STONE, GridState.Cell.STONE, GridState.Cell.GLASS)
				var toward := 1 if wing < t.x else -1
				var arm_len := absi(wing - t.x) - TARGET_RING - 1
				if arm_len > 0:
					_arm(grid, wing, roof_row, toward, arm_len, GridState.Cell.STONE)
				return
			_stack(grid, wing, [GridState.Cell.STONE, GridState.Cell.GLASS])
		2: # ZIGURATE: ala em degraus, um lado mais alto que o outro.
			_silhouette(grid, wing, [rng.randi_range(2, 3), rng.randi_range(1, 2)],
					GridState.Cell.STONE, GridState.Cell.STONE, GridState.Cell.GLASS)
		_:
			_stack(grid, wing, [GridState.Cell.STONE, GridState.Cell.GLASS])
	var top_a := _top_obstacle_row(grid, t.x)
	var top_b := _top_obstacle_row(grid, wing)
	if top_a >= 0 and top_b >= 0:
		var beam_row := maxi(top_a, top_b)
		var step := 1 if wing > t.x else -1
		var cc := t.x + step
		while cc != wing:
			if _in_target_ring(grid, cc, beam_row):
				break
			if grid.in_bounds(cc, beam_row) and grid.is_empty(cc, beam_row):
				grid.set_cell(cc, beam_row, GridState.Cell.STRUCTURE)
			cc += step


static func _top_obstacle_row(grid: GridState, col: int) -> int:
	for row in grid.rows:
		if GridState.is_obstacle(grid.get_cell(col, row)):
			return row
	return -1


## Híbrida: combina duas intenções em posições distintas (barreira +
## espelho + anexo). Metal só a partir da fase 4 (progressão: vidro e
## pedra cedo). A segunda peça entra como SILHUETA (alturas diferentes),
## não como bloco retangulado.
## 3 VARIANTES:   1 PEDRA+METAL - barreira + espelho lateral.
##               2 VIDRO+PEDRA - barreira + monte de desgaste.
##               3 VIDRO+METAL - barreira + parede estreita de metal.
static func _build_mixed(grid: GridState, rng: RandomNumberGenerator, allow_metal: bool) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	var t := grid.find_first(GridState.Cell.TARGET)
	var mid := clampi((c.x + t.x) / 2, c.x + 2, t.x - 1)
	var roll := rng.randf()
	if roll < 0.5 or not allow_metal:
		_build_break(grid, rng)
		var col := clampi(mid + GridState.to_cells(3), 0, grid.cols - 1)
		if allow_metal:
			_silhouette(grid, col, [3, 2], GridState.Cell.STONE, GridState.Cell.METAL, GridState.Cell.METAL)
		else:
			_silhouette(grid, col, [2, 1], GridState.Cell.STONE, GridState.Cell.GLASS, GridState.Cell.GLASS)
	else:
		_build_ricochet(grid, rng)
		_silhouette(grid, clampi(mid - GridState.to_cells(2), 0, grid.cols - 1),
				[2, 3], GridState.Cell.STONE, GridState.Cell.GLASS, GridState.Cell.GLASS)


## Coroamento: vigas de Structure ligando topos de obstáculos (telhados,
## pontes, portais). A viga fica EXATAMENTE na linha do topo mais baixo
## dos dois lados — encosta horizontalmente nos dois pilares, então
## nasce CONECTADA (a versão anterior a posicionava 1 célula acima do
## topo mais alto, encostando em nada, e morria como
## STRUCTURE_ISOLATED: por isso a fase nunca tinha teto e o arco alto
## era sempre livre).
## O vão MÁXIMO é medida física (em células-base); o mínimo é
## topológico (precisa sobrar ao menos 1 célula entre os topos).
static func _add_cap_structures(grid: GridState, rng: RandomNumberGenerator) -> void:
	var tops: Array = []
	for col in grid.cols:
		var r := _top_obstacle_row(grid, col)
		if r >= 0:
			tops.append(Vector2i(col, r))
	if tops.size() < 2:
		return
	var t := grid.find_first(GridState.Cell.TARGET)
	# Uma fase pode querer 1 viga (ponte única) ou 2 (teto + portal).
	var want := 1 + (1 if rng.randf() < 0.6 else 0)
	var placed := 0
	var rows_used: Array[int] = []
	for pair in _pairs_by_span(tops):
		if placed >= want:
			break
		if _try_beam(grid, pair[0] as Vector2i, pair[1] as Vector2i, t, rows_used):
			placed += 1


## Pares de topos ordenados pelo vão (mais largo primeiro): a viga
## larga vira teto/ponte de verdade; as seguintes viram portais menores.
static func _pairs_by_span(tops: Array) -> Array:
	var pairs: Array = []
	for i in range(tops.size()):
		for j in range(i + 1, tops.size()):
			pairs.append([tops[i], tops[j]])
	pairs.sort_custom(func(p: Array, q: Array) -> bool:
		return absi((p[0] as Vector2i).x - (p[1] as Vector2i).x) > absi((q[0] as Vector2i).x - (q[1] as Vector2i).x))
	return pairs


## Tenta ligar os topos a e b com uma viga. Exige vão físico livre, a
## linha do topo mais baixo vazia em todo o vão e os dois topos do
## mesmo lado do alvo (nunca encurrala o alvo nem crava viga na linha
## dele). O traçado recusa o anel do alvo por construção. Devolve true
## quando posicionou.
static func _try_beam(grid: GridState, a: Vector2i, b: Vector2i, t: Vector2i, rows_used: Array[int]) -> bool:
	if absi(a.x - b.x) < 2 or absi(a.x - b.x) > GridState.to_cells(4):
		return false
	var row := maxi(a.y, b.y)
	if row in rows_used:
		return false
	if (a.y > t.y) != (b.y > t.y):
		return false
	var step := 1 if b.x > a.x else -1
	var cc := a.x + step
	while cc != b.x:
		if not grid.in_bounds(cc, row) or not grid.is_empty(cc, row):
			return false
		if _in_target_ring(grid, cc, row):
			return false
		cc += step
	cc = a.x + step
	while cc != b.x:
		grid.set_cell(cc, row, GridState.Cell.STRUCTURE)
		cc += step
	rows_used.append(row)
	return true


## Detalhe de solo: pilhas curtas ancoradas no Floor espalhadas pela
## base da fase. Existe para a fase GENUÍNAMENTE usar a resolução extra
## (mais elementos, menores, melhor distribuídos — a mesma área física
## comporta mais peças). Entra DEPOIS das vigas de coroamento para não
## alimentar a lógica de viga flutuante; nunca toca a zona da boca do
## canhão e nunca usa Metal (a progressão de material é do arquétipo).
static func _add_ground_details(grid: GridState, rng: RandomNumberGenerator) -> void:
	var c := grid.find_first(GridState.Cell.CANNON)
	var min_col := maxi(GridState.to_cells(4), c.x + 3)
	if min_col > grid.cols - 1:
		return
	var designs: Array = [
		[GridState.Cell.GLASS],
		[GridState.Cell.STONE],
		[GridState.Cell.STONE, GridState.Cell.GLASS],
		[GridState.Cell.GLASS, GridState.Cell.GLASS],
		[GridState.Cell.STONE, GridState.Cell.STONE, GridState.Cell.GLASS],
	]
	for _spot in GridState.to_cells(rng.randi_range(1, 3)):
		var col := rng.randi_range(min_col, grid.cols - 1)
		# Detalhe de SOLO: ancora no relevo ancorado (`ground_top_row_at`
		# retorna -1 quando a coluna só tem ilha — nesse caso não há solo
		# para detalhar e a coluna é pulada, sem empilhar sobre a ilha).
		var ground := grid.ground_top_row_at(col)
		if ground < 0:
			continue
		var top := ground - 1
		if not grid.in_bounds(col, top) or not grid.is_empty(col, top):
			continue # coluna já ocupada (alvo/peça/viga): nada a detalhar
		if _in_target_ring(grid, col, top):
			continue # anel do alvo: sem detalhe colado nele
		_stack(grid, col, designs[rng.randi_range(0, designs.size() - 1)])


# ---- Conversão lógica -> dados (instanciação fica no LevelBuilder) ----

static func to_def(grid: GridState, seed_value: int, level_number: int, ammo: int) -> LevelDefinition:
	var def := LevelDefinition.new()
	def.seed = seed_value
	def.level_number = level_number
	def.ammo = ammo
	def.world_bounds = grid.phase_bounds()
	# Origem no centro da célula: o pé (FOOT_DROP x escala) cai exatamente
	# no topo do Floor (meia célula abaixo da origem).
	def.cannon_position = GridLevelValidator.cannon_world_pos(grid)
	# Escala da arte do canhão acompanha a célula (mesma proporção).
	def.cannon_scale = Cannon.CANNON_SCALE / GridState.RESOLUTION
	# Floors: tile de exatamente CELL_SIZE (500px de arte+colisor).
	for row in grid.rows:
		for col in grid.cols:
			if grid.get_cell(col, row) == GridState.Cell.FLOOR:
				var floor := FloorDefinition.new()
				floor.position = grid.world_pos(col, row)
				floor.scale = GridState.cell_scale_for(Vector2(500, 500))
				def.floors.append(floor)
	# Obstáculos (ids determinísticos em varredura linha-coluna).
	var id_by_cell := {}
	var n := 0
	for row in grid.rows:
		for col in grid.cols:
			var v := grid.get_cell(col, row)
			if not GridState.is_obstacle(v):
				continue
			n += 1
			var ob := ObstacleDefinition.new()
			ob.id = "obs_%02d" % n
			ob.kind = _kind_for(v)
			ob.position = grid.world_pos(col, row)
			# Escala exata da célula a partir da arte/colisor reais
			# (vidro 952x935, pedra 500x500, metal 547x547).
			ob.scale = GridState.cell_scale_for(MaterialRules.base_size(_kind_for(v)))
			ob.group = grid.archetype
			ob.role = _role_for(grid, col, row)
			ob.anchor = _anchor_for(grid, id_by_cell, col, row)
			ob.mechanic = _mechanic_for(v)
			def.obstacles.append(ob)
			id_by_cell[Vector2i(col, row)] = ob.id
	# Structures com links declarados a partir da vizinhança.
	var m := 0
	for row in grid.rows:
		for col in grid.cols:
			if grid.get_cell(col, row) != GridState.Cell.STRUCTURE:
				continue
			m += 1
			var links := _links_for(grid, id_by_cell, col, row)
			var st := StructureDefinition.new()
			st.id = "struct_%02d" % m
			st.position = grid.world_pos(col, row)
			st.rotation_degrees = 90.0 if _is_horizontal_link(grid, col, row) else 0.0
			# Viga de exatamente CELL_SIZE (arte 482x448, rotação preserva).
			st.scale = GridState.cell_scale_for(Vector2(482, 448))
			if (links[0] as String).is_empty() or (links[1] as String).is_empty():
				st.role = StructureDefinition.ROLE_SUPPORT
				st.link_a = links[0] if not (links[0] as String).is_empty() else links[1]
				st.link_b = ""
			else:
				st.role = StructureDefinition.ROLE_BEAM
				st.link_a = links[0]
				st.link_b = links[1]
			def.structures.append(st)
	# Target.
	var t := grid.find_first(GridState.Cell.TARGET)
	def.target = TargetDefinition.new()
	def.target.position = grid.world_pos(t.x, t.y)
	def.target.rotation_degrees = 90.0 if (seed_value + level_number) % 2 == 0 else 0.0
	def.target.role = &"high" if grid.archetype == ARCH_VERTICAL else (&"sky" if grid.archetype == ARCH_FLOAT else &"foot")
	def.target.exception = grid.archetype == ARCH_RICOCHET or grid.archetype == ARCH_MAZE or grid.archetype == ARCH_FLOAT
	var tags: Array[StringName] = [grid.archetype, &"grid"]
	def.composition_tags = tags
	return def


static func _kind_for(v: int) -> StringName:
	match v:
		GridState.Cell.GLASS:
			return ObstacleDefinition.KIND_GLASS
		GridState.Cell.METAL:
			return ObstacleDefinition.KIND_METAL
	return ObstacleDefinition.KIND_STONE


static func _mechanic_for(v: int) -> StringName:
	match v:
		GridState.Cell.GLASS:
			return &"breakable"
		GridState.Cell.METAL:
			return &"ricochet"
	return &"wear"


static func _role_for(grid: GridState, col: int, row: int) -> String:
	var below := grid.get_cell(col, row + 1)
	if below == GridState.Cell.FLOOR:
		return "base"
	var v := grid.get_cell(col, row)
	if v == GridState.Cell.METAL:
		return "mirror"
	if GridState.is_obstacle(below) or below == GridState.Cell.STRUCTURE:
		return "joint"
	if GridState.is_obstacle(grid.get_cell(col, row - 1)):
		return "shaft"
	# Peça sobre Floor de ilha sempre cai no "base" acima (o Floor da
	# ilha é vizinho direto); este ramo só cobre topo de pilha isolada.
	return "top"


static func _anchor_for(grid: GridState, id_by_cell: Dictionary, col: int, row: int) -> String:
	var below := grid.get_cell(col, row + 1)
	if below == GridState.Cell.FLOOR:
		return "floor"
	var below_key := Vector2i(col, row + 1)
	if id_by_cell.has(below_key):
		return String(id_by_cell[below_key])
	# Sem pai abaixo: ancora na vizinhança lateral quando houver (peça
	# de topo em pilha larga); senão o Floor (toda peça válida alcança
	# algum Floor pela BFS do validador — sem "céu" sem pai físico).
	var left_key := Vector2i(col - 1, row)
	var right_key := Vector2i(col + 1, row)
	if id_by_cell.has(left_key):
		return String(id_by_cell[left_key])
	if id_by_cell.has(right_key):
		return String(id_by_cell[right_key])
	return "floor"


static func _links_for(grid: GridState, id_by_cell: Dictionary, col: int, row: int) -> Array:
	var found: Array = []
	var dirs := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]
	for d in dirs:
		var key := Vector2i(col + d.x, row + d.y)
		if id_by_cell.has(key):
			found.append(String(id_by_cell[key]))
		elif grid.get_cell(key.x, key.y) == GridState.Cell.FLOOR:
			found.append("floor")
		if found.size() >= 2:
			break
	while found.size() < 2:
		found.append("")
	return found


static func _is_horizontal_link(grid: GridState, col: int, row: int) -> bool:
	var l := grid.get_cell(col - 1, row)
	var r := grid.get_cell(col + 1, row)
	var horiz := (GridState.is_obstacle(l) or l == GridState.Cell.STRUCTURE) or (GridState.is_obstacle(r) or r == GridState.Cell.STRUCTURE)
	var u := grid.get_cell(col, row - 1)
	var d := grid.get_cell(col, row + 1)
	var vert := (GridState.is_obstacle(u) or u == GridState.Cell.STRUCTURE) or (GridState.is_obstacle(d) or d == GridState.Cell.STRUCTURE)
	if horiz and not vert:
		return true
	if vert and not horiz:
		return false
	return abs(grid.world_pos(col - 1, row).x - grid.world_pos(col + 1, row).x) >= abs(grid.world_pos(col, row - 1).y - grid.world_pos(col, row + 1).y)


## Rede final: fase mínima válida (barreira de vidro = desafio de
## destruição; arco aberto existe ignorando obstáculos). O alvo nasce
## com o anel livre por construção (alvo alto, barreira no meio).
## Todos os números aqui são células-base: na resolução 1 o desenho é
## idêntico ao original; na resolução N ele cresce na mesma proporção.
static func _ultimate_grid(_level_number: int) -> GridState:
	var grid := GridState.new(GridState.to_cells(13), GridState.to_cells(8))
	grid.archetype = ARCH_BREAK
	for col in grid.cols:
		grid.set_cell(col, grid.rows - 1, GridState.Cell.FLOOR)
	# Relevo mínimo (longe da boca do canhão e da reta do desafio).
	for col in [GridState.to_cells(4), GridState.to_cells(5)]:
		grid.set_cell(col, grid.rows - 2, GridState.Cell.FLOOR)
	grid.set_cell(GridState.to_cells(1), grid.rows - 2, GridState.Cell.CANNON)
	var tcol := grid.cols - 2
	var trow := grid.rows - 1 - GridState.to_cells(3)
	grid.set_cell(tcol, trow, GridState.Cell.TARGET)
	var mid := GridState.to_cells(7)
	# Barreira de 2 células-base de altura sobre o piso, longe do alvo.
	for step in GridState.to_cells(2):
		if absi(mid - tcol) > TARGET_RING or absi(grid.rows - 2 - step - trow) > TARGET_RING:
			grid.set_cell(mid, grid.rows - 2 - step, GridState.Cell.GLASS)
	_clear_target_ring(grid)
	return grid
