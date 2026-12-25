# Plano técnico — PowerUp "Resistência (Indestrutível)"

> **Status:** planejamento — nenhuma fase implementada, nenhum código alterado.
> Este documento é a referência de execução para implementação futura. Ao concluir cada
> fase (implementada, testada e commitada), marcar sua caixa como `[feito]` e registrar o
> hash do commit. Nunca marcar antecipadamente.
>
> Branch atual: `feature/first-powerup`.

---

## 0. Escopo

**Dentro do escopo:**

1. Painel expansível de PowerUps no canto superior esquerdo do HUD (somente 1 item hoje,
   arquitetura preparada para ~5).
2. Efeito Indestrutível: disparos sobrevivem a obstáculos que os destruiriam, durante
   toda a fase, para todos os disparos (existentes e futuros).
3. Compra na loja (aba POWER-UPS) por 50 moedas, com inventário persistido.
4. Bloqueio total de PowerUps em fases personalizadas/sandbox.
5. Testes, regressão e atualização do `AGENTS.md`.

**Fora de escopo:**

- Novos PowerUps além de "Resistência" (apenas preparar a arquitetura).
- Novos assets (usar os existentes; se faltar arte, parar e pedir — regra §9 do AGENTS.md).
- Autoloads novos, mudanças em `project.godot`, `export_presets.cfg`, buses, layers,
  viewport ou física global.
- Laser como obstáculo: **não existe no código** (única menção é `docs/GDD.md:109`,
  ideia futura). Não criar; a solução prevista cobre qualquer destrutor futuro.
- Reembolso/estorno de PowerUp usado, loja de IAP, skins, melhorias.

---

## 1. Diagnóstico da arquitetura atual (fatos verificados no código)

### 1.1 Disparo e destruição do projétil

- `components/gameplay/bullet/bullet.gd` — `class_name Bullet extends RigidBody2D`.
  - Criação: `Cannon.shoot(power)` (`components/gameplay/cannon/cannon.gd:129–180`)
    instancia `bullet.tscn`, adiciona ao grupo `"bullets"`, chama
    `apply_cannon_scale()`, emite `bullet_fired(bullet)` (linha 158) e só então define
    `linear_velocity`.
  - `game.gd:118` já conecta `cannon.bullet_fired → _on_bullet_fired` (usado hoje para
    ligar `ricochet_confirmed` ao score) — **ponto natural para aplicar efeito em disparos
    novos**.
  - **Roteador único** `_route_hit(node, pos)` (`bullet.gd:602–638`): todos os 3 caminhos
    de detecção (raio `_swept_check`, contato CCD `_route_contact_hits`, sinal
    `body_entered` + externo `route_external_hit`) convergem aqui, com dedup
    `_notified_ids`. O roteador **não destrói**: chama `node.call("hit", self, pos)` e o
    obstáculo decide. Feedback (texto+SFX) nasce antes do `hit()`.
  - **Ponto único de destruição**: `del_bullet(shatter=false, impact_position=INF)`
    (`bullet.gd:759–772`) — único escritor de `is_broken` e único `queue_free()` de bala
    viva.
  - **Existe 1 exceção**: `game.gd:_clear_transient_elements()` (`game.gd:400–406`)
    remove o grupo `"bullets"` direto na troca de fase (limpeza, não é destruição).

- **Enumeracão exaustiva de quem chama `del_bullet` (únicos chamadores de produção):**

  | Chamador | Arquivo:linha | Papel | Deve ser bloqueado pela resistência? |
  |---|---|---|---|
  | `SpikeObstacle.hit()` | `obstacles/spike/spike_obstacle.gd:45–57` | **letal** — mata e estilhaça | **Sim** |
  | `Target._absorb()` | `gameplay/target/target.gd:89–93` | **vitória** (emite `target_hit` antes) | Não — senão quebra a condição de vitória |
  | `BulletReturnDetector` | `gameplay/cannon/bullet_return_detector.gd:6–10` | limpeza (bala voltou ao cano) | Não — senão bala presa atrasa a derrota |
  | `game.gd:_cull_fallen_bullets()` | `screens/game.gd:445–452` | limpeza (fora do cenário) | Não — senão soft-lock na derrota (`ammo==0` + balas vivas infinitas) |
  | `_clear_transient_elements()` | `screens/game.gd:400–406` | limpeza de fase | Não passa por `del_bullet` — sem ação |

- **Guardas de "bala morta"** (leem `is_broken`, nenhum escreve): `bullet.gd:199, 230–234,
  277, 315–316, 603, 649, 747, 764`; `spike_obstacle.gd:53–54`; `target.gd:68, 90`.

### 1.2 Obstáculos e elementos destrutivos

| Tipo | Script | Interação com bala |
|---|---|---|
| Espinho | `obstacles/spike/spike_obstacle.gd` (`SpikeObstacle`) | **Mata** (`del_bullet(true, …)`, estilhaça). Raiz `StaticBody2D` **sem shape** → nunca ricocheteia, não pontua, não é destruído. Detecção via `HitBox` Area2D (raio + `body_entered`) |
| Vidro | `obstacles/glass/glass_obstacle.gd` | Atravessa (Area2D), `*=0.85`, obstáculo destrói (1 HP) — **bala nunca morre** |
| Pedra | `obstacles/stone/stone_obstacle.gd` | Ricochete (2 hits); 2º hit destrói a pedra, bala atravessa `*=0.85` — **bala nunca morre** |
| Metal | `obstacles/metal/metal_obstacle.gd` | Ricochete pleno, indestrutível |
| Chão/Parede | `floor.tscn`, `barrier.gd` | Ricochete (bounce 0.7 / 1.0) |
| Alvo | `gameplay/target/target.gd` | Captura = **vitória** + `del_bullet()` |
| Espinho (espinho é o **único** destrutor atual) | | |

Conclusão: hoje **só o espinho destrói bala por obstáculo**. A solução precisa ser
centralizada para funcionar para ele e para qualquer destrutor futuro (ex.: laser), sem
exceção duplicada por obstáculo.

### 1.3 Fases e identificação de personalizadas

- `screens/game.gd` — máquina `LoadState` (`game.gd:33`), fluxo
  `COVERING → GENERATING → BUILDING → PREWARMING → REVEALING → READY`.
- **Marcadores de fase personalizada (statics de sessão, `game.gd:51–56`):**
  `sandbox_mode: bool`, `sandbox_def: LevelDefinition`, `sandbox_name`,
  `sandbox_return_scene`, `sandbox_editor_id`.
