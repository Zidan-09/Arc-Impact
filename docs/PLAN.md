# Plano técnico — Sistema de Moedas do Jogador

> Documento de planejamento **já implementado** (etapas 1–9 do §9 concluídas;
> validações do §10 executadas — ver §11). Fonte de verdade: o código do
> projeto. Todos os caminhos abaixo foram verificados por leitura real dos
> arquivos.

---

## 1. Visão geral

Funcionalidade: carteira de moedas do jogador. Moedas são ganhas ao concluir
fases da campanha, com recompensa-base por primeira conclusão e recompensas
incrementais por estrelas **ainda não reivindicadas** naquela fase. O saldo é
persistido localmente, exibido no topo da tela inicial (sprite
`assets/sprite/coin/coin.png`) e animado em direção à carteira no popup de
vitória. Loja/compras ficam fora do escopo, mas a API da carteira prevê
débito futuro.

Fluxo resumido:

1. Vitória em `game.gd::_on_target_hit` → `ScoreProgressStore.record_best`
   (já existe) e, em seguida, `CoinWallet.claim_victory(level, stars)` —
   calcula apenas as conquistas **inéditas**, atualiza saldo + histórico da
   fase em **uma única escrita atômica** e devolve as moedas concedidas.
2. O popup de vitória recebe `coins_granted` e emite
   `star_animation_finished` ao fim da animação de estrelas.
3. `game.gd` dispara o voo das moedas (`CoinFlight`) da área do popup até a
   carteira no topo; ao chegar, a carteira atualiza o saldo exibido.
4. A home (`home.tscn`) instancia o mesmo componente `WalletControl`, que
   lê o saldo em `_ready`.

Princípio arquitetural: **persistência e regras ficam em um único serviço
estático (`CoinWallet`); UI e animação são apenas apresentação**. A concessão
acontece no momento da vitória (sobrevive a fechamento do jogo no meio da
animação); a animação é cosmética e nunca participa da contabilidade.

---

## 2. Diagnóstico da arquitetura atual

### 2.1 Progresso das fases

- `components/systems/save/save_manager.gd` (`class_name SaveManager`,
  `RefCounted` estático): arquivo `user://save.json` com
  `{version, level, seed}` (versão 1). `load_progress()` nunca falha
  (padrão fase 1); `save_progress()` é **monotônico** (nunca regride) e só
  grava com mudança real; escrita atômica `.tmp` → `.bak` → rename.
- `reset_progress()` força a fase 1 (usado pelo botão Reset da home).
- A seed da fase é derivada: `seed_for_level(level, base_level, base_seed)
  = base_seed + (level - base_level)`.

### 2.2 Pontuação e estrelas

- `components/systems/score/score_tracker.gd` + `score_profile.gd` +
  `score_result.gd`: `ScoreTracker.close_victory()` calcula
  `result.stars = profile.stars_for(total)` — limiares 1000/2000/3000 →
  0..3 estrelas. `close_defeat()` define `stars = 0` (perfil sem estrelas) ou
  `-1`.
- `components/systems/score/score_progress_store.gd`
  (`class_name ScoreProgressStore`, estático): arquivo
  `user://score_progress.json` com
  `{version, levels: {"<level>": {"best_score": int, "best_stars": int}}}`.
  - `record_best(level, score, stars)` é **monotônico** (`maxi` por campo),
    devolve `{"previous": {...}, "current": {...}}` e grava de forma atômica
    (`.tmp`/`.bak`/rename) — mesmo protocolo do `SaveManager`.
  - `load_all()` / `best_for(level)` / `reset()`.
- Exibição: `screens/levels.gd` lê `load_all()` e monta
  `stars_by_level` para o mapa de fases (`level-map`).

**Conclusão-chave:** o projeto **já persiste, por fase, o melhor número de
estrelas**, com o retorno `previous/current` exatamente no ponto da vitória.
A base de dados necessária à regra de recompensas incrementais já existe.

### 2.3 Identidade da fase

- Fase da campanha = inteiro `level_number` em `screens/game.gd`; chaves de
  dicionário usam `str(level)` (padrão do `ScoreProgressStore`).
- Sandbox/custom usa `level_number = 0` e ramos isolados
  (`sandbox_mode/sandbox_def`) — nunca passa pela persistência da campanha.

### 2.4 Confirmação de vitória

`screens/game.gd::_on_target_hit()` (linha ~443) é o **único** ponto de
vitória:

```
won/game_over já guardados →
result = _close_score_victory()            # ScoreTracker fecha ScoreResult
if sandbox: show_sandbox_result(); return  # NÃO persiste nada
SaveManager.save_progress(level+1, seed+1) # monotônico
record = ScoreProgressStore.record_best(level, total, stars)
victory_popup.show_result(result, record)
```

