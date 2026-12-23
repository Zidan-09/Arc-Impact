extends SceneTree
## Teste do caminho barato do editor Sandbox (correção de desempenho Android):
##  1) SandboxValidator.validate_hard ≡ validate em ok/hard/message para uma
##     bateria de grades (o Testar/status não podem ter mudado);
##  2) Editor real: status imediato por célula (sem rodar sample_arcs),
##     sufixo de avisos via debounce (1x por pausa), Testar idêntico.
## Uso: godot --headless --path . -s res://components/systems/sandbox/tests/sandbox_hard_path_test.gd

const AMMO := 4


func _init() -> void:
	_run()


func _run() -> void:
	var failures := 0
	failures += _test_equivalence()
	failures += await _test_editor_debounce()
	if failures == 0:
		print("SANDBOX_HARD_PATH_TEST: PASS")
	else:
		printerr("SANDBOX_HARD_PATH_TEST: FAIL (%d)" % failures)
	quit(failures)


# ---------------------------------------------------------------- equivalência

func _test_equivalence() -> int:
	print("=== [equiv] validate_hard vs validate ===")
	var failures := 0
	for spec in _grids():
		var g: GridState = spec[1]
		var full := SandboxValidator.validate(g, AMMO)
		var hard := SandboxValidator.validate_hard(g)
		var ok_full := bool(full["ok"])
		var ok_hard := bool(hard["ok"])
		var msg_full := String(full["message"])
		var msg_hard := String(hard["message"])
		var hard_full := PackedStringArray(full["hard"])
		var hard_only := PackedStringArray(hard["hard"])
		if ok_full != ok_hard or msg_full != msg_hard or hard_full != hard_only:
			printerr("  [equiv] FALHOU em '%s': ok %s/%s hard %s/%s msg '%s'/'%s'" % [
				spec[0], str(ok_hard), str(ok_full), str(hard_only), str(hard_full), msg_hard, msg_full])
			failures += 1
		else:
			print("  [equiv] ok: '%s' (ok=%s hard=%s)" % [spec[0], str(ok_hard), str(hard_only)])
	return failures


## Pares (nome, grade): cenários que exercitam todos os códigos HARDS e
## alguns SOFT — o contrato é: ok/hard/message iguais nos dois caminhos.
func _grids() -> Array:
	var out: Array = []
	var clean := _base(true)
	out.append(["limpa (estrutura completa)", clean])
	var few := _base(false)
	out.append(["poucos elementos (TRIVIAL soft)", few])
	# Sem canhão (NO_CANNON hard)
	var no_cannon := _base(true)
	no_cannon.set_cell(2, 14, GridState.Cell.EMPTY)
	out.append(["sem canhão", no_cannon])
	# Canhão fora da zona esquerda (CANNON_SIDE hard)
	var side := _base(true)
	side.set_cell(2, 14, GridState.Cell.EMPTY)
	side.set_cell(12, 14, GridState.Cell.CANNON)
	out.append(["canhão fora da zona", side])
	# Canhão sem apoio (CANNON_FLOATING hard)
	var floating := _base(true)
	floating.set_cell(2, 14, GridState.Cell.EMPTY)
	floating.set_cell(2, 10, GridState.Cell.CANNON)
	out.append(["canhão flutuando", floating])
	# Boca bloqueada (MUZZLE_BLOCKED hard)
	var blocked := _base(true)
	blocked.set_cell(3, 14, GridState.Cell.GLASS)
	out.append(["boca bloqueada", blocked])
	# Sem alvo (NO_TARGET hard)
	var no_target := _base(true)
	no_target.set_cell(20, 4, GridState.Cell.EMPTY)
	out.append(["sem alvo", no_target])
	# Alvo na linha do piso (TARGET_ON_FLOOR hard)
	var on_floor := _base(true)
	on_floor.set_cell(20, 4, GridState.Cell.EMPTY)
	on_floor.set_cell(20, 15, GridState.Cell.TARGET)
	out.append(["alvo na linha do piso", on_floor])
	# Buraco no piso (FLOOR_GAP hard)
	var gap := _base(true)
	gap.set_cell(5, 15, GridState.Cell.EMPTY)
	out.append(["buraco no piso", gap])
	# Obstáculo isolado (OBSTACLE_FLOATING soft; hard deve continuar ok)
	var isolated := _base(true)
	isolated.set_cell(25, 0, GridState.Cell.GLASS)
	out.append(["obstáculo isolado (soft)", isolated])
	# Espinho ANCORADO válido (base no Floor, ápice vazio) => nenhum erro
	var spike_ok := _base(true)
	spike_ok.set_cell(25, 14, GridState.Cell.SPIKE_UP)
	out.append(["espinho ancorado (hard ok)", spike_ok])
	# Espinho SEM apoio (base = célula vazia, longe do Floor) =>
	# SPIKE_UNANCHORED (sem furar o piso, p/ isolar só o código do espinho)
	var spike_float := _base(true)
	spike_float.set_cell(25, 10, GridState.Cell.SPIKE_UP)
	out.append(["espinho sem apoio", spike_float])
	# Espinho com ápice bloqueado (célula à frente ocupada) => SPIKE_BLOCKED
	# (base continua no Floor — só o ápice está tapado)
	var spike_blocked := _base(true)
	spike_blocked.set_cell(25, 14, GridState.Cell.SPIKE_UP)
	spike_blocked.set_cell(25, 13, GridState.Cell.GLASS) # ocupa o ápice
	out.append(["espinho bloqueado na frente", spike_blocked])
	return out