- Todos os pontos de entrada de fase personalizada setam esses statics **antes** de
  `change_scene_to_file(game.tscn)`:
  - `screens/custom_levels.gd:188–208` (`_on_test`);
  - `screens/sandbox_editor.gd:497–521` (`_on_test_pressed`).
- O próprio `game.gd` já usa o critério único `if sandbox_mode and sandbox_def != null`
  para decidir comportamento (`_ready:150–152`, `_on_target_hit:467–469`,
  `_on_popup_next:663`, `_on_pause_pressed:684`). **Não há caminho de fase personalizada
  que escape desse critério.**
- Reset de fase: `load_level()` (`game.gd:156–219`, campanha) e `_reload_sandbox()`
  (`game.gd:607–643`) — ambos limpam `TRANSIENT_GROUPS` (`game.gd:19`:
  `"bullets","bullet_trails","shards","impact_texts"`) e o estado de partida.
- Vitória `_on_target_hit` (`game.gd:455–482`); derrota `_defeat` (`game.gd:485–489`,
  via `END_DELAY=8s`); retry `_on_popup_retry` (`game.gd:597–603`).

### 1.4 HUD e UI de gameplay

- `components/ui/hud/hud.tscn` — raiz `Hud` (Control full-rect, `mouse_filter=IGNORE`):
  - **`Info` (MarginContainer) — canto superior esquerdo**, margens 24/20, retângulo
    320×130, com `Column` (VBox) de labels `Level`, `Score`, `Ammo` (fonte 25);
  - `Controls` (coluna direita, 200 px: PowerSlider + FireButton);
  - `Pause` (topo-direito).
- `hud.gd` (43 linhas): API `set_level/set_custom_title/set_ammo/set_score`, sinal
  `pause_pressed`.
- **Nada mais ocupa o topo-esquerdo.** Carteira (`WalletControl`) e pause ficam no
  topo-direito (`RIGHT_GAP=76`, `TOP_MARGIN=24`).
- **Não existe hoje nenhum elemento expansível/colapsável no HUD.** Padrões de animação
  disponíveis: `create_tween()` com `TRANS_CUBIC/EASE_OUT` (véu, `game.gd:379–388`),
  `TRANS_BACK/EASE_OUT` (pop da carteira, `wallet_control.gd:106–108`), fade manual via
  `_process` (hints de `levels.gd:81–96`).
- Viewport: 1280×720, `stretch=canvas_items`, `aspect=expand` (`project.godot:26–29`).
- Regra de som: todo botão de UI toca `InterfaceSoundManager.pluck()`, exceto Fire e
  PowerSlider; seleção usa `select_sound()` (AGENTS.md / cabeçalho do
  `interface_sound_manager.gd`).
- Captura de toque: `game.gd` usa `_unhandled_input` para mira/pan/zoom; controles
  `mouse_filter=STOP` consomem o evento antes (padrão do `WalletControl`: raiz IGNORE,
  `Row` STOP).

### 1.5 Moedas e inventário

- `components/systems/wallet/coin_wallet.gd` — `class_name CoinWallet`, estático,
  `user://wallet.json`:
  - `balance()` (linha 39), `claim_victory(level, stars)` (47),
    **`spend(amount)` (93) — existe, testado (`coin_wallet_test.gd:132–139`), sem nenhum
    chamador de produção** (staged de propósito), `reset()` (106), escrita atômica
    tmp→bak→rename (`_write`, 186–208).
- **Não existe sistema de inventário** (busca por `powerup|inventory|consumable` só
  encontra a aba placeholder da loja e o schema não implementado do PRD §569–582).
- Reset da home (`components/ui/buttons/reset-button/reset_button.gd:15–19`) zera
  `save.json`, `score_progress.json`, `wallet.json`.

### 1.6 Loja

- `screens/shop.tscn` + `screens/shop.gd` (86 linhas):
  - `enum Section { SKINS, POWER_UPS, UPGRADES, COINS, NO_ADS }` (`shop.gd:14`) e
    `static var requested_section` (19, consumido e zerado em `_ready:58–59`).
  - **A aba `Tabs/PowerUps` já existe** (`shop.tscn:177`, texto "POWER-UPS") e é
    selecionável; o conteúdo é só o estado vazio "EM BREVE"
    (`SECTION_TITLES`/`EMPTY_HINTS`, `shop.gd:23–37`).
  - **Não há catálogo, card, preço, compra, saldo nem refresh** — o plano anterior da
    loja (antigo `docs/PLAN.md` no git HEAD) previa `shop_catalog.gd`,
    `shop_ownership_store.gd` (`user://shop_owned.json`) e `ProductCard.tscn`, mas
    **nada disso foi criado**.
  - Estrutura de conteúdo: `Content/Body/{SectionTitle, EmptyState{EmptyTitle, EmptyHint}}`.
  - `WalletControl` na loja (`reward_only=false`) mostra saldo vivo; pós-compra o caminho
    previsto é `wallet.refresh()` + `wallet.play_balance_pop()`
    (`wallet_control.gd:92–108`).

### 1.7 Persistência (5 arquivos, padrão de domínio novo)

Todos seguem o mesmo padrão: manager estático `class_name … extends RefCounted` em
`components/systems/<domínio>/`, `const STORE_PATH := "user://<x>.json"` + `STORE_VERSION`,
API pública com `path` opcional (testabilidade), leitura com fallback `.bak`,
sanitize-on-read, escrita `.tmp → flush → bak → remove → rename`, `push_warning` na falha.
Arquivos: `save.json` (SaveManager), `settings.json` (SettingsManager),
`custom_levels.json` (CustomLevelStore), `score_progress.json` (ScoreProgressStore),
`wallet.json` (CoinWallet). Ninguém lê os `.json` diretamente fora do dono.

### 1.8 Assets do PowerUp (já existentes, órfãos)

| Arquivo | Tamanho | Estado |
|---|---|---|
| `assets/sprite/powerups/indestructible/icon.jpeg` | 1024×1024, ~551 KB | **untracked**, sem `.import` |
| `assets/sprite/powerups/indestructible/ball.png` | 1024×1024, ~1,7 MB | **untracked**, sem `.import` |

Nenhum código/referência a eles existe. Convencionais do projeto: snake_case, pasta por
feature, cada PNG importado tem irmão `.png.import`.

### 1.9 Padrões de teste e commit