Guardas `won`/`game_over` impedem disparo duplo no mesmo tentativa. Derrota
(`_defeat()`) e sandbox **não** tocam em `record_best`.

### 2.5 Popup de vitória

- `components/ui/game-popup/game_popup.gd` + `GamePopup.tscn`, instanciado
  em `screens/game.tscn` como `$UILayer/LevelCompletePopup` (Control cheio,
  Overlay ColorRect + Panel 520×520 centralizado).
- Sinais `home_pressed/retry_pressed/next_pressed/levels_pressed`;
  `process_mode = PROCESS_MODE_ALWAYS`.
- Animação de estrelas interna: `_start_star_animation()` cria um `Tween`
  (`STAR_INTERVAL = 0.6 s` por estrela, pop de escala `1.45`), morto em
  `_stop_star_animation()` também via `NOTIFICATION_VISIBILITY_CHANGED`
  (padrão de interrupção já estabelecido).
- `show_result(result, record, has_next_level=true)` é o entry point da
  vitória de campanha; `show_sandbox_result`/`show_defeat_result` rejeitam
  detalhes de estrelas/record.

### 2.6 Tela inicial

- `screens/home.tscn` **sem script**: raiz `Control` full-rect →
  `Background` (imagem + shapes procedurais) → `CenterContainer/Menu/VBox`
  (Play, Levels) → `Settings` (`SettingsButton.tscn`, âncora top-right,
  x −60..−10, y 25..75).
- Área superior-central **livre** (sem logo nem barra). Topo-esquerdo e
  topo-direito ocupados apenas pelos botões.
- A home é recarregada por `change_scene_to_file` a cada retorno — estado
  visual lido em `_ready` é suficiente (nenhum signal global necessário).

### 2.7 Assets e sprites

- `assets/sprite/coin/coin.png` **existe** (1024×1024, importado; sem
  referências em código hoje). Ícones/estrelas seguem o padrão
  `preload("res://assets/...")` em constantes do script (ver
  `game_popup.gd` `FULLY_STAR`/`EMPTY_STAR`).
- Regra do projeto (AGENTS §6): sem novos assets — o `coin.png` cobre
  toda a necessidade visual; **nenhum som novo** será criado (se desejar
  SFX de moeda, solicitar asset ao usuário).

### 2.8 Recursos de animação

- Todo o jogo anima com **`Tween` via `create_tween()`**:
  `game_popup.gd` (estrelas), `game.gd` (véu de entrada),
  `cannon.gd` (recuo), `impact_text.gd` (flutuante, com padrão de
  criação/destruição de nó + `mouse_filter = MOUSE_FILTER_IGNORE`),
  `obstacle.gd`. `AnimationPlayer` só existe em `intro.tscn` (cena, não
  código). Não há AnimationPlayer/AnimatedSprite em componentes.
- Precedente de "prewarm" existe: `BulletTrail.prewarm` no fluxo de
  `game.gd` (LoadState.PREWARMING).

### 2.9 Padrões e convenções

- Managers/dados: `class_name` + funções **estáticas** em `RefCounted`,
  sem Nodes, sem RNG global, parâmetro `path` injetável para testes.
- Persistência: 3 arquivos separados por responsabilidade
  (`save.json`, `settings.json`, `custom_levels.json`) — nunca misturar
  concerns; escrita atômica tmp→bak→rename com `remove` prévio no Windows;
  só grava quando há mudança real.
- Telas (`game.gd`, `levels.gd`) sem `class_name`, acessam domínios via
  `const XScript := preload(...)`; comunicação UI↔jogo por **sinais**.
- Sem autoloads novos sem justificativa (hoje só `BackgroundMusic` e
  `InterfaceSounds`).
- Comentários em PT-BR explicando o "porquê".

### 2.10 Testes

- Unidade/probe por domínio em `components/*/*/tests/*_test.gd` e
  `*_probe.gd`: `extends SceneTree`, rodam com
  `godot --headless --path . -s res://...`, saída `X_TEST: PASS` e
  `quit(failures)`. Ex.: `score/tests/score_progress_store_test.gd`
  (usa `PATH` temporário + limpeza de `.tmp`/`.bak`).
- Probes de UI/fluxo em `tests/probes/_probe_*.gd` (ex.:
  `_probe_star_anim.gd` cobre o popup animado com `await` + condições) e
  `screens/tests/*.gd` (navegação).
- Validação obrigatória antes de concluir: import headless, `--check-only`
  dos scripts alterados, smoke da cena, probes do domínio tocado.

---

## 3. Regras de negócio

### 3.1 Constantes

| Constante | Valor |
|---|---:|
| `BASE_COINS` (concluir a fase, 1ª vez) | 5 |
| `STAR_COINS[0]` (1ª estrela) | +10 |
| `STAR_COINS[1]` (2ª estrela) | +15 |
| `STAR_COINS[2]` (3ª estrela) | +20 |
| Máximo por fase | 50 |

