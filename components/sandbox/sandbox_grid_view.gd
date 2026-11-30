class_name SandboxGridView extends Node2D
## Desenha a grade lógica do editor Sandbox (PLAN §5.2/§6).
## Só visualização: sem física, sem StaticBody — `draw_rect` por célula
## + destaque da célula sob o cursor. Posição do nó = origin da grade.

var grid: GridState = null
var hover_cell: Vector2i = Vector2i(-1, -1)

const COLS := {
	0: Color(0.05, 0.05, 0.10, 0.35),
	1: Color(0.45, 0.35, 0.25, 0.95),
	2: Color(0.13, 0.83, 0.93, 0.95),
	3: Color(0.85, 0.27, 0.94, 0.95),
	4: Color(0.66, 0.33, 0.97, 0.85),
	5: Color(0.96, 0.62, 0.04, 0.85),
	6: Color(0.55, 0.65, 0.75, 0.85),
	7: Color(0.30, 0.80, 0.55, 0.85),
}


func set_grid(g: GridState) -> void:
	grid = g
	if grid != null:
		position = GridState.origin_for(grid.cols, grid.rows)
	queue_redraw()


func set_hover(cell: Vector2i) -> void:
	if cell != hover_cell:
		hover_cell = cell
		queue_redraw()


func _draw() -> void:
	if grid == null:
		return
	var cs := GridState.CELL_SIZE
	for row in grid.rows:
		for col in grid.cols:
			var v := grid.get_cell(col, row)
			var r := Rect2(Vector2(col, row) * cs, Vector2(cs, cs))
			var tex: Texture2D = SandboxToolButton.texture_for(v)
			if tex != null:
				# Sprite real do elemento, preservando proporção: cabe
				# na célula sem deformar (mesma regra da paleta).
				var tsize := tex.get_size()
				if tsize.x > 0.0 and tsize.y > 0.0:
					var s := minf(r.size.x / tsize.x, r.size.y / tsize.y)
					var dsize := tsize * s
					draw_set_transform(r.get_center(), 0.0, Vector2.ONE)
					draw_texture(tex, -dsize * 0.5, Color(1, 1, 1, 1))
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				else:
					var c: Color = COLS.get(v, COLS[0])
					draw_rect(r, c, true)
			else:
				var c2: Color = COLS.get(v, COLS[0])
				if v == GridState.Cell.EMPTY:
					draw_rect(r, c2, true)
				else:
					draw_rect(r, c2, true)
					draw_rect(r, Color(0, 0, 0, 0.55), false, 2.0)
			# glyph simples (sem asset): letra no centro
			var glyph := _glyph(v)
			if not glyph.is_empty():
				draw_string(ThemeDB.fallback_font, r.get_center() + Vector2(-6, 6), glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, 20, Color(0, 0, 0, 0.85))
			draw_rect(r, Color(1, 1, 1, 0.07), false, 1.0)
	if hover_cell.x >= 0 and grid.in_bounds(hover_cell.x, hover_cell.y):
		var hr := Rect2(Vector2(hover_cell.x, hover_cell.y) * cs, Vector2(cs, cs))
		draw_rect(hr, Color(0.13, 0.83, 0.93, 0.9), false, 3.0)


func _glyph(v: int) -> String:
	match v:
		GridState.Cell.CANNON:
			return "C"
		GridState.Cell.TARGET:
			return "T"
		GridState.Cell.FLOOR:
			return ""
		GridState.Cell.GLASS:
			return "g"
		GridState.Cell.STONE:
			return "s"
		GridState.Cell.METAL:
			return "m"
		GridState.Cell.STRUCTURE:
			return "+"
	return ""