- Testes de domínio: `components/<dom>/<comp>/tests/*_test.gd` — padrão
  `extends SceneTree` + `_init()`, acumulador `failures`, `printerr("[x] …")` em PT-BR,
  final `print("<NOME>: PASS")` + `quit(failures)`, arquivos temporários limpos antes/
  depois, caminhos injetáveis por parâmetro.
- Probes: `tests/probes/_probe_*.gd` (+`.uid`), `screens/tests/*.gd`.
- Commits: `type(scope): frase no imperativo em inglês, minúsculo, sem ponto`; escopos
  usados no repo: `game`, `ui`, `shop`, `wallet`, `assets`, `probes`, `docs`, `agents`…
  Multiarquivo → corpo em bullets em inglês.
- Comando base (AGENTS.md §2), na raiz do projeto:

  ```powershell
  $GODOT = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
  cmd /c "`"$GODOT`" --headless --path . --check-only --script res://x.gd > $env:TEMP\out.txt 2>&1"; $LASTEXITCODE; Get-Content $env:TEMP\out.txt
  ```

---

## 2. Decisões técnicas propostas (e justificativas)

### D1 — Efeito centralizado em `Bullet`, com parâmetro `lethal` em `del_bullet`

Adicionar à `Bullet`:

```gdscript
var resistance_active := false          # lógico
const RESISTANT_SPRITE := preload("res://assets/sprite/powerups/indestructible/ball.png")

func enable_resistance() -> void:
    if resistance_active:
        return
    resistance_active = true
    $Sprite2D.texture = RESISTANT_SPRITE   # + ajuste de escala se necessário (§6)

func del_bullet(shatter := false, impact_position := Vector2.INF, lethal := true) -> void:
    if is_broken:
        return
    if lethal and resistance_active:
        return                            # destruição letal bloqueada — bala segue
    is_broken = true
    ...
```

**Por quê:**

- `del_bullet` é o **único** ponto de destruição (§1.1) — um guard cobre espinho hoje e
  qualquer obstáculo destrutor futuro (laser etc.) **sem tocar em cada obstáculo**
  (regra "evitar exceções duplicadas"; `spike_obstacle.gd` não precisa mudar nada).
- Default `lethal = true`: chamadores novos de destruidores recebem o comportamento
  correto automaticamente; só os caminhos de limpeza explicitam `false`.
- Não é preciso tocar no roteador `_route_hit` nem nas guardas `is_broken` (tornam-se
  no-ops inofensivas quando a bala sobrevive).

### D2 — Caminhos de limpeza/vitória explicitam `lethal = false`

Mudanças obrigatórias (3 chamadores):

| Chamador | Novo call | Motivo |
|---|---|---|
| `target.gd:93` | `bullet.del_bullet(false, Vector2.INF, false)` | `target_hit` já foi emitido; bloquear manteria bala voando após a vitória |
| `bullet_return_detector.gd:10` | `body.del_bullet(false, Vector2.INF, false)` | limpeza; bloquear segura bala viva no cano e atrasa a derrota |
| `game.gd:451` (cull) | `node.call("del_bullet", false, Vector2.INF, false)` | limpeza; bloquear causaria **soft-lock**: bala caindo para sempre + derrota depende de "grupo `bullets` vazio" |

`_clear_transient_elements()` não muda (já bypassa `del_bullet` na troca de fase).

### D3 — Inventário em domínio próprio: `components/systems/powerups/` + `user://powerups.json`

- O plano antigo previa `shop_owned.json`, mas **nunca foi implementado** — não há
  estrutura a reutilizar, e misturar compras permanentes + consumíveis no mesmo arquivo
  do plano passado não traz ganho hoje.
- Seguir o padrão exato dos 5 stores existentes (§1.7). A loja fica só como orquestradora
  de UI; `CoinWallet` continua sendo a **única** dona das moedas (regra da §5.9 do
  AGENTS.md). Nenhum autoload novo — acesso via `class_name` estático (D12).

```gdscript
# user://powerups.json
{ "version": 1, "powerups": { "indestructible": 2 } }
```

### D4 — Compra transacional com reembolso compensatório

Fluxo em `PowerUpPurchase.buy(id) -> bool` (função estática testável, caminhos
injetáveis):

1. `CoinWallet.balance() >= price` (validação de saldo é do wallet);
2. `CoinWallet.spend(price)` — se `false`, aborta (nada mudou);
3. `PowerUpStore.add(id, 1)` — se `false` (falha de escrita),
   **`CoinWallet.credit(price)`** (nova função pequena, espelho de `spend`, com teste)
   e retorna `false`.

Garante as duas invariantes pedidas: sem compra com saldo insuficiente e **nunca moeda
debitada sem item** (nem item sem débito). Transação entre 2 arquivos não é atômica —
o reembolso compensatório é o mecanismo correto.

### D5 — Estado por fase é variável de **instância** de `game.gd`

```gdscript
var _powerup_resistance_active := false     # NÃO static
```

- Destruição do nó na troca de tela + reset explícito nos pontos de rebuild ⇒
  **impossível vazar estado entre fases** e impossível consumo duplicado por transição
  (o consumo é uma chamada única no handler de ativação, guardada pela flag).
- Helper central `_reset_powerup_state()` chamado no bloco de reset de `load_level()`,
  em `_reload_sandbox()` e em `_fail_load()` — zera a flag e recalcula o painel.

### D6 — Detecção de fase personalizada: critério único já existente

Usar exatamente `sandbox_mode and sandbox_def != null` (o mesmo da vitória/pause/next).
Cobre **todos** os pontos de entrada (lista em §1.3) sem depender de como a fase foi
carregada. Aplicado em 2 camadas:
1. `game.gd/_mount_def` esconde o painel quando sandbox (UI nem aparece);
2. o handler de ativação re-verifica o critério (defesa em profundidade — se a UI fosse
   forçada a aparecer, nada seria consumido).

### D7 — Painel vive no `hud.tscn`; HUD encaminha, `game.gd` valida

- `powerup_panel.tscn` instanciado em `hud.tscn` como filho de `Hud`, **deslocando o
  `Info` para baixo** (o canto superior esquerdo passa a ser do painel; §8).
- `hud.gd` só expõe API fina + reemite sinal `powerup_activated(id: StringName)` —
  validação, consumo e aplicação ficam em `game.gd` (dono do estado da fase).
  Baixo acoplamento: painel não conhece inventário nem jogo; inventário não conhece UI.

### D8 — Catálogo declarativo para extensibilidade proporcional