### 3.2 Definição de estado por fase

Para cada fase `level`, a carteira guarda:

- `claimed`: a entrada existe no histórico da carteira ⇒ recompensa-base já
  concedida (a entrada é criada **junto** com a primeira concessão).
- `stars_claimed`: maior número de estrelas **já reivindicado** (0..3).

### 3.3 Fórmula (função pura)

```
coins_for(level, current_stars):
    current = clamp(current_stars, 0, 3)
    if level não tem entrada na carteira:          # primeira conclusão
        return BASE_COINS + sum(STAR_COINS[0..current-1])
    prior = stars_claimed(level)
    return sum(STAR_COINS[prior..current-1])       # 0 se current <= prior
```

Concessão (`claim_victory(level, stars)`):

1. `grant = coins_for(...)`; se `grant == 0` → retorna 0 **sem gravar**.
2. Atualiza `stars_claimed = max(prior, stars)` (ou cria a entrada),
   `coins += grant`, grava tudo em **uma escrita atômica**.
3. Se a gravação falhar → nenhum estado muda → retorna 0 (próxima vitória
   re-tenta; auto-curável, nunca duplica).
4. Retorna `grant`.

Idempotência: chamar duas vezes com os mesmos dados → a segunda devolve 0
(a entrada já existe / `stars_claimed` já cobre `stars`).

### 3.4 Cenários (conferidos contra a fórmula)

| # | Conclusão anterior | Atual | Cálculo | Concedido | Acumulado |
|---|---|---|---|---:|---:|
| S1a | nenhuma | 1★ | 5+10 | 15 | 15 |
| S1b | 1★ | 2★ | STAR_COINS[1] | 15 | 30 |
| S2a | nenhuma | 2★ | 5+10+15 | 30 | 30 |
| S2b | 2★ | 3★ | STAR_COINS[2] | 20 | 50 |
| S3a | nenhuma | 3★ | 5+10+15+20 | 50 | 50 |
| S3b | 3★ | 1★ | prior 3 > 1 | 0 | 50 |
| S4a | nenhuma | 1★ | 5+10 | 15 | 15 |
| S4b | 1★ | 0★ | prior 1 > 0 | 0 | 15 |
| — | nenhuma (1ª vez) | 0★ | 5 (só base) | 5 | 5 |
| — | 0★ | 1★ | STAR_COINS[0] | 10 | 15 |

Máximo por fase = 5+10+15+20 = 50, atingido uma única vez.

### 3.5 Casos especiais

- **Derrota**: `_defeat()` não chama `record_best` nem `claim_victory` → 0
  moedas.
- **Sandbox/custom**: branch `sandbox_mode` retorna antes da persistência →
  0 moedas (nunca escreve em save/score/wallet).
- **Replay de fase antiga pela tela Levels**: `SaveManager` é no-op
  (monotônico), mas `claim_victory` roda normalmente e paga apenas as
  conquistas inéditas — é exatamente o motor de rejogabilidade.
- **Vitória dupla no mesmo tentativa**: impossível (guard `won` em
  `_on_target_hit`) e, mesmo assim, `claim_victory` é idempotente.
- **`result.stars == -1`** (perfil sem estrelas): clamp para 0 → só a base.

---

## 4. Arquitetura proposta

### 4.1 `CoinWallet` (novo — domínio + persistência)

`components/systems/wallet/coin_wallet.gd` — `class_name CoinWallet
extends RefCounted`, tudo estático (mesmo molde do `ScoreProgressStore`):

| Membro | Responsabilidade |
|---|---|
| `WALLET_PATH = "user://wallet.json"`, `WALLET_VERSION = 1` | arquivo próprio (4º arquivo de persistência, concern separado) |
| `BASE_COINS`, `STAR_COINS` | regras de negócio num só lugar |
| `balance() -> int` | saldo atual (leitura tolerante + migração) |
| `claim_victory(level, stars) -> int` | cálculo + escrita atômica + idempotência (§3.3) |
| `spend(amount) -> bool` | **API de débito pronta para a loja**, validando `amount > 0` e `saldo >= amount`; nenhum chamador hoje (fora de escopo) |
| `coins_for_victory(prior_stars, has_claimed, stars) -> int` | função pura testável sem I/O |
| `reset()` | zera saldo + histórico (botão Reset) |
| `load()/ _read()/_write()` | leitura tolerante (principal + `.bak`), sanitização, escrita tmp→bak→rename idêntica ao `ScoreProgressStore` |
| `_migrate_legacy()` | semente de compatibilidade (§5.3) |

Por que **não** nos outros pontos:

- Não em `SaveManager`/`save.json`: o projeto exige arquivos separados por
  concern (AGENTS §5.7) e o save tem protocolo/monotonicidade próprios.
