# AGENTS.md — Arc-Impact

> Fonte central de contexto para agentes de IA. O código é a fonte da verdade; este arquivo evita redescoberta. Não transformar hipótese em regra.

## 1. Identificação do projeto

| Item | Valor |
|---|---|
| Nome | Arc Impact (`config/name="Arc Impact"`) |
| Gênero | Puzzle physics 2D casual — canhão neon, ricochete, alvo lateral |
| Engine | Godot 4.8 (Mobile renderer, `renderer/rendering_method="mobile"`) |
| Linguagem | GDScript (tipagem estática onde há `class_name`) |
| Cena principal | `res://screens/intro.tscn` (`uid://0qog4exrubh7`) → vai para `home.tscn` ao fim da animação |
| Viewport | 1280×720, `stretch=canvas_items`, `aspect=expand` |
| Plataforma | Android (`export_presets.cfg` preset `Arc-Impact` → `./build/Arc-Impact.apk`, `arm64-v8a`, pacote `com.arvenis.arcimpact`); PC/Web previstos no GDD mas sem preset ativo |
| Física 3D | `Jolt Physics` (2D usa GodotPhysics2D padrão + CCD manual em `bullet.gd`) |

Características: fases procedurais infinitas (grade discreta), 1–4 tiros/fase, 3 materiais (vidro/pedra/metal) + espinho letal indestrutível (fase ≥15), alvo buraco-negro com captura magnética, editor Sandbox offline com seeds `ARC1`, persistência local `user://*.json`.

Docs de design (leitura sob demanda, não re-ler sempre): `docs/GDD.md`, `docs/PRD.md`, `docs/Levels.md`, `docs/PLAN.md` (Sandbox), `docs/SANDBOX.md` (guia do jogador).

## 2. Ambiente e ferramentas (NÃO PESQUISAR — usar direto)

Windows. Godot **4.8 stable (Steam)** em `C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\`.

| Executável | Uso |
|---|---|
| `C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe` | Editor visual + TODA automação: validação, headless, testes, export |

Regras:

- Nunca rodar `where godot`, `Get-Command`, nem busca recursiva no disco.
- Se falhar, investigar o erro — não assumir que o caminho mudou. (Em 22/12/2026 a Godot antiga em `Documents\Godot` foi removida e instalada a 4.8 via Steam; se o projeto falhar com "caminho não encontrado", procurar em `steamapps\common\Godot Engine\`.)

Comandos (executar na raiz `C:\Users\zidan\projects\Arc-Impact`):

⚠️ Só existe o exe GUI (sem variante `console` nesta instalação) — para automação redirecione a saída via `cmd /c` (o `>` do PowerShell não captura a saída do exe GUI) e leia `$LASTEXITCODE`:

```powershell
$GODOT = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
cmd /c "`"$GODOT`" --headless --path . --check-only --script res://x.gd > $env:TEMP\out.txt 2>&1"; $LASTEXITCODE; Get-Content $env:TEMP\out.txt
```