`powerup_catalog.gd` com `const DEFINITIONS: Dictionary` (id → nome, descrição, preço,
ícone) e `MAX_VISIBLE := 5`. O painel e o card da loja constroem suas slots a partir
do catálogo — adicionar o PowerUp #2 = 1 entrada no catálogo + efeito (se houver),
sem reconstruir HUD nem loja. Sem abstrações genéricas além disso (não há hierarquia de
classes de efeito com 1 implementação).

### D9 — Botão de compra = `Button` simples (sem novo asset)

A loja já usa `Button` simples nas abas (`shop.tscn:161–235`). Um sprite próprio de
"COMPRAR" **não existe** — pela regra §9 do AGENTS.md não criaremos placeholder
silencioso. Usar `Button` no padrão das abas resolve sem asset novo. Se quiser sprite
exclusivo no futuro, é um pedido de asset ao usuário (fora deste plano).

### D10 — Retry/derrota/vitória: estado zera, consumo não reembolsa

- Reinício da fase (`retry`, `next`, nova fase, saída e reentrada) ⇒ `_reset_powerup_state()`
  (D5): flag off, painel volta ao estado inicial, **nenhum consumo extra** (o consumo
  só acontece em ativação explícita do jogador).
- O consumo já feito **não é reembolsado** (regra do enunciado: consome na ativação, não
  na conclusão). Na nova tentativa o jogador pode ativar de novo consumindo **outra
  unidade** — isso é uma nova ativação deliberada, não duplicação (a duplicação
  proibida é uma ativação virar 2 consumos).
- Derrota/vitória/saída: idem — flag é de instância, desaparece com a cena; inventário
  persiste apenas o que foi consumido.

### D11 — Sem desativação dentro da fase; visual volta naturalmente

A proteção dura **toda a fase** (regra 4 do enunciado) e não há desligamento previsto —
a arquitetura atual não tem "fim de efeito" (não há powerup com duração). O sprite volta
ao normal quando os bullets são recriados na próxima fase (`TRANSIENT_GROUPS` limpa tudo).
Deixar explícito e testado: `disable_resistance()` **não** será criado (YAGNI); se um
powerup com duração surgir, aí sim ele nasce junto com a condição de encerramento.

### D12 — Sem autoload novo

`project.godot` só tem `BackgroundMusic` e `InterfaceSounds` (regra: não adicionar sem
justificativa). Inventário/catálogo/compra são `class_name` + funções estáticas
(`RefCounted`), como SaveManager/SettingsManager/CoinWallet.

### D13 — Interação com obstáculos com resistência ativa (tabela alvo)

| Elemento | Sem resistência | Com resistência |
|---|---|---|
| Espinho | Mata + estilhaça | **Atravessa** (raiz sem shape ⇒ sem física de ricochete possível); sem estilhaço; sem destruição do espinho; feedback de impacto (texto/SFX, KIND_METAL) permanece — sinal de que a interação ocorreu |
| Vidro | Atravessa, destrói o vidro | Igual (a resistência protege a **bala**, não o obstáculo) |
| Pedra | 2 hits, ricochete | Igual |
| Metal / Chão / Barreira | Ricochete pleno | Igual |
| Alvo (absorção) | Vitória + remoção da bala | **Igual** (D2 — `lethal=false`) |
| Volta ao cano / queda fora | Remoção (limpeza) | **Igual** (D2) |
| Obstáculo destrutor futuro (ex.: laser com shape) | Depende do `hit()` dele | Bloqueio automático via `del_bullet(lethal=true)`; se tiver shape, o ricochete do motor continua funcionando |

Pontuação: inalterada — espinho não gera `ricochet_confirmed` (sem shape) e não é
destruído; com resistência a bala apenas passa, sem ponto extra e sem obstáculo removido.

---

## 3. Estrutura de componentes

### 3.1 Criar

| Arquivo | Responsabilidade |
|---|---|
| `components/systems/powerups/powerup_catalog.gd` (`class_name PowerUpCatalog`) | Defs declarativas: `&"indestructible" → {name:"Resistência", description, price:50, icon}`, `MAX_VISIBLE=5`. Só dados |
| `components/systems/powerups/powerup_store.gd` (`class_name PowerUpStore`) | Inventário: `counts()`, `count(id)`, `add(id,n)->bool`, `consume(id)->bool`, `credit` não (é do wallet); `user://powerups.json`, padrão atômico completo |
| `components/systems/powerups/powerup_purchase.gd` (`class_name PowerUpPurchase`) | Transação `buy(id)->bool` (D4), orquestra `CoinWallet` + `PowerUpStore`, caminhos injetáveis p/ teste |
| `components/ui/powerups/powerup_panel.tscn` + `powerup_panel.gd` (`class_name PowerUpPanel`) | Painel expansível do HUD (§8): toggle, lista, slots, animação, sinais |
| `components/ui/powerups/powerup_slot.tscn` (+ script fino, pode ser embutido no painel) | Slot individual: ícone, quantidade, estados (disponível/zerado/usado), pop de ativação |
| `components/ui/shop/powerup_card.tscn` + `powerup_card.gd` | Card de produto da aba POWER-UPS (§9) |
| `components/systems/powerups/tests/powerup_store_test.gd` | Teste unitário do inventário |
| `components/systems/powerups/tests/powerup_purchase_test.gd` | Teste da transação (sucesso, saldo baixo, falha de escrita → reembolso) |
| `components/gameplay/bullet/tests/resistance_test.gd` | Teste do efeito na bala (D1/D2) |
| `tests/probes/_probe_powerup_panel.gd` | Probe do painel (expand/collapse, estados, sumiço em sandbox) |
| `tests/probes/_probe_shop_powerup.gd` | Probe da loja (card visível na aba, compra atualiza contagem+saldo) |
| `tests/probes/_probe_powerup_flow.gd` | E2E: comprar → ativar → bala sobrevive a espinho → disparo novo herda → retry reseta sem consumir de novo (backup/restore dos saves reais, padrão `_probe_victory_coins`) |

### 3.2 Modificar

