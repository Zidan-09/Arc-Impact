class_name BallShard
extends Shard

## Fragmento do disparo (assets/sprite/ball/ball_shard_*.png). Comportamento
## idêntico aos shards de obstáculo — tudo herdado de Shard: camadas 8/9 de
## isolamento Bullet↔Shards, massa 0.2, PhysicsMaterial (friction 0.4 /
## bounce 0.3), lifetime 3s e grupo "shards" (transitório, limpo na troca
## de fase). As cenas autoram o Sprite2D na escala base 0.375 (a mesma do
## bullet.tscn); o encaixe na escala REAL da bala (0.375 × fator do canhão)
## é feito por Bullet._fit_ball_shard no spawn — os PNGs têm o mesmo canvas
## 500x500 do ball.png, então cada fragmento nasce 1:1 no lugar que ocupava
## na bola. Ver Bullet.del_bullet(shatter).
