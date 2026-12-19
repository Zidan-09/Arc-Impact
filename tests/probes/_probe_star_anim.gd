extends SceneTree
## Probe temporário: animação de estrelas do popup de vitória.
##
## Cobre o que o game_popup_test não vê: 3 estrelas vazias na abertura,
## preenchimento uma a uma a 1 s por estrela com o som correto de cada
## uma (first/second/last), estrelas não conquistadas que nunca preenchem
## e o corte da animação quando o popup é ocultado no meio.
##
## Roda headless, sem framework:
##   godot --headless --path . -s res://tests/probes/_probe_star_anim.gd
## Saída: "PROBE_STAR_ANIM: PASS" (exit 0) ou FAIL com detalhes (exit 1).

const POPUP_SCENE := preload("res://components/ui/game-popup/GamePopup.tscn")
const ScoreResultScript := preload("res://components/systems/score/score_result.gd")
const FULLY := preload("res://assets/sprite/star/fully_star.png")
const EMPTY := preload("res://assets/sprite/star/empty_star.png")
const FIRST := preload("res://assets/audio/star/first_star.ogg")
const SECOND := preload("res://assets/audio/star/second_star.ogg")
const LAST := preload("res://assets/audio/star/last_star.ogg")

## Folga máxima de cada espera (s) além do intervalo nominal da
## animação (STAR_INTERVAL = 0,6 s).
const SLACK := 1.5
## Passo de sondagem (s) das esperas condicionais.
const POLL := 0.05

var failures := 0


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var popup := POPUP_SCENE.instantiate()
	root.add_child(popup)
	await process_frame

	# 0) Estrutura do VBox: bloco das estrelas (com o total logo abaixo)
	#    antes dos botões, botões no rodapé e sem a decomposição de pontos.
	var vbox = popup.get_node("Panel/Margin/VBox")
	var order := []
	for child in vbox.get_children():
		order.append(String(child.name))
	_check(not vbox.has_node("Breakdown"), "Breakdown (Ricochetes/Obstáculos/Munição) removido")
	_check(order.has("StarBlock") and order.find("StarBlock") < order.find("ButtonsContainer"), "estrelas antes dos botões")
	var block_order := []
	for child in vbox.get_node("StarBlock").get_children():
		block_order.append(String(child.name))
	_check(block_order == ["Stars", "ScoreTotal"], "total de pontos logo abaixo das estrelas")
	_check(order.find("ButtonsContainer") == vbox.get_child_count() - 1, "botões no fim do VBox")

	# 1) Vitória com 3 estrelas: fileira visível, tudo vazio, sem som.
	var result3 = ScoreResultScript.new()
	result3.stars = 3
	result3.total_score = 900
	result3.ammo_left = 2
	popup.show_result(result3, {})
	await process_frame
	_check(popup.star_row.visible, "fileira visível na vitória")
	_check(popup.score_total_label.visible, "total brilhante visível na vitória")
	_check(popup.score_total_label.text == "900", "total mostra a pontuação (900)")
	_check(not popup.score_container.visible, "'Pontos:' do topo oculto na vitória")
	for i in 3:
		_check(popup.star_icons[i].texture == EMPTY, "estrela %d vazia na abertura" % (i + 1))
	_check(not popup.star_sfx.playing, "nenhum som na abertura")

	# 2) Uma por segundo, cada uma com o próprio som.
	if await _wait_cond(func(): return popup.star_icons[0].texture == FULLY, 1.0 + SLACK):
		_check(popup.star_icons[1].texture == EMPTY, "estrela 2 ainda vazia na 1ª")
		_check(popup.star_sfx.stream == FIRST, "1ª estrela toca first_star")
		_check(popup.star_sfx.playing, "som da 1ª estrela ativo")
	else:
		_check(false, "estrela 1 não preencheu no intervalo")
	if await _wait_cond(func(): return popup.star_icons[1].texture == FULLY, 1.0 + SLACK):
		_check(popup.star_icons[2].texture == EMPTY, "estrela 3 ainda vazia na 2ª")
		_check(popup.star_sfx.stream == SECOND, "2ª estrela toca second_star")
		_check(popup.star_sfx.playing, "som da 2ª estrela ativo")
	else:
		_check(false, "estrela 2 não preencheu no intervalo")
	if await _wait_cond(func(): return popup.star_icons[2].texture == FULLY, 1.0 + SLACK):
		_check(popup.star_sfx.stream == LAST, "3ª estrela toca last_star")
		_check(popup.star_sfx.playing, "som da 3ª estrela ativo")
	else:
		_check(false, "estrela 3 não preencheu no intervalo")

	# 3) Só 1 estrela: a conquistada preenche, as outras nunca.
	var result1 = ScoreResultScript.new()
	result1.stars = 1
	result1.total_score = 300
	popup.show_result(result1, {})
	await process_frame
	_check(popup.star_icons[0].texture == EMPTY, "reabertura zera para vazio")
	if await _wait_cond(func(): return popup.star_icons[0].texture == FULLY, 1.0 + SLACK):
		_check(popup.star_sfx.stream == FIRST, "1 estrela usa first_star")
	else:
		_check(false, "estrela única não preencheu no intervalo")
	await _wait_seconds(2.0)
	_check(popup.star_icons[1].texture == EMPTY, "estrela 2 permanece vazia (não conquistada)")
	_check(popup.star_icons[2].texture == EMPTY, "estrela 3 permanece vazia (não conquistada)")
	_check(not popup.star_sfx.playing, "som encerrou após a última estrela")

	# 4) Popup ocultado no meio da animação: nada preenche nem toca.
	popup.show_result(result3, {})
	await process_frame
	popup.visible = false
	await _wait_seconds(1.0 + SLACK)
	_check(popup.star_icons[0].texture == EMPTY, "ocultar corta o preenchimento")
	_check(not popup.star_sfx.playing, "ocultar corta o som")

	# 5) Derrota (sem estrelas): o "Pontos:" volta para o topo e o total
	#    brilhante some — nenhuma das duas telas mostra os dois.
	var result_defeat = ScoreResultScript.new()
	result_defeat.stars = -1
	result_defeat.total_score = 120
	popup.show_defeat_result(result_defeat)
	await process_frame
	_check(popup.score_container.visible, "derrota mantém 'Pontos:' no topo")
	_check(not popup.score_total_label.visible, "derrota sem total brilhante")
	_check(not popup.star_row.visible, "derrota sem fileira de estrelas")

	if failures == 0:
		print("PROBE_STAR_ANIM: PASS")
	else:
		printerr("PROBE_STAR_ANIM: FAIL (%d checagens falharam)" % failures)
	quit(failures)


## Espera a condição ser verdadeira por até `max_seconds` (sondagem
## finita — mais robusta que um await único contra o relógio do tween).
func _wait_cond(cond: Callable, max_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < max_seconds:
		if bool(cond.call()):
			return true
		await create_timer(POLL).timeout
		elapsed += POLL
	return bool(cond.call())


func _wait_seconds(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(cond: bool, label: String) -> void:
	if not cond:
		printerr("  [check] %s" % label)
		failures += 1