| Arquivo | Mudança |
|---|---|
| `assets/sprite/powerups/indestructible/*` | Importar (gera `.import` via `--headless --editor --quit`) e commitar |
| `components/gameplay/bullet/bullet.gd` | `resistance_active`, `enable_resistance()`, `RESISTANT_SPRITE`, parâmetro `lethal` em `del_bullet` |
| `components/gameplay/target/target.gd` | `del_bullet(..., false)` (D2) |
| `components/gameplay/cannon/bullet_return_detector.gd` | `del_bullet(..., false)` (D2) |
| `screens/game.gd` | flag de instância + `_reset_powerup_state()`, hook em `_on_bullet_fired`, handler `powerup_activated`, mostrar/esconder painel em `_mount_def`/`_fail_load` |
| `components/ui/hud/hud.tscn` | Instanciar `PowerUpPanel`; deslocar `Info` para baixo (§8) |
| `components/ui/hud/hud.gd` | API fina + reemissão do sinal |
| `screens/shop.tscn` | Container `PowerUpList` irmão de `EmptyState` em `Content/Body` |
| `screens/shop.gd` | Seção POWER-UPS mostra a lista; handler de compra (D4/D9) |
| `docs/PLAN.md` | Marcar fases `[feito]` + hash do commit |
| `AGENTS.md` (Fase 7) | Novo domínio em §3, regra de PowerUps em §5, validações em §7 |

### 3.3 Reutilizar (não recriar)

`CoinWallet.spend/balance` (única economia), padrão de store estático atômico
(§1.7), `WalletControl.refresh/play_balance_pop`, `InterfaceSoundManager.pluck/select_sound`,
padrões Tween do projeto, `TRANSIENT_GROUPS`/`level_spawned` (ciclo de vida),
critério `sandbox_mode and sandbox_def`, aba `Tabs/PowerUps` existente, botão `Button`
padrão das abas.

### 3.4 Não tocar

`project.godot`, `export_presets.cfg`, `default_bus_layout.tres`, saves existentes,
geradores/validadores de fase, CCD/roteador da bala (exceto `del_bullet`), tabela de
materiais, `SandboxValidator`, `reset_button.gd` (o reset **não** zera inventário de
compras — decisão coerente com o plano anterior da loja: conquistas por moeda não se
perdem em reset de progresso; documentar em §12).

---

## 4. Fluxos de funcionamento

### 4.1 Ativação (gameplay, campanha)

```
Jogador toca slot → PowerUpPanel emite powerup_activated(&"indestructible")
  → hud.gd reemite → game.gd::_on_powerup_activated(id)
      1. if sandbox_mode and sandbox_def != null: return        (D6, defesa em profundidade)
      2. if load_state != READY or _loading or _is_paused: return
      3. if game_over or won: return
      4. if _powerup_resistance_active: return                  (anti-duplicação)
      5. if not PowerUpStore.consume(id): panel.refresh(); return (desync defensivo)
      6. _powerup_resistance_active = true
      7. para cada nó no grupo "bullets": bullet.enable_resistance()   (balas existentes)
      8. panel.set_activated(id) → slot entra no estado "usado" + pop + select_sound()
```

### 4.2 Disparo novo durante proteção ativa

`cannon.bullet_fired` (já conectado em `game.gd:118`) → em `_on_bullet_fired(bullet)`:
`if _powerup_resistance_active: bullet.enable_resistance()` — antes de qualquer colisão
(como `bullet_fired` é emitido logo após `add_child`, antes da `linear_velocity`, não há
janela de frame sem proteção).

### 4.3 Ciclo de vida da fase

| Evento | Efeito no estado | Consumo extra? |
|---|---|---|
| Nova fase / `next` | `_reset_powerup_state()` em `load_level()` | Não |
| Retry | `_reset_powerup_state()` + balas limpas por `TRANSIENT_GROUPS` | Não (pode ativar de novo com outra unidade — D10) |
| Derrota | nada a fazer (flag é de instância; popup cobre a UI) | Não |
| Vitória | idem | Não |
| Sair p/ home/editor | cena destruída; flag não é static | Não |
| Troca para fase personalizada | painel escondido em `_mount_def`; flag zerada | Não |
| Falha de carga (`_fail_load`) | `_reset_powerup_state()` | Não |

### 4.4 Compra (loja)

```
Card "Resistência" → botão COMPRAR (desabilitado se balance() < 50)
  → PowerUpPurchase.buy(&"indestructible")     (D4: spend → add → credit se add falhar)
  → true:  wallet.refresh(); wallet.play_balance_pop(); card.refresh() (contagem +1)
  → false: hint transitório "Moedas insuficientes" (padrão de fade de levels.gd)
```

### 4.5 Fase personalizada

Painel não montado/visível (D6 camada 1) → nenhuma interação possível; handler tem a
guarda extra (camada 2); inventário intocado porque `consume()` só é chamado no passo 5
do fluxo 4.1, sempre atrás das guards.

---

## 5. Estados, sincronização e persistência

- **"Já ativado na fase":** `_powerup_resistance_active` (instância de `game.gd`) —
  fonte única; o painel apenas espelha via `set_activated()`.
- **"Todos os disparos recebem efeito":** loop no grupo `"bullets"` no momento da
  ativação + hook `bullet_fired` para os futuros (fluxo 4.1/4.2).
- **Anti-duplicação:** guards 4 e 5 do fluxo 4.1 + consumo único transacional + flag não
  static. Sincronização lógico↔visual: o painel só muda para "usado" **depois** que
  `consume()` retornou `true`.
- **Reset:** `_reset_powerup_state()` (flag false + `panel.refresh()` com
  `set_activated` limpo) chamado nos 3 pontos de rebuild (D5/D10).
- **Persistência:** só o inventário persiste (`user://powerups.json`). Saldo fica em
  `wallet.json` (dono: `CoinWallet`). Nenhum outro arquivo lê esses `.json`.
- **Reset da home:** mantém `powerups.json` (compras não se perdem; ver §3.4).
- **Falha de escrita:** `add`/`spend` retornam `false` sem estado parcial (protocolo
  atômico) e a transação compensa (D4).

---

## 6. Efeito visual

- Ícone: `assets/sprite/powerups/indestructible/icon.jpeg` (slots do painel + card da loja).
- Bala protegida: `assets/sprite/powerups/indestructible/ball.png` no `$Sprite2D` via
  `enable_resistance()` — vale para **todas** as balas do grupo, novas e existentes.
- **Cuidado medido (não assumir):** o sprite original é `assets/sprite/cannon/ball.png`
  com `Sprite2D.scale=0.375` (`bullet.tscn:18–20`) e `apply_cannon_scale()` cacheia
  `_base_sprite_scale` na 1ª chamada (`bullet.gd:183–186`). O novo PNG é 1024×1024 —
  **verificar as dimensões do original e ajustar a escala do nó apenas se o tamanho
  renderizado divergir** (ajuste de 1 constante em `enable_resistance()`, validado por
  screenshot, sem tocar no cache `_base_sprite_scale`).
