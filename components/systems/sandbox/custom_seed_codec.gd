class_name CustomSeedCodec extends RefCounted
## Seed textual autossuficiente do Sandbox (PLAN §7): `ARC1.<b64url>.<crc>`.
## RLE das células + base64url sem pad + XOR-checksum hex. Totalmente
## offline, sem dependência de rede. `decode` valida tudo e devolve
## {ok, level, error} — nunca crash, nunca salva nada sozinho.

const PREFIX := "ARC1"
const MAX_SEED_LEN := 2048
const ERR_FORMAT := "seed inválida (formato esperado ARC1.…)"
const ERR_VERSION := "versão não suportada nesta versão do jogo"
const ERR_CHECKSUM := "checksum falhou (seed alterada ou cortada)"
const ERR_PAYLOAD := "seed corrompida (conteúdo inválido)"
const ERR_SIZE := "seed grande demais (>2048 caracteres)"


static func encode(lv: CustomLevel) -> String:
	var bytes := PackedByteArray()
	bytes.append(CustomLevel.FORMAT_VERSION)
	var dims := _dims_base(lv)
	bytes.append(dims.x)
	bytes.append(dims.y)
	bytes.append(clampi(lv.ammo, CustomLevel.MIN_AMMO, CustomLevel.MAX_AMMO))
	var runs := _runs_of(lv.cells)
	bytes.append(runs.size() & 0xFF)
	bytes.append((runs.size() >> 8) & 0xFF)
	for run in runs:
		bytes.append(int(run[0]) & 0xFF)
		bytes.append(int(run[1]) & 0xFF)
	var b64 := _to_b64url(bytes)
	var crc := _checksum(bytes)
	return "%s.%s.%02X" % [PREFIX, b64, crc]


static func decode(seed: String) -> Dictionary:
	var s := seed.strip_edges()
	if s.length() > MAX_SEED_LEN:
		return {"ok": false, "level": null, "error": ERR_SIZE}
	var parts := s.split(".")
	if parts.size() != 3 or parts[0] != PREFIX or parts[1].is_empty() or parts[2].is_empty():
		return {"ok": false, "level": null, "error": ERR_FORMAT}
	var payload := _from_b64url(parts[1])
	if payload.is_empty():
		return {"ok": false, "level": null, "error": ERR_PAYLOAD}
	var want := _parse_hex_byte(parts[2])
	if want < 0:
		return {"ok": false, "level": null, "error": ERR_FORMAT}
	if _checksum(payload) != want:
		return {"ok": false, "level": null, "error": ERR_CHECKSUM}
	if payload.size() < 6:
		return {"ok": false, "level": null, "error": ERR_PAYLOAD}
	if int(payload[0]) != CustomLevel.FORMAT_VERSION:
		return {"ok": false, "level": null, "error": ERR_VERSION}
	var cols_base := int(payload[1])
	var rows_base := int(payload[2])
	if cols_base <= 0 or rows_base <= 0 or cols_base > 64 or rows_base > 64:
		return {"ok": false, "level": null, "error": ERR_PAYLOAD}
	var ammo := int(payload[3])
	if ammo < CustomLevel.MIN_AMMO or ammo > CustomLevel.MAX_AMMO:
		return {"ok": false, "level": null, "error": ERR_PAYLOAD}
	var run_count := int(payload[4]) | (int(payload[5]) << 8)
	if payload.size() != 6 + run_count * 2:
		return {"ok": false, "level": null, "error": ERR_PAYLOAD}
	var cols := cols_base * GridState.RESOLUTION
	var rows := rows_base * GridState.RESOLUTION
	var want_cells := cols * rows
	if want_cells <= 0 or want_cells > 4096:
		return {"ok": false, "level": null, "error": ERR_PAYLOAD}
	var cells := PackedInt32Array()
	cells.resize(want_cells)
	var pos := 0
	for i in run_count:
		var cell := int(payload[6 + i * 2])
		var length := int(payload[6 + i * 2 + 1])
		if cell < GridState.Cell.EMPTY or cell > GridState.Cell.SPIKE_LEFT:
			return {"ok": false, "level": null, "error": ERR_PAYLOAD}
		if length <= 0:
			return {"ok": false, "level": null, "error": ERR_PAYLOAD}
		for _k in length:
			if pos >= want_cells:
				return {"ok": false, "level": null, "error": ERR_PAYLOAD}
			cells[pos] = cell
			pos += 1
	if pos != want_cells:
		return {"ok": false, "level": null, "error": ERR_PAYLOAD}
	var lv := CustomLevel.new()
	var dims := CustomLevel.default_dims()
	lv.cols = cols
	lv.rows = rows
	lv.ammo = ammo
	lv.cells = cells
	lv.id = CustomLevel.make_id()
	lv.name = "Importada"
	var now := int(Time.get_unix_time_from_system())
	lv.created_at = now
	lv.updated_at = now
	lv.format_version = CustomLevel.FORMAT_VERSION
	lv.seed_cache = s
	# Grade canônica do MVP pode diferir do payload (fases antigas ou
	# RESOLUTION futura): não rejeita, mas sinaliza para a UI ajustar.
	if cols != dims.x or rows != dims.y:
		return {"ok": true, "level": lv, "error": "", "note": "dims"}
	return {"ok": true, "level": lv, "error": ""}


