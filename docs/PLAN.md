# PLAN — Modo Sandbox (Criação de Fases Personalizadas)

> **Natureza deste documento:** planejamento técnico APENAS. Nenhuma funcionalidade foi implementada.
> Única alteração permitida nesta tarefa: criação deste arquivo `docs/PLAN.md`.

---

## 1. Visão geral

O modo Sandbox permite que o jogador crie fases personalizadas usando a mesma grade lógica, os mesmos elementos e a mesma física das fases procedurais, teste a fase na tela Game sem contaminar a progressão da campanha, salve localmente (offline) e compartilhe via **seed autossuficiente** (texto copiável, sem servidor).

Princípios inegociáveis:

1. **Preservar o procedural:** nenhuma mudança em distribuição, dificuldade, posicionamento ou balanceamento das fases existentes.
2. **Reutilizar antes de duplicar:** composição (`GridState`), execução (`LevelDefinition` + `LevelBuilder`), física (`Bullet`, `Cannon`, `Target`, `Obstacle/*`, `Barrier`, `Floor`), câmera, HUD e persistência atômica existentes.
3. **Separação Sandbox × campanha:** teste de fase personalizada nunca escreve em `user://save.json`, nunca avança `level_number`/`seed` e nunca aparece como progresso no mapa.
4. **Offline-first:** tudo em `user://*.json` + seed textual com `DisplayServer.clipboard_set/get`. Sem internet, sem dependência externa.
5. **Regra de assets:** se faltar sprite/ícone/som, a implementação **para e pede ao usuário** — sem placeholder silencioso, sem inventar asset.

---

## 2. Diagnóstico da arquitetura atual

Investigação feita por leitura direta do código (Godot 4.7, `project.godot`, `screens/*`, `components/*`, `docs/*`, `guide/*`, `assets/*`).

### 2.1. Geração procedural — porta de entrada e fluxo

| Item | Onde | O que faz |
|---|---|---|
| Porta de entrada do jogo | `screens/game.gd:124` `load_level(seed_value, new_level_number)` | Orquestra véu → gerar → montar → prewarm → revelar. Chama `FastLevelGenerator.generate(seed, level)` e depois `builder.build(level_node, def)`. |
| Fachada | `components/level/fast_level_generator.gd:18` `FastLevelGenerator.generate()` | Delega 100% para `GridLevelGenerator.generate()` e adapta o dicionário (`def, grid_ascii, archetype, candidates, ms, fallback_used, ultimate, log`). Mantém API para não tocar `game.gd`. |
| Gerador real | `components/level/grid/grid_level_generator.gd:31` `GridLevelGenerator.generate(seed, level_number, cfg)` | Fluxo intencional: seed → arquétipo → dimensões → grade → Floor → Cannon → Target → desafio → Structures → `sample_arcs` → `AmmoBalancer.ammo_for` → `validate` → `to_def`. Até `MAX_CANDIDATES=30` tentativas; fallback `_ultimate_grid()` (barreira de vidro mínima). RNG único com `hash("%d:%d:%d" % [seed, GENERATOR_VERSION, level])` — mesma `(seed, versão, fase)` ⇒ mesma fase. Só produz dados puros, nunca instancia Nodes. |
| Dificuldade | `components/level/difficulty_table.gd:18` `DifficultyTable.get_config()` + `_bands()` | Bandas 1–3 (só vidro, ammo patamar 4), 4–6, 7–10, 11–15 (metal + ricochete), 16–20/endgame. `cfg.ammo` é **patamar**, não munição final. |
| Munição final | `components/level/ammo_balancer.gd:60` `AmmoBalancer.ammo_for(grid, arcs, baseline)` | `clamp(baseline + complexity, 1, 4)` (RN-03). Complexidade = `(min_cost-1)` + `+1` se metal cruza a reta direta. Invariante: `ammo >= min_cost` quando solucionável. `MIN_AMMO=1`, `MAX_AMMO=4`. |
| Arquétipos | `grid_level_generator.gd:16-21` `ARCH_BREAK/RICOCHET/MAZE/VERTICAL/TOWER/MIXED` + `_pick_archetype()` | Peso por progressão (vidro cedo, metal/verticalidade tarde). Cada um tem builders `_build_break/_ricochet/_maze/_vertical/_tower/_mixed` + `_add_cap_structures` (vigas `STRUCTURE` no topo mais baixo) + `_add_ground_details`. |

### 2.2. Representação interna da fase

| Item | Onde | Formato |
|---|---|---|
| Grade lógica | `components/level/grid/grid_state.gd:12` `class_name GridState` | Matriz `cols × rows` (`PackedInt32Array`) com `enum Cell {EMPTY, FLOOR, CANNON, TARGET, GLASS, STONE, METAL, STRUCTURE}`. `RESOLUTION=2`, `BASE_CELL_SIZE=128`, `CELL_SIZE=64` (fonte única dimensional). `PLAY_W=1280`, `PLAY_H=720`. Helpers: `in_bounds/get_cell/set_cell/is_empty/find_first/count`, `is_obstacle()`, `origin_for()` (fase centralizada), `phase_bounds()`, `cell_scale_for(base_size)`, `to_cells(base)` (conversão base→atual), `world_pos(col,row)` / `cell_of(pos)` (inversos), `floor_height_at/floor_top_row_at`, `to_ascii()` (`.` `#` `C` `T` `g` `s` `m` `+`). Dimensões típicas: `to_cells(12-14) × to_cells(7-10)` ⇒ ex. 24–28 × 14–20 células atuais. |
| Definição executável | `components/level/level_definition.gd:1` `class_name LevelDefinition extends Resource` | Dados puros serializáveis: `seed, generator_version=3, level_number, ammo, cannon_position/scale, cannon_angle_min/max (-20/83), power_min/max (0.3/1.0), base_shot_speed=2000, play_bounds/world_bounds, target:TargetDefinition, obstacles:Array[ObstacleDefinition], floors:Array[FloorDefinition], structures:Array[StructureDefinition], composition_tags, solution?`. `to_dict()/from_dict()` com compat v1 (sem floors/structures/tags ⇒ chão plano legado). |
| Obstáculo | `components/level/obstacle_definition.gd` | `id ("obs_%02d"), kind (glass/metal/stone), position, rotation_degrees (só 0/90), scale, group, role (base/shaft/top/mirror), anchor (floor/obs_id), mechanic (breakable/wear/ricochet/frame)`. |
| Alvo | `components/level/target_definition.gd` | `position, size (legado 80×80; real via `MaterialRules.target_body_size()`), rotation_degrees (0 ou 90 por `(seed+level)%2`), role (&"high"/&"foot"), exception (bool)`. |
| Floor | `components/level/floor_definition.gd` | `position, scale`. Cada tile = 1 célula (`GridState.cell_scale_for(Vector2(500,500))`). |
| Structure | `components/level/structure_definition.gd` | `id ("struct_%02d"), position, rotation (0=coluna/90=viga), scale, role (beam/support), link_a/link_b`. V1 sem colisão (só visual). |
| Regras de material | `components/level/material_rules.gd` | Fonte única: `kinds()`, `scene_for(kind)` (preloads glass/stone/metal), `base_size()` (vidro 952×935, pedra 500×500, metal 547×547), `target_size()` (144×474), `target_scale()` (`0.2/RESOLUTION`), `target_body_size()`, `target_gravity_radius()` (305×scale.x), `floor_size()`/`structure_size()`, `_rules()` (vidro 1HP atravessa ×0.85; pedra 2HP; metal INF rebate ×1.0). |

Conversão lógica→dados: `GridLevelGenerator.to_def(grid, seed, level, ammo)` (`grid_level_generator.gd:630`) — monta `cannon_position` (`GridLevelValidator.cannon_world_pos + 30/RESOLUTION` px), `cannon_scale` (`Cannon.CANNON_SCALE/RESOLUTION`), floors, obstáculos (varredura linha-coluna, ids determinísticos, escala `cell_scale_for`), structures (links por vizinhança, rotação por `_is_horizontal_link`), target (posição + rotação determinística), tags `[archetype, &"grid"]`.

### 2.3. Posicionamento na grade (regras espaciais vigentes)