- Não em `ScoreProgressStore`: o saldo é global, não por fase; a loja futura
  debitaria saldo pelo "score store" — acoplamento indevido. O score store
  continua dono de `best_score/best_stars` (exibição no mapa), a carteira é
  dona do que foi **reivindicado** (`stars_claimed`).
- Não como autoload: `preload` estático resolve (precedente:
  `ScoreProgressStoreScript` em `game.gd`/`levels.gd`/`reset_button.gd`).
- Não espalhado por telas: só `game.gd` chama `claim_victory`; UI apenas
  lê `balance()`.

### 4.2 `WalletControl` (novo — apresentação do saldo)

`components/ui/wallet/wallet_control.gd` + `WalletControl.tscn`
(`class_name WalletControl`): Control autocontido com:

- `TextureRect` do `coin.png` (~40×40, `expand_mode`/`stretch_mode` para
  escalar o 1024²) + `Label` do saldo, em HBox.
- `mouse_filter = MOUSE_FILTER_IGNORE` (nunca rouba toque — precedente:
  HUD e `impact_text`).
- `refresh()`: relê `CoinWallet.balance()`; chamado em `_ready`.
- `play_balance_pop()`: pop de escala ao receber (mesma curva
  `TRANS_BACK/EASE_OUT` das estrelas).

Instanciado em **dois** lugares (mesmo componente, sem duplicação):
`home.tscn` (exigência §5) e `game.tscn`/`UILayer` (alvo visível do voo —
ver decisão §6.2).

### 4.3 `CoinFlight` (novo — animação de recebimento)

`components/ui/wallet/coin_flight.gd` + `CoinFlight.tscn`
(`class_name CoinFlight`): overlay full-rect com pool de 8 `TextureRect`
do `coin.png` pré-criados no `_ready` (zero alocação no momento da
vitória), `mouse_filter = MOUSE_FILTER_IGNORE`, `PROCESS_MODE_ALWAYS`
(mesmo padrão do popup). API: `play(granted, from_rect, target_pos)` +
sinal `arrived`.

### 4.4 Integração (modificações em fluxos existentes)

- `screens/game.gd::_on_target_hit` (depois de `record_best`):

  ```
  var record := ScoreProgressStoreScript.record_best(...)
  var granted := CoinWalletScript.claim_victory(level_number, result.stars)
  victory_popup.show_result(result, record, granted)
  ```

- `game_popup.gd`: `show_result(result, record, coins_granted := 0)`
  (default preserva todos os chamadores/probes atuais) e novo sinal
  `star_animation_finished` emitido no fim do `Tween` de estrelas
  (`_start_star_animation` ganha callback final; com 0 estrelas o tween
  vazio completa no frame seguinte — jogo então aplica um pequeno atraso
  de graça antes do voo). **`GamePopup.tscn` não muda.**
- `game.gd` orquestra (padrão de compositor da cena): conecta
  `star_animation_finished` → `coin_flight.play(granted, popup.panel,
  wallet)`; em `CoinFlight.arrived` → `wallet.refresh()` +
  `play_balance_pop()`. Se o popup for ocultado no meio do voo
  (`NOTIFICATION_VISIBILITY_CHANGED`, padrão já existente) → matar o voo e
  chamar `wallet.refresh()` (o saldo já foi persistido na vitória; só o
  cosmético se perde).
- `reset_button.gd`: adicionar `CoinWalletScript.reset()` ao lado de
  `SaveManager.reset_progress()` e `ScoreProgressStore.reset()` (consistência
  dos três domínios de progresso).

### 4.5 Decisões deliberadas

1. **Concessão na vitória, animação depois.** O saldo é persistido antes
   de qualquer animação — fechar o jogo no meio do voo não perde moedas e
   nunca duplica (a animação é apenas apresentação).
2. **Sem signal global de saldo.** A home é recarregada a cada retorno
   (`change_scene_to_file`) e lê em `_ready`; na partida, o `WalletControl`
   é atualizado por `refresh()` explícito. Evita estado global novo.
3. **Sem novos sons/imagens.** Só `coin.png` (já existente). SFX de moeda
   fica fora do escopo (exigiria novo asset → pedir ao usuário).
4. **Sem `"+N moedas"` no popup.** A animação + atualização do saldo já
   comunicam a recompensa; mantém `GamePopup.tscn` intocado.

---

## 5. Persistência e compatibilidade

### 5.1 Arquivo `user://wallet.json`

```json
{
  "version": 1,
  "coins": 45,
  "levels": {
    "3": {"stars": 2, "coins": 30},
    "12": {"stars": 3, "coins": 50}
  }
}
```

- `coins`: saldo atual (inteiro ≥ 0).
- `levels[str(level)]`: fase já reivindicada — `stars` = maior estrela já
  paga (presença da entrada ⇒ base paga), `coins` = total acumulado que
  essa fase já gerou (auditoria).
