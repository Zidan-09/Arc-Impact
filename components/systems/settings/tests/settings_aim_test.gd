extends SceneTree
## Teste do hub de mira (SettingsManager): os 3 modos de controle precisam
## traduzir o gesto no delta correto do canhão.
## Roda headless, sem framework:
##   godot --headless --path . -s res://components/systems/settings/tests/settings_aim_test.gd
## Saída: "SETTINGS_AIM_TEST: PASS" (exit 0) ou FAIL com detalhes (exit 1).
## Usa um arquivo isolado (`TEST_PATH`) para nunca tocar nas settings reais.
## Pré-requisito: abrir o projeto no editor ao menos uma vez para o
## cache de global classes (class_name) estar atualizado.

const TEST_PATH := "user://settings_aim_test.json"


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var failures := 0
	failures += _check_vertical()
	failures += _check_horizontal()
	failures += _check_arc()
	failures += _check_persistence()
	_cleanup()
	if failures == 0:
		print("SETTINGS_AIM_TEST: PASS")
	else:
		printerr("SETTINGS_AIM_TEST: FAIL (%d checagens falharam)" % failures)
	quit(failures)


func _cleanup() -> void:
	SettingsManager.reset_cache()
	for suffix in ["", ".tmp", ".bak"]:
		var p: String = TEST_PATH + String(suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


## Vertical (0): arrastar para cima (relative.y < 0) SOBE o canhão
## (delta > 0); a inversão troca o sinal. Horizontal é ignorado aqui.
func _check_vertical() -> int:
	_cleanup()
	SettingsManager.set_control_type(SettingsManager.CONTROL_VERTICAL, TEST_PATH)
	SettingsManager.set_invert_y(false, TEST_PATH)
	var up := SettingsManager.angle_input(Vector2(10.0, -5.0), TEST_PATH)
	if up <= 0.0:
		printerr("  [vertical] arrastar p/ cima deveria subir (veio %s)." % str(up))
		return 1
	var down := SettingsManager.angle_input(Vector2(0.0, 7.0), TEST_PATH)
	if down >= 0.0:
		printerr("  [vertical] arrastar p/ baixo deveria descer (veio %s)." % str(down))
		return 1
	# Inversão do eixo Y: troca o sinal do delta vertical.
	SettingsManager.set_invert_y(true, TEST_PATH)
	var inverted := SettingsManager.angle_input(Vector2(0.0, -5.0), TEST_PATH)
	if inverted >= 0.0:
		printerr("  [vertical] com inversão, subir deveria descer (veio %s)." % str(inverted))
		return 1
	return 0


## Horizontal (1): arrastar para a direita (relative.x > 0) DESCE o canhão
## (manipulação direta, segue o dedo — igual ao vertical); a inversão do
## eixo Y não afeta este modo.
func _check_horizontal() -> int:
	_cleanup()
	SettingsManager.set_control_type(SettingsManager.CONTROL_HORIZONTAL, TEST_PATH)
	var right := SettingsManager.angle_input(Vector2(6.0, 999.0), TEST_PATH)
	if right >= 0.0:
		printerr("  [horizontal] arrastar p/ direita deveria descer (veio %s)." % str(right))
		return 1
	var left := SettingsManager.angle_input(Vector2(-6.0, -999.0), TEST_PATH)
	if left <= 0.0:
		printerr("  [horizontal] arrastar p/ esquerda deveria subir (veio %s)." % str(left))
		return 1
	SettingsManager.set_invert_y(true, TEST_PATH)
	var with_invert := SettingsManager.angle_input(Vector2(6.0, 0.0), TEST_PATH)
	if with_invert >= 0.0:
		printerr("  [horizontal] inversão de Y não deveria afetar (veio %s)." % str(with_invert))
		return 1
	return 0


## Arco (2): desenhar o semicírculo da referência (da esquerda para baixo,
## anti-horário ao redor do pivô) AUMENTA o ângulo; o desenho inverso
## (horário) DIMINUI. Toque parado/central não move nada.
func _check_arc() -> int:
	var pivot := Vector2.ZERO
	# Esquerda -> baixo = anti-horário = sobe o canhão.
	var up := SettingsManager.aim_delta_arc(Vector2(-40.0, 0.0), Vector2(0.0, 40.0), pivot)
	if up <= 0.0:
		printerr("  [arco] esquerda->baixo deveria subir (veio %s)." % str(up))
		return 1
	# Baixo -> esquerda = horário = desce o canhão.
	var down := SettingsManager.aim_delta_arc(Vector2(0.0, 40.0), Vector2(-40.0, 0.0), pivot)
	if down >= 0.0:
		printerr("  [arco] baixo->esquerda deveria descer (veio %s)." % str(down))
		return 1
	# Simetria: o gesto inverso desfaz o anterior.
	if absf(up + down) > 0.001:
		printerr("  [arco] gestos inversos deveriam se anular (%s vs %s)." % [str(up), str(down)])
		return 1
	# Toque parado no centro: sem delta (zona morta anti-jitter).
	var still := SettingsManager.aim_delta_arc(Vector2(2.0, 1.0), Vector2(3.0, 1.0), pivot)
	if still != 0.0:
		printerr("  [arco] toque parado deveria dar 0 (veio %s)." % str(still))
		return 1
	return 0


## O modo escolhido persiste no arquivo (recarrega do disco).
func _check_persistence() -> int:
	_cleanup()
	SettingsManager.set_control_type(SettingsManager.CONTROL_HORIZONTAL, TEST_PATH)
	SettingsManager.reset_cache()
	if SettingsManager.get_control_type(TEST_PATH) != SettingsManager.CONTROL_HORIZONTAL:
		printerr("  [persist] modo horizontal não persistiu.")
		return 1
	SettingsManager.set_control_type(SettingsManager.CONTROL_ARC, TEST_PATH)
	SettingsManager.reset_cache()
	if SettingsManager.get_control_type(TEST_PATH) != SettingsManager.CONTROL_ARC:
		printerr("  [persist] modo arco não persistiu.")
		return 1
	return 0