## Procura uma seed `ARC1.<b64url>.<hex2>` dentro de texto colado (mensagem de
## desafio completa, com quebras de linha e frases em volta). Devolve "" quando
## não encontra. Não substitui `decode`: só localiza o candidato — a validação
## de checksum/formato continua sendo dele.
static func extract_seed(text: String) -> String:
	var re := RegEx.new()
	if re.compile("ARC1\\.[A-Za-z0-9_-]+\\.[0-9A-Fa-f]{2}") != OK:
		return ""
	var m := re.search(text)
	if m == null:
		return ""
	return m.get_string()


static func _dims_base(lv: CustomLevel) -> Vector2i:
	# Dims em células-base (imune a mudança futura de RESOLUTION).
	return Vector2i(maxi(1, lv.cols / GridState.RESOLUTION), maxi(1, lv.rows / GridState.RESOLUTION))


static func _runs_of(cells: PackedInt32Array) -> Array:
	var runs: Array = []
	if cells.is_empty():
		return runs
	var cur := int(cells[0])
	var length := 1
	for i in range(1, cells.size()):
		var v := int(cells[i])
		if v == cur and length < 255:
			length += 1
		else:
			runs.append([cur, length])
			cur = v
			length = 1
	runs.append([cur, length])
	return runs


static func _checksum(bytes: PackedByteArray) -> int:
	var acc := 0
	for b in bytes:
		acc = (acc ^ int(b)) & 0xFF
	return acc


## base64url manual (sem dependência): raw_to_base64 + tradução.
static func _to_b64url(bytes: PackedByteArray) -> String:
	var b64: String = Marshalls.raw_to_base64(bytes)
	b64 = b64.replace("+", "-").replace("/", "_")
	while b64.ends_with("="):
		b64 = b64.left(b64.length() - 1)
	return b64


static func _from_b64url(s: String) -> PackedByteArray:
	var t := s.strip_edges()
	if t.is_empty():
		return PackedByteArray()
	for ch in t:
		var ok := (ch >= "A" and ch <= "Z") or (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_"
		if not ok:
			return PackedByteArray()
	var b64 := t.replace("-", "+").replace("_", "/")
	while b64.length() % 4 != 0:
		b64 += "="
	var raw := Marshalls.base64_to_raw(b64)
	# Round-trip de guarda: rejeita strings que decodificam mas não
	# recodificam igual (lixo com padding/case inválido).
	if raw.is_empty() or _to_b64url(raw) != t:
		return PackedByteArray()
	return raw


static func _parse_hex_byte(s: String) -> int:
	var t := s.strip_edges()
	if t.length() != 2:
		return -1
	var digits := "0123456789ABCDEF"
	t = t.to_upper()
	var hi := digits.find(t[0])
	var lo := digits.find(t[1])
	if hi < 0 or lo < 0:
		return -1
	return hi * 16 + lo