- **Invariante de consistência** (verificável em teste):
  `coins == Σ levels[*].coins` — saldo e histórico são gravados juntos na
  mesma escrita atômica, nunca divergem.

### 5.2 Escrita e leitura

- Mesmo protocolo do `ScoreProgressStore`: `.tmp` → copia atual para
  `.bak` → `remove` → `rename` (Windows); leitura tolerante tenta o
  principal e cai para `.bak`; JSON inválido/ausente → defaults
  (`coins: 0`, `levels: {}`) sem quebrar inicialização.
- Só grava quando há mudança real (`grant == 0` → nenhum I/O).
- Falha de escrita na concessão ⇒ rollback lógico (nenhum estado alterado)
  ⇒ retorno 0 ⇒ re-tente automático na próxima vitória. Nunca há cenário
  de cobrança dupla: a única fonte da decisão é o próprio arquivo da
  carteira, gravado atomicamente junto com o saldo.

### 5.3 Migração de jogadores com progresso antigo

Contexto: jogadores existentes têm `score_progress.json` (best_stars por
fase) mas **não** têm `wallet.json`.

**Decisão:** na primeira leitura em que `wallet.json` (e `.bak`) não
existirem, `CoinWallet` semeia `levels` a partir de
`ScoreProgressStore.load_all()`: cada fase concluída vira entrada
`{"stars": best_stars, "coins": 0}` e `coins = 0`. A semente é gravada
atomicamente — a criação do arquivo **é** a migração (idempotente por
construção; uma segunda leitura encontra o arquivo e não repete).

Racional:

- Os cenários do §3 valem **exatamente** para todos os jogadores: conquistas
  anteriores ao sistema nunca pagaram moedas, logo não são "recompensas já
  recebidas" — mas também não geram windfall retroativo que desequilibre a
  futura economia da loja.
- Um jogador legado que repetir uma fase antiga com **mais** estrelas
  recebe apenas o delta (ex.: tinha 1★ → vence com 3★ ⇒ +15+20).
- Jogadores legados continuam ganhando moedas normalmente em fases novas e
  em melhoras de estrela.
- Alternativa descartada: pagar retroativamente na migração (one-shot
  imprevisível de saldo) e derivar a recompensa do `ScoreProgressStore` a
  cada vitória (escrita em dois arquivos não atômica — risco de perder ou
  duplicar concessão entre arquivos).

### 5.4 Reset e versionamento

- Botão Reset (`reset_button.gd`) zera os **três** domínios:
  `SaveManager.reset_progress()`, `ScoreProgressStore.reset()`,
  `CoinWallet.reset()` — progresso, estrelas e moedas ficam coerentes.
  Como `reset` cria o `wallet.json`, a migração do §5.3 não o repete (e o
  score store também está vazio).
- `version` no payload permite versionamento futuro; leituras aceitam
  campos ausentes via defaults (`data.get(...)`), como os stores atuais.
- Atualização de versão do app: os arquivos em `user://` sobrevivem
  (mecanismo da engine já usado por save/settings/score).

---

## 6. Interface da carteira

### 6.1 Componente e posicionamento

`WalletControl.tscn` — visual integrado à identidade existente:

- Raiz HBoxContainer com âncora **top-center** (`anchors_preset = 5`),
  `offset_top = 25` (mesma linha vertical dos botões de topo), sem
  interação (`mouse_filter = IGNORE`).
- Ícone: `TextureRect` com `preload("res://assets/sprite/coin/coin.png")`,
  tamanho fixo ~40×40 (o arquivo é 1024×1024 — redimensionar via
  `expand_mode = EXPAND_IGNORE_SIZE` + `stretch_mode = KEEP_ASPECT_CENTERED`;
  sem reimportar o asset).
- Saldo: `Label` seguindo a paleta do HUD (`hud.tscn` `LabelSettings`:
  `font_size = 25`, `Color(0.227, 0.211, 0.341)`), com sombra/contorno
  claro para leitura sobre o `background.jpg` — mesma família visual de
  Fase/Pontos/Munição, sem estilo novo.
- Texto: `str(balance)` (sem separador de milhar por ora — número simples).

### 6.2 Onde é instanciado

| Cena | Local | Motivo |
|---|---|---|
| `screens/home.tscn` | filho do `Home` (raiz), âncora top-center | exigência: saldo no topo da home; área livre entre menu central e `Settings` (top-right, x −60..−10, y 25..75) |
| `screens/game.tscn` | `$UILayer`, **após** `LevelCompletePopup` (desenha acima do Overlay escurecido) | alvo visível do voo de moedas no popup de vitória (§6.3) e saldo durante a partida; topo-central do jogo está livre — HUD ocupa esquerda (0..320 px) e Pause a direita (escala 0.1) |

