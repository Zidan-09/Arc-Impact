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

## Espinho (spine.png): centro do conteúdo dentro do canvas 1024², medido
## em tests/probes/_probe_spike_fit.gd (bbox do alpha x 204..819,
## y 250..819 => centro 511.5/534.5; o jogo usa Sprite2D.position
## (0,-23) sobre o centro do sprite (512,512) => -512/-535). Replicamos
## aqui a MESMA transformação para a prévia bater com o jogo.
const SPIKE_CONTENT_CENTER := Vector2(512, 535)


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
			if tex != null and GridState.is_spike(v):
				# Espinho: o conteúdo preenche a célula EXATAMENTE como no
				# jogo (cell_scale_for do bbox 616x570 + centro do conteúdo)
				# e gira na orientação da célula — o que se vê aqui é o que
				# se joga. draw_set_transform = T * R * S (mesma ordem do
				# Sprite2D rotacionado do jogo).
				var spike_scale := GridState.cell_scale_for(
					MaterialRules.base_size(ObstacleDefinition.KIND_SPIKE))
				draw_set_transform(
					r.get_center(),
					deg_to_rad(GridState.spike_rotation(v)),
					spike_scale
				)
				draw_texture(tex, -SPIKE_CONTENT_CENTER, Color(1, 1, 1, 1))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			elif tex != null:
				# Sprite real do elemento, preservando proporção: cabe
				# na célula sem deformar (mesma regra da paleta).
				var tsize := tex.get_size()
				if tsize.x > 0.0 and tsize.y > 0.0:
					var s := minf(r.size.x / tsize.x, r.size.y / tsize.y)
					draw_set_transform(r.get_center(), 0.0, Vector2(s, s))
					draw_texture(tex, -tsize * 0.5, Color(1, 1, 1, 1))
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
			draw_rect(r, Color(1, 1, 1, 0.07), false, 1.0)
	if hover_cell.x >= 0 and grid.in_bounds(hover_cell.x, hover_cell.y):
		var hr := Rect2(Vector2(hover_cell.x, hover_cell.y) * cs, Vector2(cs, cs))
		draw_rect(hr, Color(0.13, 0.83, 0.93, 0.9), false, 3.0)