- **Floor** (`_build_floor`): cobre toda a última linha + 2–4 lombadas (1–3 larg × 1–2 alt em células-base, degrau ≤1), convertidas por `to_cells()`.
- **Cannon** (`_place_cannon`): sempre nas 4 primeiras células-base (`0..to_cells(4)-1`); altura sorteada (baixo/meia/alto; vertical ⇒ alto); Floor **sobe até ele** (coluna/plataforma largura 1–2 base); `set_cell(CANNON)`.
- **Target** (`_place_target`): lado direito (`max(to_cells(5), cols-to_cells(4))..cols-1`), qualquer altura (vertical ⇒ baixo); distância Manhattan ≥ `to_cells(5)`; fallback varredura determinística.
- **Obstáculos**: só via `_put_ob` (célula vazia), `_stack` (empilha do Floor), `_silhouette` (alturas por coluna), `_arm` (braço conectado). Nunca flutuam — validador exige BFS conectado ao Floor.
- **Validação espacial** (`grid_validator.gd`): `CANNON_SIDE` (fora das 4 base da esquerda), `CANNON_FLOATING` (sem Floor embaixo / na última linha), `MUZZLE_BLOCKED` (2 células à frente do canhão ocupadas), `TARGET_ON_FLOOR`, `TARGET_TOO_CLOSE` (<5 base Manhattan), `OBSTACLE_FLOATING` / `STRUCTURE_ISOLATED` (BFS `_connected_to_floor`), `FLOOR_GAP`/`FLOOR_FLAT`, `TRIVIAL`, `WRONG_MATERIAL`, `DIRECT_OPEN`/`WRONG_BLOCKER`, balística (`UNREACHABLE`, `NO_VIABLE_PATH`, `HIGH_ARC_FREE`).

### 2.4. Carregamento na Game (`screens/game.gd` + `screens/game.tscn`)

- `game.gd` é `Control` com máquina `LoadState {IDLE, COVERING, GENERATING, BUILDING, PREWARMING, REVEALING, READY, FAILED}` + véu `EntryVeil` (CanvasLayer 100). `static requested_level` + `static return_scene` sobrevivem à troca de cena (script em cache no `ResourceLoader`).
- `_ready()`: véu instantâneo, conecta `fire_button→shoot`, `power_slider.power_changed`, `victory_popup` (home/retry/next/levels), `hud.pause_pressed`, cria `LevelBuilder`, lê `SaveManager.load_progress()` → `level_number/current_seed`, consome `requested_level` (via `SaveManager.seed_for_level`), chama `load_level(seed, level)`.
- `load_level()`: guarda anti-reentrada, limpa gestos/transientes (`TRANSIENT_GROUPS = [bullets, bullet_trails, shards, impact_texts]` + `ImpactSoundManager.stop_all`), véu cover, `await process_frame`, `FastLevelGenerator.generate`, `await builder.build(level_node, def)`, aplica `cannon.position/scale`, `ammo_total/left = def.ammo`, conecta `target.target_hit`, `_update_camera_bounds()` (`world_bounds` ou fallback `play_bounds`), `BulletTrail.prewarm`, `hud.set_level/set_ammo`, véu reveal, `game_over=false`.
- `shoot()`: gates (cooldown 2s do `FireButton`, `game_over/_loading/_is_paused`, `load_state==READY`, `ammo_left>0`) → `cannon.shoot(power)` → cooldown → `_awaiting_end = ammo_left<=0`.
- Fim: `_physics_process` + `_cull_fallen_bullets` (mata bala abaixo de `barrier_rect().end.y+300`) + `_awaiting_end`/`END_DELAY=8.0` ⇒ `_defeat()`; `_on_target_hit` ⇒ `SaveManager.save_progress(level+1, seed+1)` + `victory_popup.show_popup`.
- Transições: `_on_popup_home` → `return_scene` (home ou levels); `_on_popup_retry` → `load_level(same)`; `_on_popup_next` → `save_progress` redundante + `load_level(seed+1, level+1)`; `_on_popup_levels` → `LEVELS_SCENE`. Pause congela `get_tree().paused` + `show_pause_popup` (sem retry, com botão Fases).
- Layout `game.tscn`: `WorldArea` (âncoras cheias, `offset_right=-200` ⇒ reserva 200px) → `World/Level + Cannon (pos 173,523 scale 0.25) + GameCamera + ImpactTexts`; `BackgroundLayer(-1)`; `UILayer(10)` com `WorldHitArea` (mesma geometria do mundo, imune à câmera), `ControlsArea` (âncora direita, `offset_left=-200`) + `ControlsBackground` (textura floor) + `Divider`, `Hud` instanciado, `LevelCompletePopup` (invisível), `ImpactSounds`; `EntryVeil`.
- **Hipótese a validar:** `Cannon.base_shot_speed` no `cannon.tscn` é `1000.0`, mas `LevelDefinition.base_shot_speed` e `GridLevelValidator.BULLET_SPEED` usam `2000.0` — o valor efetivo em jogo vem da def (`sky_rect`, solver) e do `Cannon` instanciado; confirmar qual prevalece no `game.tscn` em runtime (não altera o plano: Sandbox reutiliza o mesmo `Cannon` sem mudar o valor).

### 2.5. Instanciação de canhão / alvo / obstáculos

- `LevelBuilder.build(world, def)` (`level_builder.gd:71`): `clear()` (remove `level_spawned` + `await physics_frame`), instancia obstáculos (`MaterialRules.scene_for(kind)` + `position/rotation/scale`), structures (`Structure.tscn`), target (`target.tscn` + `position/rotation` + `MaterialRules.target_scale()`), floors (`floor.tscn` ou `build_ground()` legado faixa `x 50..1250 y 670`), `build_boundary()`; retorna dict com `target/obstacles/floors/structures/boundary/cannon_position/cannon_scale`. Desconhecidos (`kind` inválido) são ignorados com warning.
- `LevelBuilder.build_boundary()`: laterais `Barrier` empilhadas (1 peça/célula, `cell_scale_for(Barrier.BASE_SIZE)`), topo `StaticBody2D` invisível em `sky_rect` (`max_apex_lift = v²/2g + 366 + 500`), **base aberta** (sem parede embaixo). Grupos `level_spawned` + `world_boundary`. `barrier_rect()` = `world_bounds` expandida `±BARRIER_FLOOR_GAP_CELLS(5)×CELL_SIZE` na horizontal.
- `Cannon` (`components/cannon/cannon.gd` + `cannon.tscn`): `Node2D`, `min_angle=-20/max_angle=83`, `MUZZLE_OFFSET=(360,-48)`, `CANNON_SCALE=(0.32,0.32)`, `FOOT_DROP=400`, `muzzle_state_for(pos, angle)` estático (usado pelo solver), `shoot(power)` instancia `bullet_scene` no `bullet_container` (= `level_node`) com `apply_cannon_scale(global_scale)`, `linear_velocity = dir × base_shot_speed × power`, recoil + onomatopeia/SFX disparo.
- `Target` (`components/target/target.gd/tscn`): `StaticBody2D` **sem shape** (bala atravessa); `GravityArea` (r=305, layer 4 mask 2) atrai (`PULL_RATE=30`, `MIN_PULL_SPEED=300`, fuga impossível) + `AbsorptionArea` (r=149.4) emite `target_hit` e `del_bullet()`. Anéis giram em `_process`.
- Obstáculos (`components/obstacles/obstacle.gd` + `glass/stone/metal/*`): `StaticBody2D`, `hit(bullet, pos)` com `is_processing_hit` + animação pulso só nos sprites filhos + `on_hit_completed` por material (vidro: `Area2D HitBox` atravessável ×0.85 e `queue_free`; pedra: 2 hits; metal: `pass`, rebate). `Shard` separado (layer 8, ignorado pela bala).
- `Floor` (`components/floor/floor.tscn` 500×500, `RectangleShape2D`, `physics_material_override` bounce 0.7 / friction 0 — **hipótese**: confirmar abrindo o `.tscn`; o solver o trata como absorvedor conservador) e `Structure.tscn` (só Sprite, sem colisão v1).

### 2.6. Física, colisões e limites

- `Bullet` (`components/bullet/bullet.gd`): `RigidBody2D`, corpo `CircleShape2D r=57.717 × cannon_scale` (≈9.2px canônico), `collision_layer=2/mask=3`; CCD manual (`cast_motion` + sonda `_probe_solids`, `CCD_MAX_CONTACTS=3`) + raio varrido (`intersect_ray`, `collide_with_areas=true`) + `body_entered`; `_apply_solid_bounce` (restituição `max(bala,sólido)`, atrito geométrico); `_route_hit` único (dedup `_notified_ids` + dedup por frame para texto/SFX); vidro atenua ×0.85 e continua; metal/pedra/Barrier/chão rebatem; `Target` e `Shard` ignorados aqui (alvo via Area, shard isolado por camada); `_cull` por `game.gd` abaixo da arena.
- Limites: laterais `Barrier` (bounce 1.0/friction 0.0, `hit()` no-op, feedback mapeado para `metal`), topo invisível inalcançável, base aberta (tiro perdido ⇒ derrota por timeout). Solver espelha exatamente isso (`_phase_wall_entry` só laterais+topo; embaixo aborta).
- Câmera (`components/camera/game_camera.gd`): filha de `World`, limites via `set_bounds(world_bounds)`, área visível via `set_view_area(WorldHitArea)` (desconta coluna 200px), zoom 0.5–2.0 dinâmico (`zoom_min_effective`), pan (botão direito/meio, 2 dedos, WASD/setas), zoom (roda, `+/-`, pinça ancorada), `reset_view(cannon, target)` com margem 200px.

