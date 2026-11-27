class_name Barrier
extends StaticBody2D
## Barreira lateral do mundo (componente próprio, Etapa Barrier).
##
## Papel: impedir que o disparo ultrapasse os limites laterais da fase,
## devolvendo-o para o jogo em ricochete pleno. É a substituta das
## antigas paredes invisíveis com "física de metal": o comportamento
## físico é EQUIVALENTE ao do `MetalObstacle` (PhysicsMaterial com
## friction 0.0 / bounce 1.0 => reflexão total, sem perda de energia),
## mas a implementação é INDEPENDENTE — não estende `Obstacle` nem
## `MetalObstacle`, não reutiliza cena/script deles e não possui nenhum
## sistema de vida, dano ou destruição.
##
## Sem animação por construção: como não herda de `Obstacle`, não existe
## `hit_scale`/`hit_duration`, `play_hit_animation()` nem pulso visual.
## `hit()` é um no-op intencional (só existe para o roteador da bala
## [`Bullet._route_hit`] reconhecer o impacto como `metal` e emitir o
## feedback correto); o ricochete em si é resolvido pelo motor + CCD da
## bala, igual ao metal. Indestrutível: nunca sofre `queue_free`, nunca
## altera velocidade da bala por código e nunca esconde o sprite.
##
## Peça de TORRE (mesmo tamanho do `Floor`): cada `Barrier` ocupa
## exatamente UMA célula da grade (`GridState.CELL_SIZE` x
## `GridState.CELL_SIZE` em mundo, igual ao tile do `Floor`). O
## `LevelBuilder` empilha N peças verticalmente para formar cada lateral
## — uma pilha/torre subindo do topo do céu até a base — em vez de uma
## única parede esticada. A escala de instanciação é
## `GridState.cell_scale_for(BASE_SIZE)`, a mesma conta do `Floor`, então
## as duas peças têm o mesmo tamanho em mundo em qualquer resolução.
##
## Visual: `assets/sprite/barrier/barrier.jpg` (1024x1024), renderizado
## pelo `Sprite2D` da cena `barrier.tscn`. O colisor (`HitBox`,
## RectangleShape2D 1024x1024 com sobreposição 1.01, mesmo padrão das
## cenas metal/stone/floor) casa exatamente com a arte em escala 1.0.

## Tamanho base da arte/colisor em px, escala 1.0. Medido de
## `assets/sprite/barrier/barrier.jpg` (1024x1024, quadrado perfeito).
## O `LevelBuilder` instancia com `GridState.cell_scale_for(BASE_SIZE)`,
## então cada peça preenche exatamente UMA célula — o mesmo tamanho em
## mundo que um tile do `Floor`.
const BASE_SIZE := Vector2(1024, 1024)


func _ready() -> void:
	var mat := PhysicsMaterial.new()
	mat.friction = 0.0
	mat.bounce = 1.0
	physics_material_override = mat


## Roteador da bala chama `hit()` em todo sólido com o método (ver
## `Bullet._route_hit`). Aqui é no-op de propósito: sem animação de
## inflar, sem dano, sem destruição — só registra o impacto para o
## feedback (o `_impact_material` da bala mapeia `Barrier` => `metal`).
## O rebote físico já foi aplicado pelo motor/CCD antes/depois da chamada.
func hit(_bullet: RigidBody2D, _impact_position: Vector2 = Vector2.INF) -> void:
	pass