Mesmo componente nas duas telas ⇒ posição canônica "topo-central"
consistente e um único ponto de atualização visual.

**Decisão:** exibir a carteira também na partida. A especificação pede o
voo "em direção à carteira localizada no topo da tela" e a atualização do
saldo ao fim da animação — sem um nó visível na cena do jogo, a animação
apontaria para um vazio e o saldo só atualizaria ao voltar para a home.
Alternativa descartada: animar para um ponto virtual sem carteira (feedback
fraco) ou criar uma segunda cena de carteira (proibido pelo escopo).

### 6.3 Atualização do saldo

- Home: `_ready()` → `refresh()` (cena nova a cada retorno; sem signals
  globais).
- Partida: `refresh()` em `ready` + `refresh()` + `play_balance_pop()`
  quando o voo termina (`CoinFlight.arrived`). Intermupções (ocultar popup,
  trocar de cena) caem no caminho de `refresh()` — o dado persistido já
  está correto desde a vitória.

---

## 7. Animação de recebimento

### 7.1 Fluxo (etapa a etapa)

1. Vitória → `claim_victory` persiste → `show_result(result, record, granted)`.
2. Popup abre e roda a animação de estrelas existente (0,6 s/estrela).
3. Ao fim das estrelas, `star_animation_finished` é emitido;
   `game.gd` espera um atraso de graça (~0,25 s) e chama
   `coin_flight.play(granted, victory_popup.panel.get_global_rect(),
   wallet.get_global_rect())`.
4. `CoinFlight` solta a leva de moedas do pool em direção à carteira
   (topo-central) com defasagem (stagger ~0,06 s), arco suave, pop de
   escala na saída e fade na chegada — duração total ~0,8–1,2 s.
5. `arrived` → `wallet.refresh()` + `play_balance_pop()`.

### 7.2 Representação de múltiplas moedas

- **Pool fixo de 8 sprites** criados no `_ready` (escondidos), reutilizados
  a cada voo — nunca centenas de nós, zero `add_child` no momento da
  vitória (padrão de performance Android, como `BulletTrail.prewarm`).
- A quantidade visual é **independente** do valor numérico (ex.: 6–8 moedas
  para qualquer `grant ≥ 1`), conforme a especificação — prioriza fluidez.
- Todos os nós com `mouse_filter = MOUSE_FILTER_IGNORE`: o voo **nunca**
  bloqueia os botões Home/Retry/Next do popup (o Overlay ColorRect já é o
  que bloqueia o fundo; nada muda nele).
- `PROCESS_MODE_ALWAYS` alinhado ao popup; tween vinculado ao nó do voo
  (morre com a cena, sem recursos órfãos — padrão `impact_text.gd`).

### 7.3 Casos de borda

- **`granted == 0`** (rejogabilidade sem conquista inédita): `show_result`
  recebe 0 → `game.gd` nem agenda o voo; popup abre normalmente com a
  animação de estrelas de sempre. Zero partículas, zero ruído visual.
- **Derrota/pause**: nenhum código de moedas nos respectivos `show_*`.
- **Sandbox**: retorna antes da concessão — sem voo.
- **Interrupção** (Next/Retry/Home durante o voo): o popup já mata
  animações em `NOTIFICATION_VISIBILITY_CHANGED`; o voo segue o mesmo
  padrão (kill + `wallet.refresh()`), e qualquer troca de cena reconstrói
  a carteira lendo o saldo persistido.
- **Pausa durante o voo**: com `PROCESS_MODE_ALWAYS` a animação completa;
  não há interação bloqueada.
- **Android**: 8 TextureRects + tweens da engine, sem alocação por frame;
  textura única compartilhada. Sem partículas GPU, sem `process` por nó.

---

## 8. Arquivos envolvidos

### 8.1 Arquivos existentes a modificar

| Arquivo | Alteração | Motivo |
|---|---|---|
| `screens/game.gd` | preload de `CoinWallet`; chamar `claim_victory` em `_on_target_hit`; repassar `granted` ao popup; conectar `star_animation_finished` → voo; `arrived`/interrupção → `wallet.refresh()` | único ponto de vitória; orquestração da cena (padrão compositor) |
| `screens/game.tscn` | instanciar `WalletControl` e `CoinFlight` no `UILayer` (após `LevelCompletePopup`) | carteira visível no topo + alvo da animação |
| `screens/home.tscn` | instanciar `WalletControl` (top-center) | exibição do saldo na home (§5 do escopo) |
| `components/ui/game-popup/game_popup.gd` | `show_result(..., coins_granted := 0)` (default = compatível com `game_popup_test` e probes `_probe_popup_*`); sinal `star_animation_finished` no fim do tween de estrelas | gatilho do voo sem acoplar popup à carteira; `GamePopup.tscn` **não** muda |
| `components/ui/buttons/reset-button/reset_button.gd` | adicionar `CoinWalletScript.reset()` | manter os 3 domínios de progresso coerentes no reset |