### 2.7. Seeds, níveis e progressão

- **Seed procedural ≠ save de fase.** Seed é `int` que, combinado com `(GENERATOR_VERSION=3, level_number)`, regenera deterministicamente a fase via RNG com hash. Não serializa composição.
- `SaveManager` (`components/save/save_manager.gd`): `user://save.json` (`{version, level, seed}`), escrita atômica (`.tmp` + `.bak` + rename, workaround Windows), `load_progress()` (fallback fase 1), `save_progress(level, seed)` (só avança, nunca regride; no-op sem mudança), `seed_for_level(level, base_level, base_seed) = base_seed + (level-base_level)` (+1/fase), `reset_progress()`.
- `SettingsManager` (`components/settings/settings_manager.gd`): `user://settings.json` **separado** (sobrevive ao reset), volumes/inversão Y/tipo controle (vertical/horizontal/arco), `angle_input()`/`aim_delta_arc()` — único ponto de interpretação de entrada.
- Progressão: vitória ⇒ `save_progress(level+1, seed+1)`; `levels.gd` só **lê** o save (nunca escreve); replay de fase antiga nunca regride; `DifficultyTable` + `AmmoBalancer` definem curva.

### 2.8. Navegação entre telas

- `home.tscn` (sem script próprio listado): `Background/home` + `Menu/VBox` (Play, Levels via `PlayButton.tscn`/`LevelsButton.tscn`) + `SettingsButton`. Play ⇒ jogo na fase do save; Levels ⇒ `levels.tscn`; Settings ⇒ `settings.tscn`.
- `levels.tscn/gd`: `Header` (Back/Home + Title "FASES" + Subtitle "Progresso: fase N") + `MapArea/LevelMap` (trilha horizontal infinita virtualizada: `CAP_LEVELS=10000`, janela + pool `POOL_CAP=40`, `SPACING=170`, nós `LevelNode` com estados DONE/CURRENT/LOCKED) + `Hint` (fase bloqueada 1.6s). `level_selected` ⇒ `GAME_SCRIPT.requested_level=level; return_scene=LEVELS_SCENE; change_to(GAME_SCENE)`. `blocked_selected` ⇒ hint.
- `settings.tscn/gd` + `design/settings-screen.jpg`: volumes, inversão, tipo controle (imagem `tipos de controle.png`).
- `game.tscn/gd` (ver §2.4). `cannon-controller/` é harness de teste legado (não usado pelo jogo; `screens/game.gd` é o fluxo real).
- Autoloads (`project.godot`): `BackgroundMusic`, `InterfaceSounds` (+ `ImpactSoundManager.current`, `ImpactTextManager.current` via nós nas cenas).

### 2.9. Controles na Game

- Mira: arrasto botão esquerdo/toque (`_dragging_angle`, `_aim_pivot` no modo ARC), `cannon.rotate_cannon(SettingsManager.angle_input/aim_delta_arc)`; sensibilidade 0.5; limites -20..83.
- Força: `PowerSlider` (`power_changed→cannon.set_power`), faixa `power_min/max` da def (0.3–1.0); `TrajectoryLine` mostra ~20% inicial (RN-02).
- Disparo: `FireButton` (cooldown 2s, `reset_cooldown` por fase, `FOCUS_NONE`) → `shoot()`. Teclas `+/-` zoom, `R`/duplo-clique direito reset câmera.
- HUD (`hud.tscn/gd`): `Info/Column` (Level, Score estático "Pontos: 0", Ammo), `Controls` (PowerSlider + FireButton), `Pause` (canto superior). `set_level/set_ammo`, `pause_pressed`.
- Popup (`game_popup.gd/tscn`): `show_popup` (vitória), `show_defeat_popup`, `show_pause_popup` (troca retry↔fases); sinais home/retry/next/levels.

### 2.10. Persistência local

- Padrão estabelecido: JSON simples em `user://`, leitura tolerante (ausente/vazio/corrompido ⇒ padrões), sanitização (`_sanitize_*`), escrita atômica tmp→bak→rename, só grava em mudança real. `save.json` (progresso) e `settings.json` (preferências) separados. Sandbox deve seguir o **mesmo protocolo** em arquivo próprio (ex. `user://custom_levels.json`), sem tocar nos dois existentes.

### 2.11. Assets e organização