## Grade 26x16 como o editor monta (archetype "custom"). `dense` = ~60
## elementos conectados, fora da reta canhão→alvo.
func _base(dense: bool) -> GridState:
	var g := GridState.new(26, 16)
	g.archetype = &"custom"
	for col in 26:
		g.set_cell(col, 15, GridState.Cell.FLOOR)
	g.set_cell(10, 14, GridState.Cell.FLOOR)
	g.set_cell(11, 14, GridState.Cell.FLOOR)
	g.set_cell(2, 14, GridState.Cell.CANNON)
	g.set_cell(20, 4, GridState.Cell.TARGET)
	if not dense:
		return g
	var direct := {}
	for cell in GridLevelValidator._direct_cells(g):
		direct[cell] = true
	for row in range(12, 15):
		for col in range(6, 20):
			if row == 14 and (col == 10 or col == 11):
				continue
			if direct.has(Vector2i(col, row)):
				continue
			g.set_cell(col, row, GridState.Cell.GLASS)
	for row in range(7, 12):
		for col in range(15, 20):
			if direct.has(Vector2i(col, row)):
				continue
			g.set_cell(col, row, GridState.Cell.GLASS)
	return g


# --------------------------------------------------- debounce no editor real

func _test_editor_debounce() -> int:
	print("=== [editor] debounce de avisos ===")
	var failures := 0
	await process_frame
	var sub := SubViewport.new()
	sub.size = Vector2i(1280, 720)
	root.add_child(sub)
	await process_frame
	var packed: PackedScene = ResourceLoader.load("res://screens/sandbox_editor.tscn")
	var ed = packed.instantiate()
	sub.add_child(ed)
	for i in 10:
		await process_frame
	if ed._lv == null or ed._grid == null:
		printerr("  [editor] FALHOU: editor sem _lv/_grid")
		return 1

	# 1) Grade com SOFT mas sem HARD: imediato = "Pronta para testar" SEM
	#    sufixo (prova que a célula não disparou o validate completo) e o
	#    debounce agendado.
	var soft_grid := _base(true)
	soft_grid.set_cell(25, 0, GridState.Cell.GLASS) # isolado => soft
	ed._grid = soft_grid
	ed._revalidate()
	if ed.status_label.text != "Pronta para testar":
		printerr("  [editor] FALHOU: status imediato = '%s' (esperado sem sufixo)" % ed.status_label.text)
		failures += 1
	elif ed.test_button.disabled:
		printerr("  [editor] FALHOU: Testar desabilitado com hard ok")
		failures += 1
	elif ed._soft_timer <= 0.0:
		printerr("  [editor] FALHOU: debounce de avisos não agendado")
		failures += 1
	else:
		print("  [editor] ok: status imediato sem sufixo + debounce agendado (t=%.2f)" % ed._soft_timer)

	# 2) Mudanças contínuas (1/frame) NÃO zeram o debounce => 1 validação
	#    completa por pausa, nunca 1 por célula.
	var stroked := true
	for i in 15:
		var v: int = ed._grid.get_cell(16, 13)
		ed._grid.set_cell(16, 13, GridState.Cell.EMPTY if v == GridState.Cell.GLASS else GridState.Cell.GLASS)
		ed._revalidate()
		await process_frame
		if ed._soft_timer <= 0.0:
			printerr("  [editor] FALHOU: debounce zerou durante edição contínua (frame %d)" % i)
			failures += 1
			stroked = false
			break
		if ed.status_label.text != "Pronta para testar":
			printerr("  [editor] FALHOU: sufixo de avisos apareceu no meio do traço: '%s'" % ed.status_label.text)
			failures += 1
			stroked = false
			break
	if stroked:
		print("  [editor] ok: edição contínua sem validação completa por célula")

	# 3) Após a pausa, o validate completo roda 1x e o status converge para
	#    o texto antigo (com sufixo de avisos — soft existe na grade).
	var converged := false
	for i in 600:
		if "aviso" in ed.status_label.text:
			converged = true
			break
		await process_frame
	if not converged:
		printerr("  [editor] FALHOU: sufixo de avisos não apareceu após a pausa (status='%s')" % ed.status_label.text)
		failures += 1
	elif ed.test_button.disabled:
		printerr("  [editor] FALHOU: soft não pode bloquear o Testar")
		failures += 1
	else:
		print("  [editor] ok: sufixo '%s' após a pausa" % ed.status_label.text)

	# 4) Hard falhando: mensagem imediata, Testar bloqueado, SEM agendar o
	#    completo (soft não afeta nada quando o hard falha).
	var no_cannon := _base(true)
	no_cannon.set_cell(2, 14, GridState.Cell.EMPTY)
	ed._grid = no_cannon
	ed._revalidate()
	if not ed.test_button.disabled:
		printerr("  [editor] FALHOU: Testar habilitado sem canhão")
		failures += 1
	elif not ("Falta o canhão" in ed.status_label.text):
		printerr("  [editor] FALHOU: status sem canhão = '%s'" % ed.status_label.text)
		failures += 1
	elif ed._soft_timer > 0.0:
		printerr("  [editor] FALHOU: debounce agendado com hard falhando")
		failures += 1
	else:
		print("  [editor] ok: hard falhando => mensagem imediata, sem debounce")

	# 5) Testar inválido usa o caminho barato e nem sai da cena.
	var before := current_scene
	ed._on_test_pressed()
	if current_scene != before:
		printerr("  [editor] FALHOU: Testar inválido trocou de cena")
		failures += 1
	elif not ("Falta o canhão" in ed.hint.text):
		printerr("  [editor] FALHOU: dica do Testar = '%s'" % ed.hint.text)
		failures += 1
	else:
		print("  [editor] ok: Testar inválido bloqueado com a mesma mensagem")

	ed.queue_free()
	return failures
