extends SceneTree
## Teste do fluxo de compartilhamento de seed (SeedSharer + CustomSeedCodec).
## Valida a mensagem de desafio, a extração da seed em texto colado, o
## round-trip de reprodução da fase e o comportamento do share() sem plugin
## (caminho desktop/headless). Não depende de Android nem de clipboard real.
## Roda headless, sem framework:
##   godot --headless --path . -s res://components/systems/share/tests/seed_share_test.gd
## Saída: "SEED_SHARE_TEST: PASS" (exit 0) ou FAIL com detalhes (exit 1).

const CHALLENGE := "Estou te desafiando a passar de um nível que eu fiz, acha que consegue?"
const CTA := "COPIE ESTA SEED PARA JOGAR:"


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var failures := 0
	failures += _check_message_format()
	failures += _check_extraction()
	failures += _check_roundtrip_reproduces_level()
	failures += _check_invalid_seed_rejected()
	failures += _check_share_never_opens_popup_path()
	if failures == 0:
		print("SEED_SHARE_TEST: PASS")
	else:
		printerr("SEED_SHARE_TEST: FAIL (%d checagens falharam)" % failures)
	quit(failures)


func _make_level() -> CustomLevel:
	var lv := CustomLevel.create_named("Fase de teste", 3)
	# Preenche uma grade não trivial (blocos de vidro/pedra) para o RLE ter
	# variação real — o round-trip precisa exercitar a codificação.
	for i in lv.cells.size():
		match i % 7:
			0:
				lv.cells[i] = GridState.Cell.GLASS
			1:
				lv.cells[i] = GridState.Cell.STONE
			2:
				lv.cells[i] = GridState.Cell.FLOOR
			_:
				lv.cells[i] = GridState.Cell.EMPTY
	return lv


func _check_message_format() -> int:
	var fails := 0
	var seed := CustomSeedCodec.encode(_make_level())
	var msg := SeedSharer.build_message(seed)
	if not msg.begins_with(CHALLENGE):
		printerr("  [msg] frase de abertura ausente: %s" % msg.substr(0, 60))
		fails += 1
	if not msg.contains("\n\n%s\n" % CTA):
		printerr("  [msg] CTA não está em linha própria após linha em branco")
		fails += 1
	# A seed é a ÚLTIMA linha e vem sozinha, sem aspas/blocos/marcadores.
	var lines := msg.split("\n")
	if lines[lines.size() - 1] != seed:
		printerr("  [msg] seed não está isolada na última linha")
		fails += 1
	if lines.size() < 4:
		printerr("  [msg] estrutura esperada de 4 linhas, veio %d" % lines.size())
		fails += 1
	for deco in ["\"", "'", "`", "[", "]", "(", ")"]:
		if lines[lines.size() - 1].contains(deco):
			printerr("  [msg] caracter desnecessário na linha da seed: %s" % deco)
			fails += 1
	return fails


func _check_extraction() -> int:
	var fails := 0
	var seed := CustomSeedCodec.encode(_make_level())
	var msg := SeedSharer.build_message(seed)
	if CustomSeedCodec.extract_seed(msg) != seed:
		printerr("  [extract] não recuperou a seed da mensagem de desafio")
		fails += 1
	if CustomSeedCodec.extract_seed(seed) != seed:
		printerr("  [extract] não recuperou a seed pura")
		fails += 1
	if CustomSeedCodec.extract_seed(msg + "\n") != seed:
		printerr("  [extract] falhou com newline final")
		fails += 1
	if CustomSeedCodec.extract_seed("nada aqui") != "":
		printerr("  [extract] devolveu seed onde não existe")
		fails += 1
	# Mensagem com duas seeds: pega a primeira (a linha isolada importa).
	if CustomSeedCodec.extract_seed(msg + "\noutra " + seed) != seed:
		printerr("  [extract] falhou em texto com duas seeds")
		fails += 1
	return fails


func _check_roundtrip_reproduces_level() -> int:
	var fails := 0
	var lv := _make_level()
	var seed := CustomSeedCodec.encode(lv)
	# Fluxo do receptor: colou a mensagem inteira → extract → decode.
	var res: Dictionary = CustomSeedCodec.decode(CustomSeedCodec.extract_seed(SeedSharer.build_message(seed)))
	if not bool(res.get("ok", false)):
		printerr("  [roundtrip] decode falhou: %s" % str(res.get("error")))
		return 1
	var back: CustomLevel = res["level"]
	if back.cols != lv.cols or back.rows != lv.rows or back.ammo != lv.ammo:
		printerr("  [roundtrip] dims/munição divergentes")
		fails += 1
	if back.cells != lv.cells:
		printerr("  [roundtrip] grade divergente — fase não seria idêntica")
		fails += 1
	# A seed extraída é byte a byte a original (mesma fase, mesmo código).
	if String(res["level"].seed_cache) != seed:
		printerr("  [roundtrip] seed_cache divergente")
		fails += 1
	return fails


func _check_invalid_seed_rejected() -> int:
	var fails := 0
	var seed := CustomSeedCodec.encode(_make_level())
	# Corrompe o último byte do checksum (continua "bem formatado").
	var bad := seed.substr(0, seed.length() - 2)
	var last := seed[seed.length() - 1]
	bad += ("0" if last != "0" else "1")
	var res: Dictionary = CustomSeedCodec.decode(CustomSeedCodec.extract_seed(SeedSharer.build_message(bad)))
	if bool(res.get("ok", false)):
		printerr("  [invalid] seed corrompida foi aceita")
		fails += 1
	# Texto sem nenhuma seed: extract devolve "" e decode reporta formato.
	if not CustomSeedCodec.extract_seed("só frases, sem código").is_empty():
		printerr("  [invalid] extract achou seed em texto puro")
		fails += 1
	var res2: Dictionary = CustomSeedCodec.decode(CustomSeedCodec.extract_seed("só frases, sem código"))
	if bool(res2.get("ok", false)):
		printerr("  [invalid] texto sem seed foi aceito")
		fails += 1
	return fails


func _check_share_never_opens_popup_path() -> int:
	var fails := 0
	# Headless/desktop não têm o singleton ArcShare: o retorno deve ser
	# CLIPBOARD_ONLY (se houver clipboard) ou FAILED — nunca exceção.
	var seed := CustomSeedCodec.encode(_make_level())
	var result := SeedSharer.share(seed)
	if result == SeedSharer.Result.SHARED:
		printerr("  [share] devolveu SHARED sem o plugin ArcShare carregado")
		fails += 1
	if result == SeedSharer.Result.CLIPBOARD_ONLY and not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		printerr("  [share] devolveu CLIPBOARD_ONLY sem recurso de clipboard")
		fails += 1
	if result == SeedSharer.Result.FAILED and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		# Round-trip de clipboard falhou onde o recurso existe: investigar.
		printerr("  [share] clipboard reportado como disponível mas cópia falhou")
		fails += 1
	for r in [SeedSharer.Result.FAILED, SeedSharer.Result.CLIPBOARD_ONLY, SeedSharer.Result.SHARED]:
		if SeedSharer.hint_for(r).is_empty():
			printerr("  [share] hint vazio para o resultado %d" % r)
			fails += 1
	return fails