- `assets/sprite/`: `cannon/{base,barrel_back,barrel_front}.png`, `target/{base,ring,central_portal}.png`, `floor/floor.png` (500), `structure/structure.png` (482×448), `obstacles/{glass,stone,metal}/*` (glass 952×935, stone 500, metal 547), `barrier/barrier.jpg` (1024), `buttons/game-popup/*` (home/retry/next/levels active/inactive), `power-slider/*`, `settings/*`, `background/*`. `assets/audio/`: música synthwave + SFX interface + impacto por material + disparo. `assets/font/`, `assets/image/` (ícones launcher).
- Cenas: `components/*/ *.tscn` (cannon, bullet+trail, target, floor, structure, barrier, obstacles ×3, hud, power-slider, fire-button, pause-button, game-popup, level-map, background/*, settings/*). `screens/*.tscn` (home, levels, game, settings, intro). `guide/Guide1.tscn`, `Guide2.tscn` (referência manual de composição — **não copiar**, usar como referência visual).
- Testes: `components/*/tests/*`, `screens/tests/*` (probes de CCD, spawn, física, save, câmera, grid, builder, ammo balance). Rodar antes/depois para regressão.

---

## 3. Funcionamento proposto do Sandbox

### 3.1. Conceito

Editor em grade + executor reutilizado:

- **Editar** = manipular um `GridState`-compatível (mesmas dimensões dinâmicas, mesmas células, mesmas regras espaciais) com paleta lateral.
- **Testar** = converter a grade em `LevelDefinition` (via construtor dedicado, **não** via `GridLevelGenerator.to_def` com RNG) e montar com o **`LevelBuilder.build()` inalterado** na `screens/game.gd` em modo sandbox.
- **Salvar** = JSON local com metadados + composição compacta.
- **Compartilhar** = seed textual autossuficiente (versão + dims + ammo + células codificadas + checksum), copiável via clipboard, importável offline.

### 3.2. Elementos disponíveis no editor (todos já existem — reutilizar)

| Elemento | Cena/script existente | Célula | Observação |
|---|---|---|---|
| Borracha (remover) | — (lógica do editor) | `EMPTY` | Não é elemento de fase; só ferramenta. Sem asset novo (usar ícone existente ou criar — ver §11). |
| Canhão | `components/cannon/cannon.tscn` (`Cannon`) | `CANNON` | Exatamente 1. Pré-visualizar com sprite base em escala `cell_scale_for` no editor; execução usa `Cannon` real da Game. |
| Target | `components/target/target.tscn` (`Target`) | `TARGET` | Exatamente 1. Rotação fixa 0 no MVP (opcional 90° em etapa futura; dado já suporta `rotation_degrees`). |
| Floor | `components/floor/floor.tscn` | `FLOOR` | Base + relevo/plataforma. Editor deve facilitar "linha base cheia" (botão "Preencher base"). |
| Vidro (frágil) | `components/obstacles/glass/glassObstacle.tscn` | `GLASS` | Quebrável 1HP. |
| Pedra (equilibrado) | `components/obstacles/stone/stoneObstacle.tscn` | `STONE` | 2HP. |
| Metal (resistente) | `components/obstacles/metal/metalObstacle.tscn` | `METAL` | Indestrutível, ricochete. |
| Structure (viga/suporte) | `components/structure/Structure.tscn` | `STRUCTURE` | Conector visual (sem colisão v1, igual ao procedural). Incluir no MVP porque o gerador usa e o validador exige conectividade; rotação automática pela vizinhança na conversão (reutilizar `_is_horizontal_link`). |

Não há botão/portão/levitação implementados no código atual (só previstos no GDD/PRD como "interagíveis") — **não prometer** no Sandbox MVP. Se aparecerem no futuro, entram como nova célula + `MaterialRules`.

### 3.3. Regras obrigatórias (garantidas por lógica, não só UI)

Camada `SandboxValidator` (script novo, sem RNG, sem Nodes):

- **Hard (bloqueiam Teste):** `count(CANNON)==1`, `count(TARGET)==1` (cobre "não mais de um" + "somente com ambos"), `CANNON` na zona esquerda (mesma regra `CANNON_SIDE`), apoiado no Floor (`CANNON_FLOATING`), 2 células à frente livres (`MUZZLE_BLOCKED`), `TARGET` fora da linha do Floor (`TARGET_ON_FLOOR`), distância mínima (`TARGET_TOO_CLOSE`), base Floor contínua (`FLOOR_GAP`). Reutilizar as funções estáticas de `GridLevelValidator` (`_check_*` são privadas hoje — expor wrappers ou duplicar as 4–6 checagens mínimas sem alterar o original; preferir **chamar `GridLevelValidator.validate()` e filtrar** os erros hard, para não duplicar lógica).
- **Soft (avisos, não bloqueiam):** `OBSTACLE_FLOATING`, `STRUCTURE_ISOLATED`, `TRIVIAL`, `UNREACHABLE/NO_VIABLE_PATH/HIGH_ARC_FREE` (fase pode ser impossível — permitir testar, mas avisar "pode ser impossível"; o procedural rejeitaria, o Sandbox só alerta).
- Botão Testar desabilitado + mensagem ("Falta o canhão", "Há 2 alvos", etc.) enquanto hard falhar. Lista de erros visível no editor.

### 3.4. Edição × teste (fluxo §4 detalha navegação)

- **Modo edição:** grade interativa + sidebar (adicionar/remover/substituir por toque/clique; célula destacada/hover; ferramenta borracha; substituir = pintar por cima).
- **Modo teste:** mesma `game.tscn/game.gd` em modo sandbox (flag estática + `LevelDefinition` pronta, **sem** chamar `FastLevelGenerator`). Física, controles, câmera, HUD, popup idênticos, com 3 diferenças: (a) vitória **não** salva progresso; (b) botão "Próxima" oculto/sem efeito; (c) retorno volta ao editor com grade intacta (grade mantida em memória + salva como rascunho).

---

## 4. Fluxo de navegação e experiência do jogador

```
Home ──▶ [Jogar] ──▶ Game (procedural, inalterado)
  │
  └──▶ [Fases] ──▶ Levels (mapa procedural, inalterado)
  │                   │
  │                   └──▶ (NOVO, discreto, canto inferior-direito) [Personalizados]
  │                         ──▶ CustomList ──▶ [+ Nova] ──▶ Editor (vazia, base preenchida)
  │                         │      ├─▶ [Editar] ──▶ Editor (carrega cópia)
  │                         │      ├─▶ [Testar] ──▶ Game-sandbox (direto, sem editar)
  │                         │      ├─▶ [Compartilhar] ──▶ cópia + Sharesheet Android
  │                         │      └─▶ [Excluir] ──▶ confirmação
  │                         │
  │                         └──▶ [Importar seed] ──▶ cola ⇒ valida ⇒ salva ⇒ Editar/Testar
  │
  └──▶ [Config] ──▶ Settings (inalterado)

Editor ◄──► Game-sandbox (Testar / Voltar ao editor)
Editor ⇒ salva rascunho a cada alteração (sem botão salvar obrigatório) + [Salvar] explícito
```

- **Integração visual:** botão "Personalizados" pequeno no canto da `levels.tscn` (ex. `HBoxContainer` ancorado bottom-right, estilo `BackLabel`/hint, sem mover mapa/título). Texto exato: "Personalizados". Não substitui seleção procedural.
- **Editor** (`screens/sandbox_editor.tscn` nova): espelha `game.tscn` — `WorldArea` esquerda (grade) + coluna direita 200px (`ControlsArea` equivalente) como **paleta**. Header fino com nome da fase (editável `LineEdit`), status de validação, botões Voltar/Testar/Salvar/Exportar. Mesma fonte/cores neon (ciano `#22D3EE`, magenta `#D946EF`, fundo `#0D0814`).
- **Teste:** botão "Testar" (na paleta + header) valida hard ⇒ converte ⇒ `Game.requested_custom_def = def; Game.sandbox_mode = true; Game.return_scene = EDITOR` ⇒ `change_to(GAME_SCENE)`. Na Game, `hud.set_level` mostra nome customizado (ex. "Fase: Meu Labirinto" — ver §5.4), popup vitória sem "Próxima" e sem `save_progress`, derrota/retry recarrega a **mesma def** (não regenera). "Voltar ao editor" (botão Fases do popup remapeado + botão Home do header) retorna sem perder a grade.
- **Mobile + PC:** toque = pintar célula (drag pinta contínuo para Floor/obstáculos; toque simples para Cannon/Target com reposicionamento automático — pintar novo remove o antigo); botão direito/meio ou 2 dedos = pan; roda/pinça = zoom (reutilizar `GameCamera`). Hover/realce só no PC; no mobile, realce da última célula tocada. Grade dimensionada para caber com zoom 1 + pan (igual ao jogo).

---

## 5. Arquitetura proposta

### 5.1. O que é reutilizado (sem modificação, salvo ganchos mínimos do §9)

- `GridState` (modelo lógico, `CELL_SIZE`, `world_pos/cell_of`, `to_ascii` para debug).
- `LevelDefinition` + `*Definition` (`to_dict/from_dict`) como formato de execução.
- `LevelBuilder` (`build/clear/build_boundary/barrier_rect/sky_rect_for`) — **intocado**.
- `MaterialRules` (cenas, tamanhos, regras), `Cannon`/`Bullet`/`Target`/`Obstacle/*`/`Barrier`/`Floor`/`Structure`, `GameCamera`, `BulletTrail.prewarm`, `Impact*Manager`, `InterfaceSoundManager`.
- `GridLevelValidator` (validação dura + `sample_arcs` só como **aviso** de solubilidade, nunca como regeneração).
- `SaveManager/SettingsManager` como **padrão** de persistência (não como dependência: novo store próprio).
- `game.tscn` layout (WorldArea 200px + EntryVeil + popup) e `levels.tscn` estilo.

### 5.2. Componentes novos

| Novo | Tipo | Papel |
|---|---|---|
| `components/sandbox/sandbox_validator.gd` (`class_name SandboxValidator`) | RefCounted estático | `validate(grid, ammo) -> {ok, hard:[], soft:[], message}`. Chama `GridLevelValidator.validate` e particiona erros (hard bloqueiam, soft avisam). Sem RNG, sem Nodes. |
| `components/sandbox/custom_level.gd` (`class_name CustomLevel`) | Resource/RefCounted | Modelo de fase personalizada: `id, name, cols, rows, ammo, cells(PackedInt32Array ou Array[int]), created_at, updated_at, format_version, seed_cache`. `to_grid()/from_grid()`, `to_dict()/from_dict()`, `to_level_definition() -> LevelDefinition` (constrói def **sem RNG**: cannon/target/floors/obstáculos/structures/bounds/tags `[&"custom", &"sandbox"]`, `seed = hash da seed textual` só para rastreio, `level_number = 0` + `generator_version = LevelDefinition.GENERATOR_VERSION` para deixar claro que não é procedural). |
| `components/sandbox/custom_level_store.gd` (`class_name CustomLevelStore`) | RefCounted estático | CRUD em `user://custom_levels.json` (`{version, levels:[...]}`) com o mesmo protocolo `SaveManager` (tmp+bak+rename, sanitização, só grava em mudança). `list/load/save/delete/duplicate`, ids `cuid` (`Time.get_ticks_msec + randi`, sem colisão). |
| `components/sandbox/custom_seed_codec.gd` (`class_name CustomSeedCodec`) | RefCounted estático | Seed textual autossuficiente: `encode(CustomLevel) -> String` / `decode(String) -> {ok, level, error}`. Formato `ARC1.<base64url(payload)>.<crc8>` onde payload = versão+dims+ammo+células RLE. Valida versão, tamanho, checksum, célula inválida, hard rules. Totalmente offline. |
| `screens/custom_levels.gd/.tscn` | Tela | Lista: cards (nome, data, mini-ASCII ou thumbnail textual, botões Editar/Testar/Exportar/Excluir), [+ Nova], [Importar seed] (`LineEdit` inline no topo — foco/`edit()` abrem o teclado virtual, Enter importa via `text_submitted`, sem popup; pré-preenchimento via `DisplayServer.clipboard_*`; erro só no `Hint` amarelo). |
| `screens/sandbox_editor.gd/.tscn` | Tela | Grade interativa (desenha `GridState` com `Node2D` + sprites reutilizados em escala `cell_scale_for`, não instância física) + paleta 200px + validação ao vivo + Testar/Salvar/Exportar. |
| Ganchos em `screens/game.gd` | 3 statics + 2 branches | `static sandbox_mode: bool`, `static sandbox_def: LevelDefinition`, `static sandbox_name: String` (+ `sandbox_return_to`); em `_ready`/`load_level`, se `sandbox_mode` e `sandbox_def != null`: pula `FastLevelGenerator`, usa `sandbox_def` direto; vitória não chama `save_progress`; `next` oculto; `levels/home` voltam ao editor. **Nenhuma mudança no caminho procedural** (branch só quando flag ativa). |

Alternativa considerada e **rejeitada**: serializar `LevelDefinition.to_dict()` inteiro como "seed" — verboso (posições float por elemento), frágil a versão de arte e ilegível; RLE de células é 10–50× menor e independente de resolução de arte.

### 5.3. Comunicação editor ↔ Game

Sem autoload novo, sem singleton persistente: os mesmos `static` de sessão já usados por `requested_level/return_scene`. Editor define `Game.sandbox_mode=true; Game.sandbox_def=def; Game.sandbox_name=nome; Game.return_scene=EDITOR_SCENE` e troca de cena. Game consome (sem zerar o rascunho do editor — o editor mantém sua própria cópia em memória + rascunho em `user://custom_draft.json` opcional). Retorno: popup "Fases/Home" remapeado para `EDITOR_SCENE` quando `sandbox_mode`.

### 5.4. Exibição na Game durante teste

- `hud.set_level` aceita texto customizado (gancho mínimo: sobrecarga que recebe `String` ou `set_custom_title(nome)`; fallback "Fase: Personalizada"). Score continua estático. Ammo mostra `def.ammo`.
- `victory_popup.show_popup` com `has_next_level=false` (já suportado via `setup()`); título pode ganhar sufixo "(Teste)" via parâmetro opcional — sem mudar o caminho procedural.
- Câmera/bounds funcionam sem mudança (def customizada tem `world_bounds = grid.phase_bounds()`).

### 5.5. Diagrama de dependências (novo ⇒ existente)

```
CustomList/Editor ──▶ CustomLevel ──▶ GridState ──▶ GridLevelGenerator.to_def? NÃO (construtor próprio)
       │                   │                └─▶ GridLevelValidator (só leitura)
       │                   └─▶ CustomSeedCodec (RLE+base64+crc, sem dependência de rede)
       │                   └─▶ CustomLevelStore (user://custom_levels.json, protocolo SaveManager)
       └─▶ Game (sandbox_mode) ──▶ LevelBuilder.build ──▶ Cannon/Bullet/Target/Obstacles/Barrier/Floor/Camera/HUD
Procedural: FastLevelGenerator → GridLevelGenerator → LevelDefinition → LevelBuilder (INTOCADO)
```

---

## 6. Estrutura de dados das fases personalizadas

### 6.1. Modelo em memória (`CustomLevel`)

```gdscript
# Proposta (nomes novos, sem colidir com existentes)
class_name CustomLevel
var id: String            # "c_20261129_001" (único local)
var name: String          # "Minha fase 1" (editável, 1..40 chars)
var cols: int             # nº células horizontais (fixo MVP: to_cells(13) = 26; ver §6.3)
var rows: int             # nº células verticais (fixo MVP: to_cells(8) = 16)
var ammo: int             # 1..4 (seletor no editor, padrão 3)
var cells: PackedInt32Array # cols*rows, valores GridState.Cell
var created_at: int       # Time.get_unix_time_from_system()
var updated_at: int
var format_version: int   # 1 (MVP)
```

### 6.2. Persistência (`user://custom_levels.json`)

```json
{
  "version": 1,
  "levels": [
    {
      "id": "c_20261129_001",
      "name": "Labirinto neon",
      "cols": 26, "rows": 16, "ammo": 3,
      "cells": [0,0,5,0, /* ... 416 ints ... */],
      "created_at": 1793000000, "updated_at": 1793000100,
      "format_version": 1,
      "seed_cache": "ARC1.xxxx.yy"
    }
  ]
}
```

Leitura/gravação/atualização/exclusão via `CustomLevelStore` com sanitização (dims dentro do teto, ammo 1..4, tamanho `cols*rows`, células 0..7, nome truncado) + atômica tmp/bak/rename. Corrompido ⇒ preserva o que valida, descarta o resto com warning (nunca crash). Migração futura: `format_version` + `from_dict` com defaults (mesmo padrão `LevelDefinition.from_dict`).

### 6.3. Dimensões da grade no MVP

**Fixo:** `cols = GridState.to_cells(13)`, `rows = GridState.to_cells(8)` (26×16 na `RESOLUTION=2` atual — mesma área do `_ultimate_grid`, 416 células). Motivo: simplifica editor, seed e câmera; mantém paridade física (`phase_bounds` idêntica). Expansão para dims variáveis (12–14×7–10 base) é etapa futura sem quebrar o formato (campos já existem). **Hipótese:** confirmar com teste de usabilidade mobile se 26×16 é editável com zoom; se não, fixar zoom inicial `fit` + pan (já suportado pela câmera).

### 6.4. Conversão para execução (`to_level_definition()`)

Replica `GridLevelGenerator.to_def` **sem RNG, sem arquétipo**:

- `world_bounds = grid.phase_bounds()`; `cannon_position = GridLevelValidator.cannon_world_pos(grid) + (0, 30/RESOLUTION)`; `cannon_scale = Cannon.CANNON_SCALE/RESOLUTION`.
- Floors: 1 `FloorDefinition` por célula `FLOOR` (`position=world_pos`, `scale=cell_scale_for(500,500)`).
- Obstáculos: varredura determinística, `id="obs_%02d"`, `kind` por célula, `scale=cell_scale_for(MaterialRules.base_size)`, `group=&"custom"`, `role/anchor/mechanic` pelas mesmas regras (`_role_for/_anchor_for/_mechanic_for` — copiar como funções estáticas puras no `CustomLevel` ou expor as do gerador; **não** alterar o gerador).
- Structures: mesma lógica `_links_for/_is_horizontal_link`, `scale=cell_scale_for(482,448)`, rotação 0/90.
- Target: `position=world_pos`, `rotation_degrees=0` (MVP), `role=&"custom"`, `exception=false`.
- `seed = hash(seed textual)` (rastreio), `level_number=0` (marca "não-procedural"), `ammo` do editor, `composition_tags=[&"custom", &"sandbox"]`.

---

## 7. Sistema de seeds e compartilhamento offline

### 7.1. Requisito

Seed textual, copiável, que reconstrói **exatamente** a mesma composição em qualquer dispositivo, sem arquivos locais, sem internet, com validação de corrompida/incompatível.

### 7.2. Por que não reutilizar a seed procedural

A seed procedural (`int` + `level_number` + `GENERATOR_VERSION`) só regenera fases do gerador; não expressa composição arbitrária (posição livre de cada célula, ammo escolhido). Tentar "forçar" composição via seed inteira exigiria engenharia reversa do RNG — frágil e não determinístico para edição. **Decisão: formato próprio `ARC1`, versionado, determinístico, autossuficiente.**

### 7.3. Formato proposto `ARC1` (MVP)

```
ARC1.<payload_b64url>.<crc
ex.: ARC1.AQ0AEAM...w4g.7F
```

- Cabeçalho `ARC1` = formato 1 (permite `ARC2` futuro sem quebrar o parser).
- `payload` (bytes, depois base64url sem pad):
  - `u8 format_version (=1)`
  - `u8 cols_base (=13)`, `u8 rows_base (=8)` (em células-base; ×RESOLUTION na decodificação — imune a mudança futura de RESOLUTION)
  - `u8 ammo (1..4)`
  - `u16 run_count` + runs RLE: cada run = `u8 cell (0..7)` + `u8 len (1..255)` (416 células ⇒ ~10–80 runs típicos ⇒ ~20–160 bytes)
  - (futuro: flags de rotação do alvo, nome — fora do payload MVP; nome não entra na seed, só composição+ammo)
- `crc` = 1 byte (XOR ou CRC8 do payload) em hex, detecta erro de digitação/corte.
- Tamanho típico: **40–120 caracteres** (cabe em mensagem, QR manual, papel). Limite: rejeitar `>2048` chars.

Codificação: RLE → `PackedByteArray` → `Marshalls.raw_to_base64` + tradução `+/=` → `-_` + strip pad (base64url manual, sem dependência). Decodificação inversa com validação estrita.

### 7.4. Fluxo exportar/importar

- **Exportar:** Editor/Lista ⇒ `CustomSeedCodec.encode(level)` ⇒ `SeedSharer.share(seed)` — copia a seed (`DisplayServer.clipboard_set`) e abre a **Sharesheet nativa do Android** (plugin v2 `ArcShare` em `addons/arc_share`, requer "Use Gradle Build") com a mensagem de desafio pré-preenchida. Sem popup. Fora do Android o fallback é só a cópia. `seed_cache` atualizado no store.
- **Importar:** Lista ⇒ [Importar seed] ⇒ cola (`DisplayServer.clipboard_get()` como atalho + campo manual; `CustomSeedCodec.extract_seed()` aceita também a mensagem de desafio inteira) ⇒ `decode()` ⇒ se `ok`: cria `CustomLevel` (novo id, nome "Importada …", `cols/rows` do payload) ⇒ salva ⇒ oferece Editar/Testar; se erro: mensagem específica ("seed inválida", "versão ARC2 não suportada nesta versão", "checksum falhou", "faltar canhão/alvo" — o decode já roda `SandboxValidator` hard).
- **Determinismo:** mesma seed ⇒ mesmas `cells` ⇒ mesma `LevelDefinition` (conversão sem RNG) ⇒ mesma montagem (`LevelBuilder` determinístico por varredura). Testar importando no mesmo dispositivo e em outro (critério §13).
- **Compatibilidade:** `format_version` no payload + `GENERATOR_VERSION` **não** acoplado (mudança de `RESOLUTION` futura: dims em base ⇒ mesma área física; validador pode alertar, nunca silenciosamente mudar).

---

## 8. Persistência local

| Arquivo | Conteúdo | Escritor/Leitor |
|---|---|---|
| `user://save.json` (existente, **intocado**) | Progresso campanha `{level, seed}` | `SaveManager` (teste sandbox **nunca** chama `save_progress`) |
| `user://settings.json` (existente, **intocado**) | Preferências | `SettingsManager` |
| `user://custom_levels.json` (**novo**) | `{version:1, levels:[CustomLevel.dict]}` | `CustomLevelStore` (CRUD + atômica tmp/bak/rename + sanitização + migração por `format_version`) |
| `user://custom_draft.json` (**novo, opcional**) | Rascunho do editor (autosave da grade em edição) | Editor (salva a cada alteração com debounce 500ms; carrega ao voltar do teste; apaga ao salvar/sair) |

