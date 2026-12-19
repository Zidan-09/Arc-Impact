extends SceneTree
## Sonda de desempenho do editor Sandbox (gargalo Android).
## Mede o custo REAL do caminho executado a cada célula pintada:
##  (1) SandboxValidator.validate — inclui GridLevelValidator.sample_arcs
##      quando a estrutura está LIMPA (o caso de uma grade completa);
##  (2) caminho estrutural barato (piso/canhão/alvo, sem balística);
##  (3) frame do SandboxGridView._draw() vazio vs. cheio (queue_redraw real).
## Uso: godot --headless --path . -s res://components/systems/sandbox/tests/sandbox_perf_probe.gd

const AMMO := 4


class ProbeGV extends SandboxGridView:
	var draw_count := 0

	func _draw() -> void:
		draw_count += 1
		super._draw()


func _init() -> void:
	_bench_validate()
	await _bench_draw()
	print("PROBE_DONE")
	quit(0)


# ---------------------------------------------------------------- validação

func _bench_validate() -> void:
	print("=== PROBE sandbox perf: validacao ===")
	var few := _build_grid(false)
	var full := _build_grid(true)
	print("PROBE full: %d celulas nao vazias de %d" % [_count_non_empty(full), full.cols * full.rows])
	var res := SandboxValidator.validate(full, AMMO)
	print("PROBE validate(full) ok=%s hard=%s soft=%s" % [str(res["ok"]), str(res["hard"]), str(res["soft"])])
	var resf := SandboxValidator.validate(few, AMMO)
	print("PROBE validate(few)  ok=%s hard=%s soft=%s" % [str(resf["ok"]), str(resf["hard"]), str(resf["soft"])])
	_p("validate(full)  [hoje: custo POR CELULA pintada]", _avg_ms(func(): SandboxValidator.validate(full, AMMO), 20))
	_p("sample_arcs(full) [o bulk do validate]", _avg_ms(func(): GridLevelValidator.sample_arcs(full, AMMO), 20))
	_p("validate(few)   [estrutura suja => sem balistica]", _avg_ms(func(): SandboxValidator.validate(few, AMMO), 20))
	_p("validate_hard (novo caminho POR CELULA do editor)", _avg_ms(func(): SandboxValidator.validate_hard(full), 20))
	# Traçado realista: 50 células pintadas em sequência (1 validate por
	# célula — exatamente o que _apply_tool faz hoje em cada mudança).
	var t0 := Time.get_ticks_usec()
	var worst := 0.0
	for i in 50:
		var c0 := Time.get_ticks_usec()
		_toggle(full)
		SandboxValidator.validate(full, AMMO)
		worst = maxf(worst, float(Time.get_ticks_usec() - c0) / 1000.0)
	var total := float(Time.get_ticks_usec() - t0) / 1000.0
	print("PROBE traco de 50 celulas (validate por celula): total=%.1f ms | pior celula=%.1f ms" % [total, worst])
	# Referência: 10 células trocadas no MESMO frame (arrasto rápido).
	var t1 := Time.get_ticks_usec()
	for i in 10:
		_toggle(full)
		SandboxValidator.validate(full, AMMO)
	print("PROBE 10 celulas num so frame (arrasto): %.1f ms" % (float(Time.get_ticks_usec() - t1) / 1000.0))
	# Com a correção: 50 células com validate_hard + 1 validate completo
	# (o debounce roda 1x quando o editor fica ocioso).
	var t2 := Time.get_ticks_usec()
	for i in 50:
		_toggle(full)
		SandboxValidator.validate_hard(full)
	SandboxValidator.validate(full, AMMO)
	print("PROBE traco de 50 celulas COM correcao (50 hard + 1 completo): %.1f ms" % (float(Time.get_ticks_usec() - t2) / 1000.0))


func _avg_ms(cb: Callable, n: int) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		cb.call()
	return float(Time.get_ticks_usec() - t0) / 1000.0 / float(n)


func _p(label: String, ms: float) -> void:
	print("PROBE %-58s = %8.3f ms" % [label, ms])


