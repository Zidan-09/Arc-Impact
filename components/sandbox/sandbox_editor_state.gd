class_name SandboxEditorState extends RefCounted
## Estado de sessão do editor Sandbox (mesmo padrão dos statics da Game):
## qual fase está em edição e para onde voltar. Sem autoload, sem disco.

static var editing_id: String = ""
static var return_scene: String = "res://screens/custom_levels.tscn"
## Rascunho em edição (cells/nome/ammo): o editor restaura isso ao voltar
## do teste, mesmo sem autosave. Só existe em memória da sessão (o
## autosave do editor grava no store, que é a fonte persistente).
static var draft_cells: PackedInt32Array = PackedInt32Array()
static var draft_name := ""
static var draft_ammo := 3


static func set_draft(p_cells: PackedInt32Array, p_name: String, p_ammo: int) -> void:
	draft_cells = p_cells.duplicate()
	draft_name = p_name
	draft_ammo = p_ammo


static func clear_draft() -> void:
	draft_cells = PackedInt32Array()
	draft_name = ""
	draft_ammo = 3


## true se há rascunho para o id em edição (após teste, sem autosave).
static func has_draft(p_id: String = "") -> bool:
	return not draft_cells.is_empty() and (p_id.is_empty() or editing_id == p_id)
