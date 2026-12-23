class_name SpikeObstacle
extends Obstacle

## Espinho: obstáculo indestrutível e letal SÓ na região pontiaguda.
## A placa de base (faixa inferior do sprite) não colide — o requisito é
## "a bala morre apenas ao tocar as pontas", então a colisão é feita por
## 5 `CollisionPolygon2D` triangulares (uma por ponta) em vez do
## retângulo do sprite. O espinho não leva dano, não é destruído e não
## emite `notify_destroyed`.
##
## A raiz é `StaticBody2D` SEM shape: o CCD da bala
## (`Bullet._sweep_against_solids` → `_probe_solids`) só enxerga sólidos
## com retângulo, então o espinho NUNCA ricocheteia nem entra no
## `ricochet_confirmed`/pontuação. A detecção acontece pelas duas vias
## já existentes do `Bullet`, ambas deduplicadas por `_notified_ids`:
##   1. raio de `_swept_check` (`collide_with_areas = true`) →
##      `_route_hit` → ramo `Area2D` → `hit()` do pai (o raio varre o
##      segmento INTEIRO do tick, então não há tunelamento em nenhuma
##      velocidade);
##   2. `HitBox.body_entered` → `Bullet.route_external_hit(self, ...)`
##      (mesmo caminho do vidro) para contatos rasantes em que o centro
##      da bala não cruza o triângulo mas o círculo sim.
##
## `hit()` some com a bala na hora (sem animação, sem await): o texto e o
## SFX de impacto já nasceram no roteador (`_spawn_impact_feedback`)
## ANTES de `hit()`, como em todos os obstáculos.


func _ready() -> void:
	super._ready()
	($HitBox as Area2D).body_entered.connect(_on_hit_box_body_entered)


func _on_hit_box_body_entered(body: Node2D) -> void:
	if body is Shard:
		return
	if body is Bullet:
		# Caminho próprio do espinho (sinal do HitBox): em contatos
		# rasantes ele pode vencer a corrida do raio preditivo da bala.
		# Rotear pela bala compartilha o MESMO dedup do roteador único —
		# 1 hit() por bala por espinho, seja qual caminho vencer.
		(body as Bullet).route_external_hit(self, body.global_position)


func hit(bullet: RigidBody2D, _impact_position: Vector2 = Vector2.INF) -> void:
	if bullet is Shard:
		return
	if not is_instance_valid(bullet):
		return
	# Os roteadores já deduplicam por instância antes de chegar aqui; a
	# guarda `is_broken` blinda o caso em que OUTRO caminho do mesmo tick
	# já destruiu a bala (ex.: raio + body_entered no mesmo passo).
	if bullet is Bullet and (bullet as Bullet).is_broken:
		return
	# Destrói na hora: sem animação, sem notify_destroyed (o espinho
	# sobrevive) e sem reaplicar velocidade — o projétil some.
	(bullet as Bullet).del_bullet(true, _impact_position)