func _toggle(grid: GridState) -> void:
	# Alterna uma célula da massa entre GLASS/EMPTY (mantém a estrutura limpa).
	var v := grid.get_cell(16, 13)
	grid.set_cell(16, 13, GridState.Cell.EMPTY if v == GridState.Cell.GLASS else GridState.Cell.GLASS)


func _count_non_empty(grid: GridState) -> int:
	var n := 0
	for v in grid.cells:
		if v != GridState.Cell.EMPTY:
			n += 1
	return n


## Grade 26x16 como o editor monta (CustomLevel.to_grid => archetype
## "custom"): piso+relevo+canhão+alvo; `dense` adiciona ~70 elementos
## conectados ao Floor, nunca sobre a reta canhão→alvo.
func _build_grid(dense: bool) -> GridState:
	var g := GridState.new(26, 16)
	g.archetype = &"custom" # igual a CustomLevel.to_grid()
	for col in 26:
		g.set_cell(col, 15, GridState.Cell.FLOOR)
	g.set_cell(10, 14, GridState.Cell.FLOOR)
	g.set_cell(11, 14, GridState.Cell.FLOOR)
	g.set_cell(2, 14, GridState.Cell.CANNON)
	g.set_cell(20, 4, GridState.Cell.TARGET)
	if not dense:
		return g
	# Reta direta calculada ANTES de preencher: nunca pinta sobre ela
	# (senão a travessia do arco desacelera e o cenário não é limpo).
	var direct := {}
	for cell in GridLevelValidator._direct_cells(g):
		direct[cell] = true
	for row in range(12, 15):
		for col in range(6, 20):
			if row == 14 and (col == 10 or col == 11):
				continue # preserva o relevo do piso
			if direct.has(Vector2i(col, row)):
				continue # mantém a reta canhão→alvo livre
			g.set_cell(col, row, GridState.Cell.GLASS)
	for row in range(7, 12):
		for col in range(15, 20):
			if direct.has(Vector2i(col, row)):
				continue
			g.set_cell(col, row, GridState.Cell.GLASS)
	return g


# ------------------------------------------------------------------- desenho

func _bench_draw() -> void:
	await process_frame
	var sub := SubViewport.new()
	sub.size = Vector2i(1280, 720)
	root.add_child(sub)
	await process_frame
	var gv := ProbeGV.new()
	sub.add_child(gv)
	print("=== PROBE sandbox perf: GridView._draw() ===")
	# Linha de base: frames SEM redraw.
	var base := await _frame_ms(gv, 30, false)
	# Com redraw real (queue_redraw executa _draw no frame seguinte).
	var empty_draws := await _draw_bench(gv, "vazia", GridState.new(26, 16))
	var full_draws := await _draw_bench(gv, "real (~70 elementos)", _build_grid(true))
	var all := GridState.new(26, 16)
	for row in 16:
		for col in 26:
			all.set_cell(col, row, GridState.Cell.GLASS)
	all.set_cell(2, 14, GridState.Cell.CANNON)
	all.set_cell(20, 4, GridState.Cell.TARGET)
	all.archetype = &"custom"
	var max_draws := await _draw_bench(gv, "cheia (416 elementos)", all)
	print("PROBE frames base (sem redraw)      = %.3f ms/frame" % base)
	print("PROBE draws executados: vazia=%d real=%d cheia=%d (esperado ~30 cada)" % [empty_draws, full_draws, max_draws])


## Mede a duração média de N frames com redraw forçado; devolve o nº de
## _draw() executados (confirma que o caminho medido é o real).
func _draw_bench(gv: ProbeGV, label: String, grid: GridState) -> int:
	gv.set_grid(grid)
	var before := gv.draw_count
	var ms := await _frame_ms(gv, 30)
	print("PROBE frame com _draw [%-20s] = %7.3f ms/frame" % [label, ms])
	return gv.draw_count - before


func _frame_ms(gv: ProbeGV, n: int, redraw: bool = true) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		if redraw:
			gv.queue_redraw()
		await process_frame
	return float(Time.get_ticks_usec() - t0) / 1000.0 / float(n)