- Rastro (`BulletTrail`): **manter inalterado** nesta fase (escopo proporcional); o
  trail já aceita cor por export se um enxerto visual for pedido depois.
- Sem condição de encerramento na fase (D11): o visual "reverte" sozinho na próxima
  fase com balas novas.
- Feedback de ativação: pop `TRANS_BACK/EASE_OUT` no slot + `InterfaceSoundManager.
  select_sound()`; expand/collapse com `pluck()`.

---

## 7. Interface no HUD — detalhes de construção

### 7.1 Layout (canto superior esquerdo, sem sobreposição)

```
Hud (IGNORE)
├─ PowerUpPanel   ← NOVO, anchor top-left, margem (24, 20)   [antes era do Info]
│   ├─ Toggle     TextureButton 56×56: ícone PowerUps + seta ▶
│   └─ Body (HBox, clip_contents)
│       ├─ Slots (HBox, até 5 slots, largura animada)
│       └─ Collapse TextureButton: seta ◀ (extremidade direita da lista)
├─ Info (MarginContainer)  ← deslocado: offset_top 20 → ~96, bottom 130 → ~206
└─ …
```

- Painel ocupa no máximo ~5×72 + 56 ≈ 420 px de largura — cabe na reserva à esquerda do
  mundo (`WorldHitArea`/`WorldArea` terminam em `offset_right=-200`? Não: esses nós
  cobrem a tela toda até a coluna direita; o painel fica **acima** deles na pilha do
  `UILayer` e os botões consomem o toque antes do `_unhandled_input` de mira).
- `Info` deslocado para baixo do painel (evita sobreposição com Fase/Pontos/Munição).
  **Regressão visual a verificar por screenshot** (rótulos do HUD mudam de posição).
- Topo-direito (Pause, Wallet) e coluna direita (Slider, Fire) — sem conflito.

### 7.2 Comportamento

- **Recolhido (estado padrão):** só o `Toggle` (ícone + seta ▶) — footprint mínimo
  (regra "não ocupar espaço desnecessário").
- **Expandir:** toque no `Toggle` (▶) → tween de largura do `Body` de 0 → largura
  total, `TRANS_CUBIC/EASE_OUT`, ~0.25 s, `clip_contents=true`; slots surgem da
  esquerda. **Recolher:** toque no `Toggle` (agora mostrando ◀/estado expandido) **ou**
  no `Collapse` da extremidade direita — ambos fecham (regra do enunciado: o botão
  inicial também recolhe).
- **Slot:** ícone (36–40 px) + badge de quantidade + indicador de estado:
  - **disponível:** ícone normal, quantidade "N";
  - **zerado:** `modulate` 0.4 + quantidade "0", não clicável;
  - **usado na fase:** overlay de check/borda + não clicável (após ativação);
  - **selecionação/ativação:** pop de escala + som.
- **Interação:** toque no slot disponível → emite `powerup_activated(id)` (o painel NÃO
  valida nem consome — vê §4.1). Estado zerado não emite.
- **Construção:** slots montadas em `_ready` a partir de `PowerUpCatalog.DEFINITIONS`
  (máx. 5) — novo PowerUp = nova entrada, sem mexer na cena (D8).
- **Mouse:** raiz `IGNORE`, botões/slots `STOP` (padrão `WalletControl`) — mira só
  começa fora dos elementos interativos.
- **Resolução:** anchors fixos no canto + `canvas_items/expand` do projeto; validar em
  1280×720 e em janela de outra proporção (screenshot).
- **Performance:** sem `_process` próprio; só tweens pontuais e refresh de rótulos.

---

## 8. Integração com a loja — detalhes

- `shop.tscn`: adicionar `Content/Body/PowerUpList` (VBox) como irmão de `EmptyState`.
- `shop.gd::_select_section` (`shop.gd:82–86`): em `Section.POWER_UPS` →
  `EmptyState.hide(); PowerUpList.show()` (montar card do catálogo); demais seções →
  comportamento atual intacto (empty state "EM BREVE").