Operações: `list_levels()`, `get(id)`, `create(name)`, `update(level)`, `delete(id)`, `duplicate(id)`. Exclusão com confirmação. Limite MVP: 50 fases (alerta acima, sem crash; número a calibrar). Espaço: 50×416 ints JSON ≈ ~100–200KB — irrelevante frente ao teto 150MB.

---

## 9. Modificações em arquivos existentes

**Regra: mínima, atrás de flag, sem mudar o caminho procedural.**

| Arquivo | Alteração | Justificativa |
|---|---|---|
| `screens/levels.tscn` | Adicionar `HBoxContainer` discreto bottom-right com `TextureButton`+`Label` "Personalizados" (âncora `PRESET_BOTTOM_RIGHT`, 44px, estilo hint). | Entrada do Sandbox sem mover mapa/título. Só UI, sem lógica procedural. |
| `screens/levels.gd` | Conectar botão ⇒ `change_to(CUSTOM_LIST_SCENE)` + som `InterfaceSoundManager.select_sound()`. Adicionar `const CUSTOM_LIST_SCENE`. | Navegação. Nenhuma escrita no save. |
| `screens/game.gd` | Adicionar `static sandbox_mode`, `static sandbox_def: LevelDefinition`, `static sandbox_name: String`, `static sandbox_return_scene`; branch em `_ready`/`load_level`: se sandbox, pula `FastLevelGenerator` e usa `sandbox_def`; vitória pula `save_progress`; `next` oculto (`has_next_level=false`); `hud.set_level` usa nome; retorno (`home/levels`) volta a `sandbox_return_scene` (editor). | Reutilizar execução/física/câmera/HUD. Branch isolado; procedural cai no `else` idêntico ao atual. |
| `components/hud/hud.gd` (+`hud.tscn` se preciso) | `set_level` aceitar `String` OU novo `set_custom_title(text)`; esconder `Score` ("Pontos: 0" irrelevante no teste) quando sandbox. | Título customizado sem quebrar chamadas atuais (`set_level(int)` continua). |
| `components/game-popup/game_popup.gd` | Parâmetro opcional `is_sandbox` em `show_popup` (título "VITÓRIA (TESTE)", `next` oculto) + `show_editor_return` (botão Fases ⇒ "Voltar ao editor"). Defaults mantêm comportamento atual. | Distinguir teste de campanha sem duplicar popup. |
| `components/level/grid/grid_validator.gd` | **Nenhuma mudança funcional.** Opcional: tornar `validate()` reutilizável como está (já é estática pura). Se `_check_*` privadas impedirem reuso fino, o `SandboxValidator` chama `validate()` e filtra — sem tocar este arquivo. | Garantia de preservação procedural. |
| `project.godot`, `export_presets.cfg`, geração, física, câmera, save/settings | **Nenhuma.** | — |