```powershell
$GODOT = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"

# Editor visual
& $GODOT --path "."

# Import / validação headless (sempre antes de concluir)
& $GODOT --headless --path "." --editor --quit

# Rodar o jogo headless por N frames (smoke test)
& $GODOT --headless --path "." --quit-after 300

# Rodar cena específica headless
& $GODOT --headless --path "." res://screens/game.tscn --quit-after 300

# Checagem de sintaxe de um script
& $GODOT --headless --check-only --script res://components/gameplay/bullet/bullet.gd

# Export Android (requer templates + keystore já configurados)
# IMPORTANTE: o preset usa "Use Gradle Build" (plugin v2 ArcShare). Antes do
# 1º export, `res://android/build` precisa existir (menu do editor
# "Install Android Build Template", ou descompactar android_source.zip do
# diretório de templates para res://android/build + gravar res://android/.build_version
# = "<versão>.stable" e res://android/build/.gdignore vazio). 1ª execução baixa
# Gradle/AGP/NDK via rede; o build fica em android/build/build/.
# ⚠️ A Godot Steam guarda os dados em <Godot>/editor_data/ (export_templates/4.8.stable,
# android-sdk, keystores/debug.keystore, editor_settings-4.8.tres) — NÃO em
# %APPDATA%\Godot, que fica defasado e sem Android SDK/keystore.
# res://android/build está no template 4.8.stable (reinstalado em 23/12/2026).
# Export falhou com "Unable to set up Android build directory" quando
# android/.build_version não batia com a versão do editor → reinstalar o build
# template. NDK 29 não está instalado, mas o build não compila código nativo
# (só usa godot-lib.*.aar pré-compilado) e passa sem ele.
# Validar assinatura com apksigner.bat verify --print-certs (build-tools 36.1.0 do
# SDK Steam); `keytool -jarfile` não serve porque o APK é assinado só em v2.
& $GODOT --headless --path "." --export-release "Arc-Impact" ./build/Arc-Impact.apk
```

## 3. Estrutura do projeto

```
screens/            Telas jogáveis (game, home, levels, settings, intro, custom_levels, sandbox_editor)
screens/tests/      Probes de navegação/ciclo do editor e véu de entrada
components/         Domínios reutilizáveis em 5 categorias por responsabilidade: gameplay/ environment/ audio/ systems/ ui/ (botões em ui/buttons/)
components/*/*/tests/ Probes unitários do domínio (física, spawn, save, grid, câmera, som, moedas)
components/systems/wallet/ CoinWallet — regras + saldo de moedas (user://wallet.json), estático
components/systems/powerups/ PowerUpCatalog + PowerUpStore (user://powerups.json) + PowerUpPurchase — estáticos
components/ui/wallet/ WalletControl (cápsula de saldo: contexto MENU x REWARD) + CoinFlight (voo de moedas no popup de vitória)
components/ui/powerups/ PowerUpPanel + PowerUpSlot — painel expansível de PowerUps no HUD
components/ui/shop/ PowerUpCard — card de compra na aba POWER-UPS da loja
addons/arc_share/    Plugin Android v2 "ArcShare" (export_plugin.gd + AAR em bin/ + fonte Gradle em android_library/)
android/             Build template do Godot (gitignored — precisa estar instalado antes do export Android)
assets/             sprite/ audio/ font/ image/ (NUNCA criar placeholder silencioso — ver §9)
guide/              Guide1.tscn, Guide2.tscn — REFERÊNCIA visual, nunca copiar/instanciar
docs/               GDD, PRD, Levels, PLAN, SANDBOX
tests/probes/       Sondas temporárias (`_probe_*.gd` + `.uid`) — ignorar, não deletar sem pedir, não referenciar em código novo
build/              Artefatos de export (APKs) — gitignored
.godot/             Cache do editor — não tocar
```

| Diretório | Responsabilidade |
|---|---|
| `screens/game.gd|tscn` | Orquestração da partida (único fluxo real; `cannon-controller/` é harness legado, não usar como referência) |
| `components/systems/level/` | Dados + geração: `LevelDefinition`, `GridState`, `GridLevelGenerator`, `FastLevelGenerator` (fachada), `LevelBuilder`, `GridValidator`, `DifficultyTable/Config`, `AmmoBalancer`, `MaterialRules` |
| `components/systems/sandbox/` | `CustomLevel`, `CustomLevelStore`, `CustomSeedCodec`, `SandboxValidator`, `SandboxEditorState`, `SandboxGridView`, `SandboxToolButton` |
| `components/systems/share/` | `SeedSharer` (estático): cópia da seed + Sharesheet nativa Android via singleton `ArcShare`; mensagem de desafio |
| `components/systems/save/`, `components/systems/settings/` | `SaveManager` (`user://save.json`), `SettingsManager` (`user://settings.json`) — estáticos, sem Nodes |
| `components/systems/score/` | `ScoreProgressStore` (`user://score_progress.json`): melhor score/estrelas por fase; `ScoreTracker/Profile/Result` fecham a pontuação na vitória |
| `components/systems/wallet/` | `CoinWallet` (estático): único leitor/escritor de moedas — regras de recompensa, saldo + histórico em `user://wallet.json`, migração e `spend()` |
| `components/systems/powerups/` | `PowerUpCatalog` (defs declarativas: nome/descrição/preço/ícone, `ids()` limita a `MAX_VISIBLE=5`), `PowerUpStore` (estático: inventário em `user://powerups.json`, add/consume/counts), `PowerUpPurchase` (transação `buy`: spend → add → credit) |
| `components/ui/powerups/` | `PowerUpPanel` (expand/collapse animado, slots do catálogo, `set_activated`/`reset`) + `PowerUpSlot` (estado zerado/usado) |
| `components/ui/shop/` | `PowerUpCard` (card da loja: preço/contagem/disabilita por saldo, sinal `buy_pressed`, hint "Moedas insuficientes") |
| `components/gameplay/` | `cannon/`, `bullet/`, `obstacles/`, `target/`, `trajectory-line/`, `impact-text/`, `camera/` (`GameCamera` pan/zoom com limites dinâmicos), `cannon-controller/` (harness legado) — mecânica + física |
| `components/environment/` | `background/`, `floor/`, `structure/`, `barrier/` — cenário estático da fase |
| `components/audio/` | `background-music/`, `impact-sound/`, `interface-sound/` — gerenciadores de áudio |
| `components/ui/` | `hud/`, `game-popup/`, `level-map/`, `power-slider/`, `wallet/` (`WalletControl`, `CoinFlight`) + `buttons/` (`custom`, `fire`, `levels`, `pause`, `play`, `reset`, `settings`) — interface |

Autoloads (`project.godot` — não adicionar novos sem justificativa):

| Nome | Script |
|---|---|
| `BackgroundMusic` | `res://components/audio/background-music/background_music_manager.gd` |
| `InterfaceSounds` | `res://components/audio/interface-sound/interface_sound_manager.gd` |

Singletons por cena (acessados via `.current`, nulos fora da cena): `ImpactSoundManager.current`, `ImpactTextManager.current`.

## 4. Arquitetura e fluxo principal

Pipeline de fase (dados puros → Nodes):

```
GridState (grade lógica) → GridLevelGenerator → LevelDefinition → LevelBuilder.build() → Nodes
                                ↑ FastLevelGenerator (fachada que preserva API p/ game.gd)
```

- `GridState`: matriz `cols×rows` (`RESOLUTION=2`, `CELL_SIZE=64`, `BASE_CELL_SIZE=128`, área `1280×720`). Fonte única dimensional. `world_pos()`/`cell_of()` são os únicos conversores lógica↔física.
- `LevelDefinition` (`GENERATOR_VERSION=3`): `seed, level_number, ammo, cannon_position/scale, angle_min/max, power_min/max, base_shot_speed=2000, play_bounds/world_bounds, target, obstacles, floors, structures, composition_tags`. `to_dict/from_dict` com compat v1.
- `LevelBuilder`: só concretiza. Limpa grupo `level_spawned`, espera 1 `physics_frame`, instancia por `MaterialRules.scene_for()`. Retorna `cannon_position/scale` para `game.gd` aplicar.
- `MaterialRules`: fonte única de materiais, cenas, tamanhos-base e `target_scale()`.

Fluxo `screens/game.gd` (máquina `LoadState`):

```
COVERING (véu opaco) → GENERATING (FastLevelGenerator.generate) → BUILDING (builder.build)
→ PREWARMING (BulletTrail.prewarm p/ compilar pipeline de luz) → REVEALING → READY → (FAILED em erro)
```

Pontos-chave:

- `static requested_level` + `static return_scene`: estado de sessão que sobrevive à troca de cena. `levels.gd` define, `game.gd` consome e zera.
- `static sandbox_mode/sandbox_def/sandbox_name/sandbox_return_scene/sandbox_editor_id`: branch isolado do Sandbox — pula o gerador, monta `sandbox_def` direto.
- `TRANSIENT_GROUPS = ["bullets","bullet_trails","shards","impact_texts"]`: limpeza obrigatória antes de cada `build`.
- Grupos de ciclo de vida: `level_spawned` (tudo da fase), `world_boundary` (contorno).
- `_cull_fallen_bullets()`: bala abaixo de `barrier_rect().end.y + 300` é descartada (base aberta, sem parede embaixo).
- Fim: vitória via `target_hit`; derrota quando `ammo==0` e sem balas por `END_DELAY=8s` (ou timeout).

Comunicação: sinais (`target_hit`, `level_initialized`, `pause_pressed`, `home/retry/next/levels_pressed`), nunca chamada direta entre domínios distantes. `SettingsManager.angle_input/aim_delta_arc` é o único ponto que interpreta entrada de mira.

## 5. Mecânicas e sistemas (só o que o código confirma)

### 5.1 Canhão, mira, disparo

| Item | Valor (código) |
|---|---|
| Ângulo | `-20°..83°` (`cannon.gd` exports; `LevelDefinition` espelha) |
| Sensibilidade | `rotation_sensitivity=0.5` |
| Força | `power_min=0.3`, `power_max=1.0` (`power_slider`); `base_shot_speed=2000` na def |
| `MUZZLE_OFFSET` | `(360,-48)` fora das paredes do cano; `CANNON_SCALE=(0.32,0.32)`; `FOOT_DROP=400` |
| Trajetória | `TrajectoryLine`: `preview_time=0.35`, `time_step=1/60`, `max_distance=400`, 7 pontos (só início do arco) |
| Cooldown | `FireButton`: `COOLDOWN_DURATION=2.0s`, só inicia em disparo aceito; `reset_cooldown()` por fase |
| Gesto | Botão esquerdo/toque arrasta mira; botão direito/meio ou 2 dedos = pan; roda/pinça/`+/-` = zoom; `R`/duplo-clique = reenquadrar; `WorldHitArea` (imune à câmera) define a área válida |

Atenção: `cannon.tscn` tem `base_shot_speed=1000` legado; o valor efetivo da fase vem da `LevelDefinition` (2000) + solver. Não "corrigir" um sem medir o outro.

### 5.2 Projétil (`bullet.gd`) — NÃO simplificar

- `RigidBody2D`, `CircleShape2D r=57.717 × escala do canhão` (`apply_cannon_scale` duplica o shape por instância), `collision_layer=2, mask=3`.
- CCD manual obrigatório (GodotPhysics2D medido como inerte aqui): `cast_motion` + sonda `_probe_solids` + raio `intersect_ray` com `collide_with_areas=true`, até `CCD_MAX_CONTACTS=3`/tick.
- Roteador único `_route_hit()` com dedup `_notified_ids` + dedup por frame p/ texto/SFX. Vidro tem caminho próprio via `HitBox.body_entered → route_external_hit()`.
- Espinho: detecção em 2 vias (raio de `_swept_check` → ramo Area2D do `_route_hit`, + `HitBox.body_entered → route_external_hit` p/ rasante). Guards `if is_broken: return` após `_swept_check` e `break` após `_route_contact_hits` (evita rotear após a bala já morrer). `_impact_material` mapeia `SpikeObstacle → KIND_METAL`. A raiz do espinho não tem shape ⇒ o CCD (`_sweep_against_solids`) não a enxerga ⇒ sem ricochete/pontuação.
- Shards (layer 8) e `Target` (sem shape) são ignorados pelo roteador — guarda intencional.

### 5.3 Materiais (vale o código, não o PRD)

| Kind (`ObstacleDefinition`) | HP | Comportamento real |
|---|---|---|
| `glass` (vidro, `Area2D HitBox` atravessável) | 1 | Destroi, `linear_velocity *= 0.85`, projétil atravessa; spawna shards (`call_deferred`) |
| `stone` (pedra, `bounce=1.0/friction=0`) | 2 | 1º hit racha (rebote parcial do motor); 2º hit destrói, atravessa com `*=0.85`, reaplica velocidade após 2 `physics_frame` |
| `metal` (metal, `bounce=1.0/friction=0`) | ∞ (`INF_HP=-1`) | `on_hit_completed = pass` — ricochete pleno do motor, sem atenuação em código |
| `spike` (espinho, `SpikeObstacle` — hazard letal) | ∞ (`INF_HP=-1`) | Raiz `StaticBody2D` **sem shape** (nunca ricocheteia/n pontua); 5 `CollisionPolygon2D` triangulares (só as pontas) numa `HitBox` Area2D; `hit()` chama `del_bullet()` — bala aniquilada, espinho indestrutível, sem shards/`notify_destroyed`. Feedback mapeado como `metal` |
| `floor` | — | `bounce=0.7/friction=0` — ricochete parcial |
| `Barrier`/topo (`world_boundary`) | — | `bounce=1.0/friction=0`, `hit()` no-op; feedback mapeado como `metal` |

Divergências PRD RN-04 já resolvidas no código: pedra usa `0.85` (não 0.70); metal usa `1.0` (não 0.95). Não "alinhar ao PRD" sem ordem explícita.

### 5.4 Alvo (`target.gd`)

Sem `CollisionShape2D` (bala atravessa). Duas `Area2D` (mask só balas): `GravityArea` (r=305×escala, `PULL_RATE=30`, `MIN_PULL_SPEED=300` — entrar = captura garantida) curva `linear_velocity`; `AbsorptionArea` emite `target_hit` + `del_bullet()`. Anéis giram em `_process` (`SPIN_SPEED=1.0`).

### 5.5 Geração procedural

- Determinística: RNG `hash(seed, GENERATOR_VERSION, level)`; mesma `(seed, versão, fase)` = mesma fase.
- `FastLevelGenerator.generate(seed, level)`: até `MAX_ATTEMPTS=30`, `TIME_BUDGET_MS=250`; retorna `{def, candidates, sims, ms, score, fallback_used, ultimate, log}`. Fallback `_ultimate_grid()` (barreira de vidro mínima) se tudo falhar.
- Bandas (`DifficultyTable`): 1–3 (só vidro, tiro direto), 4–6 (vidro+pedra), 7–10 (+metal raro), 11–15 (metal bloqueia reta, ≥1 ricochete), 16–20/endgame (≥2 ricochetes). Fases >20 reusam a banda mais dura. **Espinhos (`spike_count: Vector2i`, separado dos ricochetes)**: (0,0) até a fase 14, 15→(1,1), 16–18→(1,2), 19–20/endgame→(2,3) — **nunca antes da fase 15**; `DifficultyConfig.to_dict/from_dict` com default (0,0) p/ dicts legados. A faixa 11–14 preserva os valores antigos p/ fases ≤14 serem bit-idênticas.
- Espinhos (`GridLevelGenerator._add_spikes`, chamado POR ÚLTIMO em `generate`): sortea `randi_range(want.x,want.y)`, enumera lugares válidos (`_spike_spots`: base em FLOOR/STONE/METAL/STRUCTURE + ápice vazio + fora do muzzle) e sortea um; sem lugar ⇒ para (nunca força posição flutuante). `tip = cell + dir` / `base = cell - dir` casa com `GridState.spike_base_offset` (validador). `sample_arcs` aborta na célula de espinho (trata como letal total — conservador). `AmmoBalancer.complexity` +1 se espinho cruza a reta direta.
- Munição (`AmmoBalancer`): `clamp(patamar + complexidade, 1, 4)` — complexidade = `(min_cost-1)` +1 se metal cruza a reta, +1 se espinho cruza a reta. Invariante: `ammo >= min_cost`.
- Espacial (`GridValidator` + `docs/Levels.md`): canhão nas 4 colunas-base da esquerda apoiado no Floor com 2 células livres à frente; alvo à direita fora do Floor e longe (Manhattan ≥5 base); obstáculos/structures conectados ao Floor (BFS); Floor base contínuo; sem flutuantes.
- Contorno (`LevelBuilder`): laterais `Barrier` visíveis afastadas `BARRIER_FLOOR_GAP_CELLS=5` células; topo invisível em `max_apex_lift = v²/2g + 366 + 500` (nenhum arco válido alcança); base aberta.

### 5.6 Câmera, HUD, popup, áudio

- `GameCamera`: filha de `World`; `set_bounds(world_bounds)`, `set_view_area(WorldHitArea)` (desconta coluna 200px da UI); zoom `0.5–2.0` com `zoom_min_effective` dinâmico (nunca mostra vazio); clamp estrito à fase.
- HUD: `set_level(int)` / `set_custom_title(str)` (sandbox esconde Score); `set_ammo(total,left)`.
- Popup: `show_victory`, `show_defeat_popup`, `show_pause_popup`, `show_sandbox_popup` ("VITÓRIA (TESTE)", sem Próxima). Pause: `get_tree().paused=true`, `PROCESS_MODE_ALWAYS`.
- Áudio: música `Music` bus (`default_bus_layout.tres`), `VOLUME_DB=-6.0`, loop em runtime; SFX no Master; volumes via `SettingsManager` (`apply_audio`, `level_to_db_gain`).

### 5.7 Persistência (6 arquivos separados — nunca misturar)

| Arquivo | Dono | Conteúdo |
|---|---|---|
| `user://save.json` | `SaveManager` | `{version, level, seed}` — só avança, nunca regride; escrita atômica tmp+bak+rename; `seed_for_level = base_seed + (level-base_level)`; `reset_progress()` zera p/ fase 1 |
| `user://settings.json` | `SettingsManager` | `{music_volume, sfx_volume 0..100, invert_y, control_type 0=vertical/1=horizontal/2=arco}` — sobrevive ao reset |
| `user://custom_levels.json` | `CustomLevelStore` | `{version, levels:[...]}` — máx 50 fases; mesmo protocolo atômico |
| `user://score_progress.json` | `ScoreProgressStore` | `{version, levels: {"<level>": {best_score, best_stars}}}` — monotônico por campo (`maxi`), grava só com mudança real |
| `user://wallet.json` | `CoinWallet` | `{version, coins, levels: {"<level>": {stars, coins}}}` — saldo e histórico gravados juntos na mesma escrita atômica; invariante `coins == Σ levels[*].coins` |
| `user://powerups.json` | `PowerUpStore` | `{version, powerups: {"<id>": n}}` — inventário de PowerUps; mesmo protocolo atômico; **reset da home NÃO zera** (compras são permanentes) |

Reset da home (`reset_button.gd`) zera os **3 domínios de progresso**: `save.json`, `score_progress.json` e `wallet.json` (`settings.json` e `powerups.json` sobrevivem).

Sandbox nunca escreve em `save.json`/`settings.json`/`score_progress.json`/`wallet.json`/`powerups.json`; vitória sandbox não avança campanha nem aparece no mapa.

### 5.8 Sandbox / níveis personalizados

- Grade fixa MVP **26×16**; ferramentas: canhão/alvo (únicos — pintar move), floor, vidro, pedra, metal, viga/structure (só visual, sem colisão, igual ao procedural), borracha, **espinho (4 orientações — pintar sobre espinho existente ROTACIONA 90°)**.
- `SandboxValidator.validate(grid, ammo)`: hard bloqueia Testar (1 canhão zona esquerda + apoio + frente livre; 1 alvo fora do Floor e longe; base contínua; **espinho ancorado — `ERR_SPIKE_UNANCHORED` se a base não está em FLOOR/STONE/METAL/STRUCTURE, `ERR_SPIKE_BLOCKED` se o ápice está ocupado**); soft só avisa (flutuante, isolada, trivial, impossível). Ambos em `HARD_ERRORS`.
- **Validação no editor é em 2 camadas (perf Android)**: `sandbox_editor.gd` roda por mudança de célula só `validate_hard()` (estrutural, ~0,2ms — mesma `ok`/mensagem do Testar) e agenda `_revalidate_full()` (o `validate()` completo com `sample_arcs`, ~19,5ms desktop/×3 no celular) com debounce `SOFT_REVALIDATE_DELAY=0,5s` via `_process`; o sufixo "(N aviso(s))" só aparece quando o full roda. `_on_test_pressed` usa `validate_hard` (idêntico ao `validate` para o botão). Motivo: `_revalidate` rodava no handler de toque a cada célula pintada e travava o Android. Não reintroduzir `SandboxValidator.validate` completo no caminho de input.
- `CustomLevel.to_level_definition()`: constrói def sem RNG (`level_number=0`, tags `[custom,sandbox]`, alvo rotação 0).
- Seeds `ARC1.<base64url>.<crc>`: RLE de células + dims-base + ammo + checksum; `CustomSeedCodec.encode/decode`; limite 2048 chars; `decode` já valida hard.
- Compartilhar (Android): `SeedSharer.share()` copia a seed (`DisplayServer.clipboard_set`) e abre a Sharesheet nativa pelo singleton v2 `ArcShare` (`addons/arc_share`, exige preset "Use Gradle Build" + build template `android/`); fora do Android o fallback é só a cópia. `CustomSeedCodec.extract_seed()` localiza o `ARC1.…` na mensagem colada na importação. **Deep links/App Links NÃO foram implementados**: exigiriam domínio verificado + hospedagem de `assetlinks.json` (infraestrutura alheia ao jogo) — decisão registrada: alternativa textual (a seed vai dentro da própria mensagem). Não re-investigar isso.
- Fluxo: `levels → custom_levels (lista) → sandbox_editor ⇄ game-sandbox`; retorno preserva rascunho (`SandboxEditorState` + autosave com debounce). Exclusão em 2 toques.

### 5.9 Moedas (carteira)

- **Concessão só na vitória da campanha**, em `game.gd::_on_target_hit` logo após `record_best`: `CoinWallet.claim_victory(level, stars)` paga apenas conquistas **inéditas** (base + deltas de estrelas ainda não reivindicados). Derrota e sandbox pagam 0.
- Tabela: `BASE_COINS=5` (1ª conclusão) + `STAR_COINS = [10, 15, 20]` por estrela nova → máx. **50/fase**. Idempotente: repetir a mesma vitória devolve 0. `stars == -1` (sem estrelas) faz clamp p/ 0 → só a base.
- Persistência e regras **só** em `CoinWallet` (estático, `user://wallet.json`): saldo + histórico na mesma escrita atômica; falha de escrita ⇒ rollback lógico ⇒ devolve 0 (re-tentado na próxima vitória, nunca duplica). UI nunca altera saldo — apenas lê `balance()`.
- **Migração**: 1ª leitura sem `wallet.json` semeia `levels` a partir de `score_progress.json` (`stars = best_stars`, `coins = 0`) — sem windfall retroativo, idempotente.
- UI: `WalletControl` = **cápsula (pill)** branca com contorno escuro, ícone + saldo, no **canto superior-direito** (margem −76 px da direita p/ não colidir com pause/settings em y 25..75; topo em 24) — mesma cena em `home.tscn` e `game.tscn`. `CoinFlight` (pool fixo de 8 sprites, `PROCESS_MODE_ALWAYS`, `MOUSE_FILTER_IGNORE`) voa do popup p/ a cápsula quando `star_animation_finished` dispara.
- **Visibilidade por contexto centralizada no `WalletControl`** (`@export reward_only`): menu (home) = sempre visível; partida (`game.tscn` seta `reward_only = true`) = nasce **oculta** e só aparece na concessão. `game.gd` pluga 3 chamadas no fluxo da vitória: `play_reward_granted(granted)` (mostra + contagem até o novo total, só se `granted > 0`), `complete_reward()` em `CoinFlight.arrived` (refresh + pop + saída automática após `hide_delay`) e `cancel_reward()` em `popup_hidden` (interrupção esconde na hora). Nenhum `visible` espalhado. Botão "+": nó existe mas oculto (`show_add_button = false`, sinal `add_pressed` pronto p/ loja futura).
- `spend(amount)` existe p/ loja futura (nenhum chamador hoje); `CoinWallet.reset()` é chamado pelo botão Reset.

### 5.10 PowerUps (Resistência / Indestrutível)

- **Catálogo declarativo** (`PowerUpCatalog`): `DEFINITIONS` = nome, descrição, preço (50) e ícone; novo PowerUp = 1 entrada (slots do painel e cards da loja montam por `ids()`, limitado a `MAX_VISIBLE=5`). Nenhuma cena precisa ser reconstruída.
- **Inventário** (`PowerUpStore`, estático, `user://powerups.json`): `add/consume/counts`; escrita atômica mesmo protocolo dos demais stores; `consume` com estoque insuficiente = `false` sem mudança. O store não conhece catálogo nem moedas.
- **Compra** (`PowerUpPurchase.buy(id)` — D4): valida preço + saldo → `CoinWallet.spend` → `PowerUpStore.add`; se o `add` falha, `CoinWallet.credit` estorna — invariante "nunca item sem débito, nunca débito sem item".
- **Efeito** (`bullet.gd::enable_resistance()`): idempotente, troca o sprite para `assets/sprite/powerups/indestructible/ball.png` (escala compensada pela razão de texturas) e faz `del_bullet(lethal=true)` não matar (vitória/limpeza continuam matando com `lethal=false`).
- **Ativação (fluxo 4.1 em `game.gd::_on_powerup_activated`)** — 6 guards antes do consumo: (1) sandbox retorna; (2) `load_state != READY`/`_loading`/pausa retorna; (3) `game_over`/`won` retorna; (4) `_powerup_resistance_active` já true retorna (anti-duplicação); (5) `PowerUpStore.consume` false ⇒ só `refresh()` do painel; (6) só então liga a flag, protege balas existentes (`_apply_resistance`) e marca o slot "usado". Disparos novos herdam via hook `_on_bullet_fired`.
- **Ciclo de vida (D5/D10)**: `_powerup_resistance_active` é **variável de instância** (nunca static); `_reset_powerup_state()` roda em `load_level`/`_reload_sandbox`/`_fail_load` — retry/next/derrota/vitória **não reembolsam** e não consomem; o jogador pode ativar de novo na nova tentativa com OUTRA unidade.
- **Fase personalizada (D6, 2 camadas)**: `_mount_def` esconde o painel (`hud.set_powerup_panel_visible(not is_sandbox)`) e o handler tem a guarda 1 — inventário intocado por construção.
- **UI**: `PowerUpPanel` no HUD (canto superior esquerdo, (24,20); `Info` deslocado p/ 76..206), expand/collapse animado (Body clip 0↔largura da Row), raiz `MOUSE_FILTER_IGNORE` e botões `STOP` (a mira não vaza). Loja: aba POWER-UPS alterna `empty_state`/`PowerUpList`; `PowerUpCard` emite `buy_pressed(id)` — **a transação mora em `shop.gd`** (componente apresenta, tela valida); COMPRAR usa `disabled` real quando `balance < price`, hint "Moedas insuficientes" só se `buy()` retornar false.
- Reset da home **não** zera `powerups.json` (compras são permanentes).

## 6. Convenções de desenvolvimento

- `class_name` em managers e dados (`Bullet`, `Cannon`, `Target`, `Obstacle`, `GridState`, `MaterialRules`, `SaveManager`, `SettingsManager`, `CustomLevel*`, `GameCamera`...). Telas (`game.gd`, `levels.gd`) sem `class_name`, referenciadas por `preload`.
- Managers estáticos `RefCounted` (save/settings/score/wallet/geradores/validadores/codec): sem Nodes, sem RNG global (RNG com seed explícita), funções puras onde possível. Nenhuma outra parte lê os `.json` diretamente.
- Comentários em PT-BR explicando "porquê" (física, workarounds Windows, CCD). Preservar esses comentários ao editar.
- Cenas via `preload` em constantes (`TARGET_SCENE`, `FLOOR_SCENE`, `BARRIER_SCENE`...); `MaterialRules.scene_for/base_size` é a fonte única — não hard-codar paths/tamanhos fora dela.
- `GridState.CELL_SIZE` / `cell_scale_for()` é a única fonte dimensional — nunca pixel fixo para elementos de fase.
- Sinais para eventos (`target_hit`, `power_changed`, `level_selected`...); conectar no `_ready`, desconfiar de conexão duplicada.
- Grupos: `bullets`, `bullet_trails`, `shards`, `impact_texts`, `level_spawned`, `world_boundary`. Novo transitório de fase deve entrar em `TRANSIENT_GROUPS`.
- Física: prefira reproduzir resposta do motor (`_apply_solid_bounce`: restituição `max`, atrito geométrico) a inventar fórmula; não tocar `Bullet` (CCD + dedup + rota vidro) sem reproduzir o bug em probe primeiro.
- Escala de `RigidBody2D`: sempre duplicar o shape por instância (recurso `.tscn` é compartilhado) — padrão `apply_cannon_scale` / `_fit_shard_*`.
- `add_child` de corpo físico dentro de callback de física: snapshot + `call_deferred` (padrão shards).
- Assets: regra inegociável — faltou sprite/ícone/som, **parar e pedir ao usuário**; sem placeholder silencioso.
- **Commits (Conventional Commits, em inglês):** `type(scope): descrição` — tipo minúsculo, escopo curto, frase no imperativo sem ponto final. Tipos usados no repo: `feat`, `fix`, `chore`, `docs`, `test`, `refactor`, `style`. Escopos comuns: `shop`, `home`, `wallet`, `ui`, `game`, `assets`, `probes`, `sandbox`, `agents`, `plan`. Mudança multiarquivo: corpo em bullets (inglês) listando os grupos. Um commit por mudança coerente (código + probes/docs dessa mudança juntos). Ex.: `fix(shop): repoint store button sprites to moved assets`.

## 7. Testes e validação

Probes existentes (não apagar): `components/*/*/tests/*_test.gd`, `components/*/*/tests/*_probe.gd`, `screens/tests/*.gd`, `tests/probes/_probe_*.gd`.

Regressões conhecidas pré-existentes (verificadas com `git stash` + rerun — não são deste ambiente nem do trabalho atual): `grid_generator_test` (exit 60, casos de pose do canhão), `builder_test` (exit 1, "céu desalinhado"), `material_rules_test` (exit 1, 3 checks), `stone_impact_test` (exit 1, "metal centro 2000 px/s => 2 hits"), `impact_sound_test` (exit 2: glass não inicia no transiente + floor spam no repouso — confirmados no worktree base `e376921`), aviso `Structure.tscn` UID inválido. Ao ver esses falharem, confirmar com stash/worktree do base antes de investigar como regressão.

Antes de concluir qualquer tarefa:

1. `--headless --editor --quit` (import limpo, sem erros).
2. `--check-only --script` nos arquivos alterados.
3. Smoke headless da cena tocada (`--quit-after 300`).
4. Se mexeu em geração/física/save: rodar probes do domínio (`grid_generator_test`, `builder_test`, `winnability_probe`, `material_rules_test`, `ammo_balance_test`, `save_manager_test`, probes de `bullet/tests/*`).
5. Se mexeu em espinho: `spike_impact_test` (ponta mata em 400/2000/6000 px/s, placa atravessa viva, rasante via `body_entered`, espinho 180° mata subindo, indestrutível 2 tiros sem shards), `_probe_spike_gen` (rampa 0 antes da 15, ancoragem/rotação ≥15), `seed_share_test` (4 orientações no codec/dict/def), `sandbox_hard_path_test` (UNANCHORED/BLOCKED), e conferir que fases 1–14 continuam byte-idênticas (`_probe_spike_baseline` diff vs baseline).
6. Se mexeu em moedas/vitória/UI do popup: `coin_wallet_test`, `score_progress_store_test`, `game_popup_test`, `level_select_test`, `_probe_star_anim`, `_probe_coin_flight`, `_probe_victory_coins` (E2E: vitória → voo → saldo; faz backup/restore dos saves reais), `_probe_wallet_layout`, `_probe_wallet_reward` (estados da cápsula); p/ verificação visual, `_probe_wallet_screenshot` **janelado** (captura home/gameplay/recompensa em PNG no temp).
7. Se mexeu em Sandbox: ciclo criar→testar→editar→retestar→exportar→importar + vitória sandbox sem alterar `save.json`.
8. Se mexeu em PowerUps/loja: `powerup_store_test`, `powerup_purchase_test`, `resistance_test`, `_probe_powerup_panel` (HUD + fluxo 4.1 parcial), `_probe_shop_powerup` (card/compra/bloqueio), `_probe_powerup_flow` (E2E: semear → ativar → balas protegidas → duplicado bloqueado → retry zera → personalizada intacta; faz backup/restore dos saves), `_probe_shop_nav`, smoke `shop.tscn`.
9. Regressão procedural: fases 1–20 + fallback geram igual (`grid_ascii`/`to_dict()` bit-idênticos) quando a mudança não é no gerador.

## 8. Regras para agentes de IA (obrigatórias)

1. Sempre ler o código existente antes de implementar; `docs/` é contexto, código é verdade.
2. Não recriar o que já existe (`MaterialRules`, `GridState`, `LevelBuilder`, `SaveManager`, `SettingsManager`, `ScoreProgressStore`, `CoinWallet`, `GameCamera`, popup/HUD).
3. Não modificar sistemas fora do escopo solicitado.
4. Não alterar mecânicas estabelecidas (tabela §5.3, CCD da bala, captura do alvo, bandas de dificuldade, `CELL_SIZE`, contorno da fase) sem autorização explícita.
5. Preservar compatibilidade cena↔script↔recurso (groups, `class_name`, preloads, `from_dict` com defaults p/ saves antigos).
6. Não substituir implementação existente por versão simplificada sem justificativa medida.
7. Não adicionar dependências, autoloads, pacotes ou assets sem necessidade; faltou asset → parar e pedir.
8. Não tocar em arquivos não relacionados à tarefa (especialmente `project.godot`, `export_presets.cfg`, `default_bus_layout.tres`, saves).
9. Não mudar configurações globais (viewport, stretch, física, buses, layers) sem necessidade.
10. Não declarar concluído sem as validações do §7.
11. Investigar causa raiz (reproduzir em probe, medir) em vez de correção superficial — sobretudo em física/colisão/spawn/CCD.
12. Não repetir pesquisas já documentadas aqui (paths da Godot, comandos, arquitetura, regras de material). Se este arquivo estiver desatualizado, atualize-o em vez de re-investigar toda vez.
13. Ao criar commits, aplicar o padrão do §6 (`type(scope): descrição` em inglês) automaticamente — não pedir o exemplo ao usuário nem perguntar o formato.

## 9. Decisões técnicas (não alterar casualmente)

**Fatos (código):**

- Cena inicial é `intro.tscn`, não `game.tscn`.
- `base_shot_speed` efetivo = 2000 (def/solver); `cannon.tscn` 1000 é legado.
- Vidro = `Area2D` atravessável; pedra/metal/floor = `StaticBody2D` com bounce; structure = só visual (sem colisão v1).
- Alvo captura por área (fuga impossível por construção); corpo visual ≠ área de captura.
- Save só avança; replay de fase antiga é no-op; `seed = base_seed + (level - base_level)`.
- `settings.json` separado e imune ao reset de progresso.
- Sandbox: `level_number=0`, sem escrita em save, sem botão Próxima, grade 26×16, alvo rotação 0, máx 50 fases.

**Convenções:**

- `GridState`/`MaterialRules` como fontes únicas; `FastLevelGenerator` como fachada estável p/ `game.gd`.
- Particionamento hard/soft no `SandboxValidator`; `decode` de seed valida hard.
- Escrita atômica tmp→bak→rename (com `remove` prévio no Windows).

**Restrições:**

- Geração <300ms; 60 FPS em mobile intermediário; APK <150MB.
- Sem multiplayer, sem IAP, sem cloud save (fora de escopo do MVP/PRD).
- Skills locais em `.agents/skills/` (ex.: `godot-physics`, `godot-2d-movement`, `procedural-gen`, `save-systems`, `game-ui-ux`): carregar via skill tool quando a tarefa corresponder.