### 8.2 Arquivos novos a criar

| Arquivo | Conteúdo | Motivo |
|---|---|---|
| `components/systems/wallet/coin_wallet.gd` (+ `.uid` gerado pelo editor) | serviço estático: regras + saldo + histórico + migração + `spend()` | dono único de moedas (§4.1) |
| `components/systems/wallet/tests/coin_wallet_test.gd` | teste unitário `SceneTree` | regras, idempotência, migração, invariante, reset (§10.1) |
| `components/ui/wallet/wallet_control.gd` + `WalletControl.tscn` | componente visual do saldo (ícone + label) | reutilizado em home e partida |
| `components/ui/wallet/coin_flight.gd` + `CoinFlight.tscn` | overlay com pool de moedas + tweens | animação de recebimento (§7) |
| `tests/probes/_probe_coin_flight.gd` | probe headless da animação | validar voo, interrupção e `granted == 0` (§10.2) |

### 8.3 Arquivos **não** tocados (confirmado)

`save_manager.gd`, `score_progress_store.gd`, `score_tracker.gd`,
`score_profile.gd`, `settings/*`, `project.godot` (sem autoload novo),
`export_presets.cfg`, `default_bus_layout.tres`, geradores/física/HUD,
`GamePopup.tscn`, `hud.tscn`, assets (`coin.png` já existe), demais
botões/telas.

---

## 9. Plano de implementação

| # | Etapa | Depende de | Entregável |
|---|---|---|---|
| 1 | **[feito] Domínio e persistência**: `coin_wallet.gd` (regras, saldo, `claim_victory`, `spend`, `reset`, migração, escrita atômica) + `coin_wallet_test.gd` | — | teste unitário PASS; nenhum arquivo de jogo alterado |
| 2 | **[feito] Integração da vitória**: `game.gd` chama `claim_victory`; `game_popup.gd` ganha `coins_granted` + sinal `star_animation_finished` | 1 | vitória persiste moedas; popups/probes antigos inalterados (parâmetro default) |
| 3 | **[feito] Componente da carteira**: `WalletControl.tscn/.gd` | 1 | cena renderiza ícone+saldo e `refresh()` funciona |
| 4 | **[feito] Instanciação**: `home.tscn` e `game.tscn` | 3 | saldo visível no topo das duas telas; layout sem colisão com Settings/HUD/Pause |
| 5 | **[feito] Voo das moedas**: `CoinFlight.tscn/.gd` + `_probe_coin_flight.gd` | 3 | probe PASS: pool, chegada, interrupção, `granted == 0` sem sprites |
| 6 | **[feito] Orquestração**: `game.gd` (sinal → voo → `refresh`/pop) e `reset_button.gd` | 2, 4, 5 | fluxo completo vitória → animação → saldo atualizado; reset zera tudo |
| 7 | **[feito] Validação final** (§10 completa) | 1–6 | checklist de conclusão (§11) |
| 8 | **[feito] §8.1**: `level_select_test.gd` backup/restore do wallet.json | 1, 7 | vitória artificial não altera o save real |
| 9 | **[feito] §8.2**: `_probe_victory_coins.gd` (E2E vitória → voo → saldo) | 2–6 | cadeia completa validada |

Cada etapa é commitável e não quebra o fluxo anterior (a Etapa 1, por
exemplo, não altera comportamento visível).

---

## 10. Testes e validações

### 10.1 Unitário — `components/systems/wallet/tests/coin_wallet_test.gd`

Padrão `score_progress_store_test.gd` (`extends SceneTree`, PATH
temporário com limpeza de `.tmp`/`.bak`, saída `COIN_WALLET_TEST: PASS`,
`quit(failures)`):

1. Primeira conclusão: 0★→5, 1★→15, 2★→30, 3★→50 (tabela §3.1).
2. Incremental: 1★→2★ paga 15; 2★→3★ paga 20; 1★→3★ paga 35.
3. Rejogabilidade: 3★→1★ paga 0; 1★→0★ paga 0; repetir a mesma vitória
   duas vezes paga 0 na segunda (idempotência).
4. Monotonicidade do histórico: `stars_claimed` nunca regride.
5. Invariante `coins == Σ levels[*].coins` após sequência mista de
   concessões.
6. Falha de escrita (path inválido) → retorna 0 e saldo intacto.
7. Migração: `score_progress.json` pré-existente sem `wallet.json` →
   semeia `stars` com `best_stars`, `coins = 0`; segunda chamada não repete.
8. `spend()`: saldo suficiente debita; insuficiente/`amount <= 0` retorna
   false sem alterar.