Proibido nesta tarefa (e desnecessário no plano): alterar `GridLevelGenerator`, `GridState.RESOLUTION/CELL_SIZE`, `LevelBuilder`, `Bullet`, `Cannon`, `Target`, `MaterialRules`, `SaveManager`, `DifficultyTable/AmmoBalancer`.

---

## 10. Novos arquivos, cenas e componentes

| Novo arquivo | Tipo | Conteúdo |
|---|---|---|
| `components/sandbox/sandbox_validator.gd` | GDScript (RefCounted) | Particiona `GridLevelValidator.validate` em hard/soft; mensagens PT-BR para UI. |
| `components/sandbox/custom_level.gd` | GDScript (Resource) | Modelo §6 + `to_grid/from_grid/to_dict/from_dict/to_level_definition`. |
| `components/sandbox/custom_level_store.gd` | GDScript (RefCounted static) | CRUD `custom_levels.json` + rascunho; protocolo atômico. |
| `components/sandbox/custom_seed_codec.gd` | GDScript (RefCounted static) | `encode/decode` `ARC1` (RLE+base64url+crc) + validações. |
| `screens/custom_levels.tscn` + `screens/custom_levels.gd` | Cena+script | Lista/criar/importar/exportar/excluir; reaproveita `Background/levels`, `Header` (título "PERSONALIZADOS"), `Hint`, estilo `levels.tscn`. |
| `screens/sandbox_editor.tscn` + `screens/sandbox_editor.gd` | Cena+script | Grade (`Node2D SandboxGridView`: desenha células com sprites reutilizados via `TextureRect`/`Sprite2D` em `cell_scale_for`, highlight da célula/ferramenta) + paleta 200px (`VBox`: ferramentas Borracha/Canhão/Target/Floor/Vidro/Pedra/Metal/Structure, seletor munição 1–4, status validação, botões Testar/Salvar/Exportar/Voltar, nome `LineEdit`) + pan/zoom (reutiliza lógica `GameCamera` ou instância dela). |
| `screens/tests/sandbox_*_test.gd` (3–5 arquivos) | Testes | Composição, edição/teste, persistência, seed, regressão (ver §13). |
| `docs/PLAN.md` | Este arquivo | Planejamento. |

Cenas reutilizadas sem cópia: `cannon.tscn`, `target.tscn`, `glass/stone/metalObstacle.tscn`, `floor.tscn`, `Structure.tscn`, `barrier.tscn`, `hud.tscn`, `game-popup/GamePopup.tscn`, `power-slider/*`, `fire-button/*`, `pause-button/*`, backgrounds.

---

## 11. Assets e recursos necessários

**Regra do projeto: nenhum placeholder silencioso. A implementação deve parar e pedir ao usuário cada item ausente.**

### 11.1. Reutilizáveis (nenhum asset novo necessário para o núcleo)

- Sprites de jogo: `cannon/*`, `target/*`, `floor/floor.png`, `structure/structure.png`, `obstacles/*`, `barrier/barrier.jpg` — usados na grade do editor (miniaturas) e no teste (tamanho real via `LevelBuilder`).
- UI: `buttons/game-popup/*` (home/retry/next/levels), `power-slider/*`, `pause-button/*`, `settings/*`, backgrounds, fontes `assets/font/*`.
- Áudio: SFX existentes (disparo, impacto por material, interface). Sem som novo no MVP.

### 11.2. Possivelmente ausentes (verificar antes da Etapa 5; se ausentes, PARAR e solicitar)

| # | Recurso | Finalidade / onde | Características | Origem |
|---|---|---|---|---|
| 1 | Ícone "Personalizados" (44px, neon) | Botão discreto em `levels.tscn` canto | 44×44, traço ciano `#22D3EE`, fundo transparente, legível em 44px; estilo dos botões `game-popup/*` | **Pedir ao usuário** (criar do zero no traço neon atual) |
| 2 | Ícones da paleta (borracha, canhão, alvo, floor, vidro, pedra, metal, viga) ~8× 48px | Sidebar do editor | 48×48 cada, mesmos tons dos sprites (vidro lilás `#A855F7`, pedra âmbar, metal cinza-ciano, etc.); pode reaproveitar recortes dos sprites existentes — **se o recorte ficar ilegível, pedir** | Reaproveitar se possível, senão **pedir** |
| 3 | Highlight de célula (corner/overlay) | Feedback de seleção no editor | `nine-patch` ou `StyleBoxFlat` ciano 2px, semi-transparente; pode ser só código (`draw_rect`) — **nenhum asset se for via código** | Código (preferido); se quiser textura, **pedir** |
| 4 | Thumbnail de fase na lista | Card da `custom_levels` | Gerado em runtime via `to_ascii()` estilizado (texto) — **nenhum asset** | Código |
| 5 | SFX "colocar/remover peça" | Feedback do editor | Clique curto neon; pode reutilizar `InterfaceSoundManager.pluck/select_sound` — **nenhum asset novo** | Reutilizar |