- **Card `powerup_card.tscn`** (padrão visual do `Content`, fundo/frames existentes):
  - ícone `icon.jpeg`, título **"Resistência"**,
  - descrição do catálogo ("Seus disparos atravessam ou ricocheteiam em obstáculos
    destrutivos sem serem destruídos, durante toda a fase."),
  - preço com ícone de moeda (`assets/sprite/coin/coin.png`) + **"50"**,
  - contagem do inventário ("Disponível: N"),
  - botão `COMPRAR` (`Button`, D9; desabilitado + estado visual quando
    `balance() < 50`), hint transitório de saldo insuficiente.
- Pós-compra: `wallet.refresh()` + `wallet.play_balance_pop()` (caminho já previsto) +
  refresh da contagem do card; som `pluck()` no botão.
- A pílula da carteira na loja e o fluxo de navegação existentes não mudam.

---

## 9. Estratégia de testes

### 9.1 Novos (criar)

| Teste | O que cobre |
|---|---|
| `components/systems/powerups/tests/powerup_store_test.gd` | arquivo novo → 0; `add`/`count`/`counts`; `consume` decrementa; `consume` com 0 → `false` sem mudança; escrita atômica (`.bak` fallback); sanitização; caminhos injetados; limpeza pós-teste |
| `components/systems/powerups/tests/powerup_purchase_test.gd` | saldo 0/49 → `false` e nada muda; saldo 50 → moedas 0 + inventário 1; **falha de escrita do store (path inválido) → `credit` devolve as 50 moedas**; idempotência de erro |
| `components/gameplay/bullet/tests/resistance_test.gd` | com resistência: `del_bullet(true, …)` não mata; sem resistência: mata (baseline); **`del_bullet(..., false)` mata mesmo com resistência** (vitória/limpeza); `enable_resistance()` é idempotente e troca o sprite; integração com `SpikeObstacle` real (padrão `spike_impact_test.gd`): hit do espinho com resistência → bala viva, sem shards; sem resistência → estilhaça (regressão) |
| `tests/probes/_probe_powerup_panel.gd` | expand/collapse alterna tamanho; slot zerado desabilitado; slot "usado" não emite; catálogo de 1 item monta 1 slot e reserva os 5; painel escondido quando `sandbox_mode` |
| `tests/probes/_probe_shop_powerup.gd` | POWER-UPS mostra card (não "EM BREVE"); compra com saldo atualiza contagem + saldo da pílula; saldo baixo bloqueia |
| `tests/probes/_probe_powerup_flow.gd` (E2E) | backup dos saves → comprar → entrar em fase → ativar (1 consumo) → bala existente protegida → disparo novo protegido → tentar ativar de novo (bloqueado) → retry (estado zera, sem consumo novo) → fase personalizada (painel invisível, inventário intacto) → restore |

### 9.2 Regressão obrigatória (AGENTS.md §7)

1. `--headless --path . --editor --quit` (import limpo, sem erros — inclui gerar os
   `.import` dos assets novos na Fase 1).
2. `--check-only --script` em **todos** os `.gd` alterados.
3. Smoke headless: `game.tscn`, `shop.tscn`, `home.tscn` com `--quit-after 300`.
4. Domínio de balas/obstáculos: `spike_impact_test`, `stone_impact_test`,
   `floor_ricochet_test`, `shard_isolation_test`, `impact_route_probe`,
   `black_hole_test`, `impact_text_test`, `impact_sound_test`.
5. Domínio de economia: `coin_wallet_test`, `score_progress_store_test`,
   `save_manager_test`, `_probe_shop_nav`, `_probe_wallet_layout`,
   `_probe_wallet_reward`, `_probe_victory_coins`, `_probe_star_anim`,
   `_probe_coin_flight`.
6. Sandbox: ciclo criar→testar→editar→retestar→exportar→importar + vitória sandbox sem
   tocar em `save.json` (e agora: sem tocar em `powerups.json`).
7. Não mexemos em geração ⇒ fases 1–20 continuam bit-idênticas (rodar
   `_probe_spike_baseline` só se algo de grade for tocado — não deve ser o caso).
8. **Falhas conhecidas pré-existentes** (`grid_generator_test` exit 60, `builder_test`
   exit 1, `material_rules_test` exit 1, UID do `Structure.tscn`): confirmar com
   `git stash` + rerun antes de tratar como regressão nossa.

### 9.3 Validação visual (janelada, opcional mas recomendada na Fase 4)

Probe de screenshot estilo `_probe_wallet_screenshot` (janelado, PNG no temp): HUD com
painel recolhido/expandido, slot zerado/usado, e layout do `Info` deslocado — confirma
que nada sobrepõe em 1280×720 e em outra proporção.

---

## 10. Fases de implementação

> Cada fase = 1 commit (código + probes/docs dela juntos). Caixa de conclusão em `[ ]`,
> alterada para `[x]` **somente** após implementação + testes + commit, com o hash
> registrado. **Concluído em 25/12/2026: todas as 7 fases implementadas, testadas e commitadas.**

- [x] **Fase 1 — Preparação: assets e baseline** (`d8e942d`)
- [x] **Fase 2 — Gerenciamento e inventário de PowerUps** (`49dc927`)
- [x] **Fase 3 — Efeito Indestrutível nos disparos** (`b2112fb`)
- [x] **Fase 4 — Interface expansível de PowerUps no HUD** (`a9a8a18`)
- [x] **Fase 5 — Integração com a loja (compra por 50 moedas)** (`11422f9`)
- [x] **Fase 6 — Restrição de fases personalizadas e ciclo de vida** (`f0d1ee5`)
- [x] **Fase 7 — Testes de integração, regressão e validação final** (commit desta atualização)

---

### Fase 1 — Preparação: assets e baseline

- **Objetivo:** assets do PowerUp importados e commitados; baseline de regressão conhecido.
- **Arquivos:** `assets/sprite/powerups/indestructible/{icon.jpeg,ball.png}` + `.import`
  gerados; nenhum `.gd`.
- **Técnica:** `--headless --path . --editor --quit` (gera imports); `git add
  assets/sprite/powerups`; rodar `coin_wallet_test` + `spike_impact_test` para registrar
  o baseline verde; medir dimensões do `cannon/ball.png` original (insumo p/ §6).
- **Dependências:** nenhuma.
- **Testes:** import sem erros; domínio acima verde.
- **Critérios:** `.import` existem, editor importa sem erro, baseline registrado.
- **Commit:** `chore(assets): add indestructible powerup sprites`

### Fase 2 — Gerenciamento e inventário de PowerUps

- **Objetivo:** domínio `powerups` completo e testado (catálogo + inventário +
  transação de compra), sem UI.
- **Arquivos:** criar `components/systems/powerups/{powerup_catalog,powerup_store,
  powerup_purchase}.gd` + `components/systems/powerups/tests/{powerup_store_test,
  powerup_purchase_test}.gd`.
- **Técnica:** seguir literalmente o padrão dos stores (§1.7) e D3/D4/D8; `credit()`
  novo no `CoinWallet` (espelho de `spend`, com teste em `coin_wallet_test` — aceito
  como micro-mudança de domínio de moedas, documentada no commit).
- **Dependências:** Fase 1.
- **Testes:** `powerup_store_test`, `powerup_purchase_test`, `coin_wallet_test` (novo
  caso de `credit`), `--check-only` nos novos scripts.
- **Critérios:** todos verdes; nenhuma tela alterada; schema conforme §5; escrita
  atômica com fallback `.bak` comprovado no teste.
- **Commit:** `feat(powerups): add powerup catalog inventory and purchase`

### Fase 3 — Efeito Indestrutível nos disparos

- **Objetivo:** bala sobrevive a destrutores com resistência; tudo o mais inalterado.
- **Arquivos:** `components/gameplay/bullet/bullet.gd`,
  `components/gameplay/target/target.gd`,
  `components/gameplay/cannon/bullet_return_detector.gd`,
  `screens/game.gd` (flag + `_reset_powerup_state` + hook `_on_bullet_fired` +
  aplicação em loop do grupo; **sem painel ainda** — expor `_apply_resistance()` como
  ponto de chamada futuro), novo `components/gameplay/bullet/tests/resistance_test.gd`.
- **Técnica:** D1 (flag + `enable_resistance` + parâmetro `lethal`), D2 (3 chamadores),
  D5 (flag de instância + reset nos pontos de rebuild), §6 (troca de sprite + ajuste de
  escala medido).
- **Dependências:** Fase 2 (só o catálogo é usado no preview de sprite — efeito em si
  não depende do store; se preferir, o sprite pode ser referenciado direto do preload).
- **Testes:** `resistance_test` novo; regressão `spike_impact_test`,
  `stone_impact_test`, `floor_ricochet_test`, `shard_isolation_test`,
  `impact_route_probe`, `black_hole_test`; smoke `game.tscn`.
- **Critérios:** com resistência bala sobrevive ao espinho (sem shards); sem
  resistência tudo idêntico ao baseline; vitória/derrota/cull continuam funcionando
  (testado); `enable_resistance()` idempotente.
- **Commit:** `feat(game): add indestructible resistance effect to bullets`

### Fase 4 — Interface expansível de PowerUps no HUD

- **Objetivo:** painel recolhido/expandido no topo-esquerdo, funcional para ativar o
  efeito da Fase 3, oculto em fase personalizada.
- **Arquivos:** criar `components/ui/powerups/{powerup_panel.tscn,powerup_panel.gd,
  powerup_slot.tscn}`; modificar `components/ui/hud/{hud.tscn,hud.gd}`,
  `screens/game.gd` (conectar sinal → fluxo 4.1 completo, mostrar/esconder em
  `_mount_def`/`_fail_load`); probes `_probe_powerup_panel.gd` (+ screenshot janelado
  opcional).
- **Técnica:** D7 (painel no HUD, sinal fino), §7 (layout, animação, estados, mouse),
  D6 (guarda de sandbox no handler), som `pluck`/`select_sound` conforme §1.9.
- **Dependências:** Fases 2 e 3.
- **Testes:** `_probe_powerup_panel`; E2E parcial manual/headless do fluxo 4.1;
  regressão de HUD: smoke `game.tscn`, `_probe_wallet_layout` (topo-direito intacto),
  screenshot do `Info` deslocado.
- **Critérios:** expand/collapse animado e com os 2 gatilhos de recolher; 5 slots
  reservados, 1 ativo; estados zerado/usado corretos; ativação consome 1 unidade e protege
  balas existentes + futuras; fase personalizada sem painel; mira não "vaza" através
  dos botões.
- **Commit:** `feat(ui): add expandable powerup panel to hud`

### Fase 5 — Integração com a loja (compra por 50 moedas)

- **Objetivo:** item comprável na aba POWER-UPS com preço 50, inventário e saldo
  atualizados e persistidos.
- **Arquivos:** `screens/shop.tscn`, `screens/shop.gd`, criar
  `components/ui/shop/{powerup_card.tscn,powerup_card.gd}`, probe
  `_probe_shop_powerup.gd`; (nada de `project.godot`).
- **Técnica:** §8; transação via `PowerUpPurchase.buy` (D4); refresh `wallet.refresh() +
  play_balance_pop()`; botão `Button` simples (D9); som `pluck()`.
- **Dependências:** Fase 2 (e Fase 4 para ver a contagem refletir no HUD ao voltar).
- **Testes:** `_probe_shop_powerup`, `powerup_purchase_test` (já verde, agora exercitado
  pela UI em probe), `_probe_shop_nav` (outras abas inalteradas), smoke `shop.tscn`.
- **Critérios:** compra com saldo ≥50 debita exatamente 50 e soma 1 unidade; saldo <50
  bloqueado com feedback; falha de escrita reembolsa (unit); pós-compra atualiza card +
  pílula + persistência (`powerups.json`/`wallet.json`); demais abas idênticas.
- **Commit:** `feat(shop): add resistance powerup for sale`

### Fase 6 — Restrição de fases personalizadas e ciclo de vida

- **Objetivo:** provar por teste as regras 4 do enunciado (guardas + transições), não
  só por inspeção.
- **Arquivos:** `screens/testsgd`/`tests/probes/_probe_powerup_flow.gd` (E2E completo);
  ajustes pontuais em `screens/game.gd` se a prova encontrar vazamento.
- **Técnica:** D6 (2 camadas), D5/D10 (reset nos rebuilds, sem reembolso, sem consumo
  duplicado); probe com backup/restore dos saves reais (padrão `_probe_victory_coins`).
- **Dependências:** Fases 2–5.
- **Testes:** `_probe_powerup_flow` (comprar → ativar → protegido → duplicado bloqueado
  → retry zera → derrota/vitória/saída sem consumo extra → personalizada sem painel e
  inventário intacto); re-rodar probes de navegação sandbox
  (`sandbox_core/nav/cycle_probe`) para garantir que o painel não vazou.
- **Critérios:** todos os cenários do fluxo 4.3 cobertos e verdes; inventário idêntico
  antes/depois de jogar fase personalizada.
- **Commit:** `feat(game): gate powerups to campaign levels and reset per phase`

### Fase 7 — Testes de integração, regressão e validação final

- **Objetivo:** bateria completa do §9.2 verde + documentação atualizada.
- **Arquivos:** eventuais correções; `AGENTS.md` (novo domínio em §3, regra de PowerUps
  e caminho `user://powerups.json` em §5, validações novas em §7); `docs/PLAN.md`
  (marcar todas as fases `[feito]` + hashes).
- **Dependências:** Fases 1–6.
- **Testes:** item a item do §9.2 (import, `--check-only` em todos os alterados, smokes,
  domínio de balas, economia, sandbox, falhas conhecidas via stash).
- **Critérios:** zero regressão nova; todas as caixas `[feito]` com hash; `AGENTS.md`
  reflete o sistema real.
- **Commits:** `test(powerups): cover resistance flow end to end` (+ `docs(agents):
  document powerup domain and validations` se o update do AGENTS.md for separado).

---

## 11. Padrão de commits (resumo)

- Formato: `type(scope): frase imperativa em inglês, minúsculo, sem ponto`
  (AGENTS.md §6). Escopos previstos: `assets`, `powerups`, `game`, `ui`, `shop`,
  `test`, `probes`, `docs`, `agents`.
- 1 commit por fase; código + probes + docs da mesma fase juntos; corpo em bullets em
  inglês quando multiarquivo.
- Exemplos já definidos nas fases acima.

## 12. Notas e decisões registradas para o futuro

- Reset da home **não** zera `powerups.json` (compras são permanentes; coerente com a
  decisão do plano anterior da loja de não incluir posse em `shop_owned.json` no reset).
- `CoinWallet.credit()` será a única nova função de moedas (reembolso compensatório);
  se surgir mais uso, reconsiderar sinal `balance_changed` estático (hoje inexistente).
- PowerUp #2+: entrada no catálogo + efeito (se houver) + slot automática. Se o efeito
  não for "proteger bala", avaliar na época se o parâmetro `lethal` é suficiente — não
  antecipar abstração agora.
- Laser continua fora de escopo; quando existir, basta seu `hit()` chamar
  `del_bullet(...)` (default `lethal=true`) — comportamento correto automático.
- Áudio do PowerUp (SFX de ativação próprio) não existe nos assets → usar
  `InterfaceSoundManager` existente; se quiser SFX exclusivo, é pedido de asset.