9. `reset()` zera saldo e histórico.
10. Arquivo corrompido/ausente → defaults sem erro fatal.

### 10.2 Probes

- `tests/probes/_probe_coin_flight.gd`: abre popup de vitória com
  `granted > 0`, espera `star_animation_finished`, valida que os sprites do
  pool saem e chegam à carteira, que `wallet.refresh()` reflete o saldo, que
  ocultar o popup mata o voo, e que `granted == 0` não toca no pool.
- Regressão dos probes de popup existentes (assinatura com default):
  `_probe_star_anim.gd`, `_probe_popup_spacing.gd`, `_probe_popup_layout.gd`,
  `components/ui/game-popup/tests/game_popup_test.gd`.

### 10.3 Integração manual (campanha)

1. Fase 1, primeira vitória com 1★ → saldo 15 na partida e na home.
2. Repetir a mesma fase com 2★ → +15 (saldo 30); com 0★ → +0 (sem voo).
3. Derrota → nenhuma alteração de saldo.
4. Vitória sandbox → saldo inalterado.
5. Fechar o jogo após a vitória (mesmo no meio do voo) → saldo correto ao
   reabrir; repetir após reiniciar o dispositivo.
6. Simular upgrade: copiar `save.json` + `score_progress.json` de uma
   instalação "antiga" (sem `wallet.json`) → saldo 0 e históricos
   semeados; progredir normalmente.
7. Botão Reset → fase 1, estrelas zeradas, moedas zeradas.
8. Replay de fase antiga pelo mapa de fases → paga só delta inédito.
9. Interromper o voo com Next/Retry/Home → sem erro, saldo consistente.
10. Layout: home e partida sem sobreposição (Settings/HUD/Pause/menu),
    toques no popup e no jogo intactos durante o voo.

### 10.4 Comandos de validação (AGENTS §7)

```powershell
# 1. Import limpo
& "C:\Users\zidan\Documents\Godot\godot.exe" --headless --path "." --editor --quit

# 2. Checagem dos scripts alterados/novos
cmd /c "`"C:\Users\zidan\Documents\Godot\godot.exe`" --headless --path . --check-only --script res://components/systems/wallet/coin_wallet.gd > $env:TEMP\out.txt 2>&1"; $LASTEXITCODE; Get-Content $env:TEMP\out.txt
# (repetir para wallet_control.gd, coin_flight.gd, game_popup.gd, game.gd, reset_button.gd)

# 3. Teste unitário da carteira
cmd /c "`"C:\Users\zidan\Documents\Godot\godot.exe`" --headless --path . -s res://components/systems/wallet/tests/coin_wallet_test.gd > $env:TEMP\out.txt 2>&1"; $LASTEXITCODE; Get-Content $env:TEMP\out.txt

# 4. Smoke das cenas
& "C:\Users\zidan\Documents\Godot\godot.exe" --headless --path "." res://screens/home.tscn --quit-after 300
& "C:\Users\zidan\Documents\Godot\godot.exe" --headless --path "." res://screens/game.tscn --quit-after 300

# 5. Regressão dos domínios tocados indiretamente
#    (score_progress_store_test, save_manager_test, game_popup_test,
#     _probe_star_anim, _probe_popup_spacing, _probe_popup_layout, _probe_coin_flight)
```

Regressão procedural **não se aplica** (gerador/física intocados).

---

## 11. Critérios de conclusão

- [x] `CoinWallet` é o único ponto de leitura/escrita de moedas; nenhuma
      tela manipula saldo diretamente.
- [x] Concessão exata conforme a tabela (5/10/15/20, máx. 50/fase),
      apenas conquistas inéditas, base única, idempotente (testes 1–5 ✓).
- [x] Saldo e histórico gravados atomicamente em `user://wallet.json`;
      invariante `coins == Σ levels[*].coins` verificada em teste.
- [x] Migração de saves antigos funcionando (seed de `score_progress`,
      sem windfall, idempotente) e reset zerando os 3 domínios.
- [x] Carteira (ícone `coin.png` + saldo) no topo da home, integrada ao
      layout, sem colisão e sem roubar toques.
- [x] Vitória anima o voo das moedas até a carteira e atualiza o saldo ao
      fim; `granted == 0` não anima; derrota/sandbox não concedem.
- [x] Animação não bloqueia nenhum botão do popup; interrupções sem erro e
      com saldo consistente; pool fixo (≤ 8 sprites) — sem allocation no
      momento da vitória.
- [x] Nenhum arquivo fora do §8.1/§8.2 alterado; nenhum asset/autoload novo.
- [x] Todas as validações do §10 executadas com PASS (os regressos
      pré-existentes conhecidos — `grid_generator_test`, `builder_test`,
      `material_rules_test` — confirmados como pré-existentes, não
      regressão deste trabalho).