**Verificação obrigatória na Etapa 5:** listar `assets/sprite/buttons/*` e confirmar se há ícone reaproveitável para "Personalizados"/paleta; o que não houver, documentar e **interromper para solicitação**, sem seguir com placeholder.

---

## 12. Plano de implementação por etapas

> Etapas pequenas, ordenadas por dependência. Cada uma só começa após a anterior "concluída". Nenhuma etapa altera geração/física/câmera/save existentes além dos ganchos do §9.

### Etapa 1 — Modelo + store + testes de persistência (base, sem UI)

- **Objetivo:** `CustomLevel` + `CustomLevelStore` funcionais e testados.
- **Arquivos:** novos `components/sandbox/custom_level.gd`, `custom_level_store.gd`; novo `screens/tests/sandbox_store_test.gd`; nenhum existente tocado.
- **Mudanças:** modelo §6, CRUD + atômica + sanitização + migração `format_version`.
- **Dependências:** nenhuma.
- **Concluída quando:** criar/listar/editar/excluir 50 fases, fechar/reabrir (apaga `user://` de teste), corromper JSON e recuperar sem crash; testes passam.
- **Assets:** nenhum.

### Etapa 2 — Codec de seed + testes de determinismo

- **Objetivo:** `CustomSeedCodec.encode/decode` `ARC1` redondo e validado.
- **Arquivos:** novo `custom_seed_codec.gd`; novo `sandbox_seed_test.gd`.
- **Mudanças:** RLE+base64url+crc, limites (2048 chars), erros específicos, `decode` já valida hard via `SandboxValidator` (stub na Etapa 3, completo aqui).
- **Dependências:** Etapa 1 (usa `CustomLevel`).
- **Concluída quando:** `decode(encode(l)) == l` para fases vazia/cheia/limites; mesma seed em 2 instâncias ⇒ `cells` idênticas; seeds inválidas/versão futura/checksum/célula inválida rejeitadas com mensagem; clipboard manual OK.
- **Assets:** nenhum.

### Etapa 3 — Validador sandbox + conversão para LevelDefinition

- **Objetivo:** `SandboxValidator` (hard/soft) + `CustomLevel.to_level_definition()` corretos.
- **Arquivos:** novo `sandbox_validator.gd`; estende `custom_level.gd`; novo `sandbox_validate_test.gd`.
- **Mudanças:** particiona `GridLevelValidator.validate`; constrói def §6.4 sem RNG; `level_number=0`, tags custom.
- **Dependências:** Etapas 1–2.
- **Concluída quando:** matriz de casos §13-composição passa; `LevelBuilder.build` aceita a def e `cannon_position/scale/bounds/ammo` conferem com `world_pos/cell_scale_for`; `sample_arcs` roda como aviso sem crash.
- **Assets:** nenhum.

### Etapa 4 — Gancho Game-sandbox (execução sem editor visual)

- **Objetivo:** testar def customizada na Game real, sem contaminar campanha.
- **Arquivos:** modifica `screens/game.gd`, `hud.gd`, `game_popup.gd` (ganchos §9); teste `sandbox_game_hook_test.gd` (def fixa via código, sem UI).
- **Mudanças:** statics sandbox + branch `load_level` + vitória sem save + next oculto + título custom + retorno ao editor (aponta para cena stub temporária).
- **Dependências:** Etapa 3.
- **Concluída quando:** fase customizada joga com física/controles/câmera idênticos; vitória **não** altera `save.json`; retry recarrega mesma def; regressão procedural (fases 1–20 + fallback) bit-identica (`grid_ascii`/`def.to_dict()` antes/depois).
- **Assets:** nenhum.

### Etapa 5 — Tela lista "Personalizados" (navegação)

- **Objetivo:** `custom_levels.tscn/gd` + botão em `levels.tscn/gd`.
- **Arquivos:** novos tela+script; modifica `levels.tscn/gd` (só botão); teste navegação manual + `sandbox_nav_test.gd`.
- **Mudanças:** lista/cards, nova (nome padrão), editar/testar/exportar/excluir/importar (usa Etapas 1–2), entrada discreta.
- **Dependências:** Etapas 1–2, 4 (testar direto).
- **Concluída quando:** fluxos lista⇄levels⇄home, criar/importar/testar/exportar/excluir funcionam em 1280×720 e retrato mobile (stretch expand); procedural intacto.
- **Assets:** item 1 do §11.2 — **se ausente, PARAR e pedir antes de continuar.**

### Etapa 6 — Editor de fases (grade + paleta)

- **Objetivo:** `sandbox_editor.tscn/gd` editável com paridade espacial.
- **Arquivos:** novos editor+`SandboxGridView`; teste `sandbox_editor_test.gd`.
- **Mudanças:** render grade (sprites reutilizados), pintar/apagar/substituir, highlight, ammo 1–4, nome, validação ao vivo (Etapa 3), autosave rascunho, "Preencher base", pan/zoom mobile+PC.
- **Dependências:** Etapas 3–5.
- **Concluída quando:** todos os casos §13-edição passam; grade respeita `CANNON_SIDE/FLOATING/MUZZLE/TARGET/*` em tempo real; retorno do teste preserva grade.
- **Assets:** itens 2–3 do §11.2 — **se ausentes, PARAR e pedir.**

### Etapa 7 — Integração edição⇄teste + polimento UX

- **Objetivo:** fluxo completo §4 redondo + identidade neon + feedbacks.
- **Arquivos:** ajustes em `sandbox_editor.gd`, `custom_levels.gd`, `game.gd` (retorno), popup textos; sons reutilizados.
- **Mudanças:** Testar⇄voltar sem perda, mensagens de erro claras, título custom no HUD, "(Teste)" no popup, tutorial mínimo (hint primeira vez).
- **Dependências:** Etapa 6.
- **Concluída quando:** ciclo criar→testar→editar→retestar→salvar→exportar→importar→jogar funciona sem reiniciar; UX aprovada em Android + PC.
- **Assets:** nenhum novo (só reutilizados; item 5 usa sons existentes).

### Etapa 8 — Bateria final + regressão + docs de uso

- **Objetivo:** todos os critérios §13 verdes + guia do jogador.
- **Arquivos:** testes finais, `docs/SANDBOX.md` (guia curto de uso — arquivo novo permitido na implementação, fora desta tarefa), `README` link opcional.
- **Mudanças:** perf (<300ms conversão+montagem como no procedural; seed <2048 chars), limpeza de `print("[dbg-route]")` se vazar para o teste (só se for ruído — sem mudar lógica), `user://custom_draft.json` lifecycle.
- **Dependências:** Etapas 1–7.
- **Concluída quando:** §13 100% + `git status` mostra só arquivos novos + ganchos §9, nenhum diff em gerador/física/save.
- **Assets:** nenhum.

---

## 13. Testes e critérios de aceitação

### 13.1. Composição (validador)

- [ ] Criar fase vazia ⇒ hard falha ("falta canhão", "falta alvo"), Teste desabilitado.
- [ ] Adicionar 1 canhão + 1 alvo válidos ⇒ hard passa (mesmo com soft warnings).
- [ ] Tentar 2º canhão (pintar outra célula) ⇒ reposiciona (remove o antigo) OU bloqueia com mensagem; `count(CANNON)==1` invariante.
- [ ] Tentar 2º alvo ⇒ idem; `count(TARGET)==1`.
- [ ] Sem canhão OU sem alvo ⇒ Teste bloqueado com indicação exata.
- [ ] Posicionar/remover/substituir Floor/vidro/pedra/metal/structure ⇒ grade e `to_ascii()` refletem; IDs `obs_%02d` determinísticos.
- [ ] Casos espaciais: canhão fora da zona esquerda, flutuando, boca bloqueada, alvo no Floor, alvo perto demais, Floor com buraco ⇒ hard falha com código correto (`CANNON_SIDE`, `CANNON_FLOATING`, `MUZZLE_BLOCKED`, `TARGET_ON_FLOOR`, `TARGET_TOO_CLOSE`, `FLOOR_GAP`).

### 13.2. Edição e teste

- [ ] Criar válida ⇒ Testar ⇒ joga com mira/força/disparo/trajetória/câmera/HUD idênticos ao procedural.
- [ ] Física idêntica: vidro quebra ×0.85, pedra 2 hits, metal rebate ×1.0, chão bounce, base aberta descarta, laterais rebatem.
- [ ] Voltar ao editor ⇒ grade/nome/ammo intactos (memória + rascunho).
- [ ] Alterar e retestar ⇒ nova def montada sem resíduo (`level_spawned` limpo, sem bala/shard/texto vazando — checar `TRANSIENT_GROUPS`).

### 13.3. Persistência

- [ ] Salvar ⇒ fechar/reabrir ⇒ lista intacta (nome, datas, ammo, células).
- [ ] Editar+salvar atualiza `updated_at` e `seed_cache`.
- [ ] Excluir com confirmação some da lista e do JSON.
- [ ] JSON corrompido/versão futura ⇒ carrega o válido, descarta o resto, sem crash.

### 13.4. Compartilhamento

- [ ] Exportar ⇒ seed `ARC1.…` copiável (clipboard + seleção manual).
- [ ] Importar mesma seed no mesmo dispositivo ⇒ composição idêntica (`cells` iguais).
- [ ] Importar em outro dispositivo ⇒ mesma fase jogável (mesmos `world_pos`, mesma montagem).
- [ ] Seeds inválidas (lixo, truncada, crc errado, célula 9, dims absurdas, `>2048` chars, `ARC2`) ⇒ rejeitadas com mensagem específica, nada salvo.
- [ ] `decode(encode(x)) == x` para bateria (vazia, só canhão+alvo, cheia 416, todos os materiais, ammo 1–4).

### 13.5. Regressão (procedural intocado)

- [ ] Fases 1–30 + fallback geram `grid_ascii`/`def.to_dict()` **idênticos** antes/depois (dump automatizado).
- [ ] `DifficultyTable/AmmoBalancer/sample_arcs` inalterados (diff vazio nos arquivos §9-proibidos).
- [ ] Progressão: vitória procedural avança `save.json`; vitória sandbox **não** toca `save.json`; replay antigo não regride; reset continua só no save.
- [ ] Mecânica: `Bullet/Cannon/Target/Barrier` sem diff; 60 FPS mantido (mobile intermediário); geração <300ms (RN-04 do PRD para o procedural; sandbox conversão+build no mesmo orçamento).

---

## 14. Riscos técnicos e medidas preventivas

| # | Risco | Impacto | Prevenção |
|---|---|---|---|
| 1 | Contaminação procedural (mudar RNG, `RESOLUTION`, `to_def`, `LevelBuilder`, física) | Fases mudam, dificuldade quebra | Branch sandbox isolado; diff-review obrigatório: `git diff` só permite §9 + novos; teste de dump idêntico na Etapa 4/8 |
| 2 | Vitória sandbox avançar campanha | Progresso falso, mapa errado | Vitória sandbox nunca chama `save_progress` (branch explícito + teste que hasheia `save.json` antes/depois) |
| 3 | Seed gigante/ilegível | Não compartilhável | RLE + base64url + limite 2048 + `seed_cache`; medir tamanho na Etapa 2; dims fixas no MVP |
| 4 | Mudança futura de `RESOLUTION` quebrar seeds | Fase importada diferente | Dims em células-base no payload; `format_version`; validador alerta em vez de adaptar silenciosamente |
| 5 | Conflito toque editar × pan/zoom no mobile | Editor inutilizável | 1 dedo na célula = pinta; 2 dedos/roda/botão direito = câmera (igual à Game); ferramenta "mover câmera" dedicada como fallback |
| 6 | Grade 26×16 pequena demais no celular | Erro de toque | Zoom inicial `fit` + pan + highlight + confirmação para Cannon/Target; validar usabilidade na Etapa 6 |
| 7 | Clipboard no Android/Web | Copiar/colar falha | `DisplayServer.clipboard_set/get` (suportado Godot 4 Android/PC); sempre oferecer `TextEdit` selecionável como fallback manual |
| 8 | `Game` estática vazando entre sessões (`sandbox_def` velha) | Teste abre fase errada | Consumir/limpar flag ao sair do teste; rascunho com id; teste de ida-volta |
| 9 | Performance do editor (416 sprites) | Lento no mobile | Desenhar grade com `draw_rect`/atlas simples + só sprites de preview; sem física no editor (sem `StaticBody2D`) |
| 10 | Assets ausentes travarem cronograma | Placeholder improvisado | **Parar e pedir** (§11); nunca commitar placeholder como final |

---

## 15. Garantias de preservação das fases procedurais

1. **Arquivos proibidos de diff funcional:** `components/level/grid/grid_level_generator.gd`, `grid_state.gd`, `grid_validator.gd` (só leitura), `fast_level_generator.gd`, `level_builder.gd`, `material_rules.gd`, `difficulty_table.gd`, `ammo_balancer.gd`, `cannon.gd`, `bullet.gd`, `target.gd`, `obstacles/*`, `barrier.gd`, `floor/*`, `structure/*`, `camera/game_camera.gd`, `save/save_manager.gd`, `settings/settings_manager.gd`. Verificação: `git diff --name-only` na Etapa 8 deve listar **apenas** `screens/game.gd`, `screens/levels.gd/tscn`, `hud.gd`, `game_popup.gd` (+ novos).
2. **Comportamento procedural bit-identico:** bateria de dumps `(seed 1..30, levels 1..30)` comparados antes/depois; `fallback_used`/`ultimate` inalterados.
3. **Separação de estado:** `save.json`/`settings.json` nunca escritos pelo Sandbox (store próprio); `seed_for_level` e `+1/fase` intocados; `requested_level/return_scene` coexistindo com `sandbox_*` sem colisão.
4. **Física única:** nenhum parâmetro (`BULLET_SPEED`, gravidade 980, `PASS_RETAIN 0.85`, `HIGH_ARC_MIN_ANGLE 45`, `MAX_BOUNCES 4`, `CONTACT_EPSILON`, materiais, `sky_rect/ceiling`) duplicado ou ajustado para o Sandbox — o teste usa os mesmos Nodes e constantes via `LevelBuilder`.
5. **Revisão final obrigatória:** antes do merge, `git status` + `git diff` revisados arquivo a arquivo contra esta seção; qualquer alteração fora do §9 aborta o merge.

---

## Apêndice A — Arquivos investigados (rastreabilidade)

- `project.godot`, `export_presets.cfg` (Android, sem internet), `README.md`
- `screens/game.gd`, `game.tscn`, `levels.gd`, `levels.tscn`, `home.tscn`, `settings.gd/tscn`, `intro.gd/tscn`
- `components/level/{level_definition,obstacle_definition,target_definition,floor_definition,structure_definition,material_rules,level_builder,fast_level_generator,difficulty_table,difficulty_config,ammo_balancer,procedural_level_generator,solution_record}.gd`
- `components/level/grid/{grid_state,grid_level_generator,grid_validator}.gd`
- `components/{cannon/cannon.gd,bullet/bullet.gd,target/target.gd,obstacles/obstacle.gd,obstacles/glass/*,obstacles/stone/*,obstacles/metal/*,barrier/barrier.gd,floor/floor.tscn,structure/Structure.tscn,camera/game_camera.gd,hud/hud.gd+tscn,game-popup/game_popup.gd,power-slider/*,fire-button/*,pause-button/*,level-map/level_map.gd+level_node.gd+level_track.gd,cannon-controller/cannon_controller.gd,save/save_manager.gd,settings/settings_manager.gd,background-music/*,interface-sound/*,impact-sound/*,impact-text/*,trajectory-line/*}`
- `docs/{GDD.md,PRD.md,Levels.md,design/*}`, `guide/Guide1.tscn`, `Guide2.tscn`, `assets/sprite/*`, `assets/audio/*`, `assets/font/*`

**Hipóteses marcadas no texto** (confirmar na implementação sem mudar o plano): `base_shot_speed` efetivo Cannon×def (§2.4); física exata do `floor.tscn` (§2.5); usabilidade 26×16 no mobile (§6.3).

---

## Apêndice B — Glossário rápido

- **GridState:** grade lógica discreta (única fonte dimensional via `CELL_SIZE`).
- **LevelDefinition:** fase em dados pronta para montar (procedural ou custom).
- **LevelBuilder:** monta a def em Nodes jogáveis (não decide nada).
- **Seed procedural:** `int` que regenera fase do gerador (não serve para composição arbitrária).
- **Seed ARC1:** texto autossuficiente do Sandbox (RLE+base64url+crc, offline).
- **Hard/soft:** erros que bloqueiam o Teste vs. avisos que só alertam.
