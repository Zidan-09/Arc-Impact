# Plano técnico — Loja interna do jogo

> Documento de planejamento (**etapa atual: apenas estrutura visual + navegação**).
> Substitui o planejamento anterior do sistema de moedas (já implementado;
> histórico preservado no git). Fonte de verdade: o código do projeto. Todos os
> caminhos, APIs e valores abaixo foram verificados por leitura real dos arquivos.

---

## 0. Escopo desta etapa (resumo executivo)

| Nesta etapa (implementar agora) | Etapas futuras (apenas preparar/ planejar) |
|---|---|
| Tela `screens/shop.tscn` + `screens/shop.gd` com 5 seções e navegação por abas | Produtos reais (cards, preços, descrições, imagens, estados de aquisição) |
| Botão da loja na home (`ShopButton`) | Compras com moedas (`CoinWallet.spend`, registro de aquisição) |
| Pílula de moedas como atalho → loja na seção **Moedas** | Pacotes de moedas com dinheiro real (Google Play Billing) |
| Saldo (pílula `WalletControl`) visível na loja | Remoção de anúncios efetiva, anúncios |
| Estados vazios ("EM BREVE") polidos por seção | Carregamento/indisponibilidade de catálogo remoto |
| Sinal `shop_pressed` no `WalletControl` | Backend de compras, restauração de compras, receipt validation |
| — (nenhuma persistência nova) | `ShopCatalog`, `ShopOwnershipStore`, `ProductCard`, etc. |

**Restrições desta etapa:** não criar produtos fictícios, não implementar
consumo de moedas, pagamentos, anúncios, não alterar o funcionamento do
`CoinWallet`, não criar segunda implementação de saldo.

---

## 1. Diagnóstico da arquitetura atual

### 1.1 Cenas e telas

- Tela inicial: `screens/home.tscn` (**não tem script** — não existe
  `home.gd`). A navegação vive dentro dos próprios componentes de botão.
- Telas de menu seguem um padrão comum (verificado em `settings.tscn`,
  `levels.tscn`, `custom_levels.tscn`):
  ```
  Root (Control, anchors_preset=15 full-rect, script da tela)
  ├── Background   ← instância de components/environment/background/levels/Background.tscn
  ├── Dim          ← ColorRect full-rect, ex. Color(0.02,0.02,0.06,0.45), mouse_filter=2
  ├── Header       ← Control top-wide (offset_bottom≈100), mouse_filter=2
  │   ├── Back     ← HBoxContainer top-left (offsets 18,26–240,74), separation 10–12
  │   │   ├── Home ← TextureButton 44–48px, texture_normal=back/inactive_back.png,
  │   │   │          texture_pressed=back/active_back.png, ignore_texture_size=true,
  │   │   │          stretch_mode=5, tooltip_text="Voltar para a home"
  │   │   └── BackLabel ← Label "VOLTAR", font press-start-2p, 12–14px,
  │   │                    cor Color(0.95,0.9,1,0.75)
  │   └── Title    ← Label full-width centralizado, font_size 36–40
  └── (conteúdo da tela: Painel/Mapa/etc.)
  ```
- Viewport base 1280×720, `stretch=canvas_items`, `aspect=expand`
  (`project.godot`) — layout deve funcionar em landscape Android.

### 1.2 Navegação entre telas

- **Não há helper, back-stack ou transição compartilhada.** Padrão único:
  `get_tree().change_scene_to_file("res://screens/xxx.tscn")` com
  `const XXX_SCENE := "res://..."` no topo de cada script (35 ocorrências).
- Som de navegação: `InterfaceSoundManager.pluck()` (autoload
  `InterfaceSounds`) chamado **imediatamente antes** do `change_scene_to_file`
  — é autoload justamente porque o botão é liberado junto com a cena.
  Seleções usam `InterfaceSoundManager.select_sound()` (`levels.gd`).
- Estado entre cenas = `static var` no script (sobrevive à troca de cena):
  `game.gd` (`requested_level`, `return_scene`, trio sandbox) e
  `SandboxEditorState`. **Esse é o mecanismo a repetir para pedir a seção da
  loja.**
- Retorno ao home é sempre explícito: `change_scene_to_file("res://screens/home.tscn")`.
- Só `game.tscn` tem transição com véu (EntryVeil); telas de menu trocam
  instantaneamente — a loja seguirá o padrão de menu (troca instantânea).

### 1.3 Botões de menu (padrão a copiar)

- Cena = raiz `TextureButton` + par de sprites `inactive_*.png`
  (`texture_normal`) / `active_*.png` (`texture_pressed`), sem atlas, sem
  `texture_hover`; `ignore_texture_size=true`, `stretch_mode=5`
  (`KEEP_ASPECT_CENTERED`), tamanho via `custom_minimum_size`/offsets.
- Script:
  ```gdscript
  extends TextureButton
  const SOME_SCENE := "res://screens/xxx.tscn"
  func _ready() -> void:
      pressed.connect(_on_pressed)
  func _on_pressed() -> void:
      InterfaceSoundManager.pluck()
      get_tree().change_scene_to_file(SOME_SCENE)
  ```
- Não existe classe base nem theme compartilhado: é **convenção replicada por
  componente** (`play-button`, `levels-button`, `settings-button`,
  `custom-button`...). O anel de foco gamepad é feito com `focus_neighbor_*`
  declarado em `home.tscn` (Play ⇄ Levels ⇄ Settings).

### 1.4 Pílula de moedas (`WalletControl`)

- `components/ui/wallet/wallet_control.gd` (`class_name WalletControl`,
  `extends PanelContainer`) + `WalletControl.tscn`.
- Instanciada em **`screens/home.tscn`** (child direto, sem overrides →
  `reward_only=false`, sempre visível) e em **`screens/game.tscn`**
  (`reward_only=true`, nasce oculta).
- Árvore: `Wallet (PanelContainer)` → `Row (HBoxContainer)` → `CoinIcon`
  (36×36, `assets/sprite/coin/coin.png`) + `Balance (Label, font_size 30)`
  + `AddButton (Button, visible=false, text="+")`.
- **Todos os nós estão com `mouse_filter=2 (IGNORE)`** — a pílula nunca
  intercepta toque (regra documentada no próprio script: não roubar mira).
- API pública: `refresh()`, `play_balance_pop()`, `play_reward_granted(n)`,
  `complete_reward()`, `cancel_reward()` e **`signal add_pressed`** (emitido
  pelo "+" oculto; **zero consumidores no código — reservado para loja**).
- O script já documenta: *"sem signal global de saldo"* — consumidores chamam
  `refresh()` quando precisam.
- Saldo lido via `preload(".../coin_wallet.gd").balance()`.

### 1.5 Sistema de moedas (`CoinWallet`)

- `components/systems/wallet/coin_wallet.gd` — `class_name CoinWallet`,
  `extends RefCounted`, **100% `static func`, sem Node, sem signals**.
- API: `balance()`, `claim_victory(level, stars)`, `coins_for_victory(...)`,
  **`spend(amount) -> bool`** (existe, sem nenhum chamador — documentado como
  "débito para a futura loja"), `reset()`, `load_wallet()`.
- Persistência `user://wallet.json`, escrita atômica tmp→bak→rename, invariante
  `coins == Σ levels[*].coins`.
- Mesmo padrão de `ScoreProgressStore` / `SaveManager` / `SettingsManager`:
  store estático, sem cache, sem notificação — quem precisa re-lê do disco.
- **Nenhum consumidor lê os `.json` diretamente** — só via `CoinWallet`.

### 1.6 Identidade visual

- **Fonte única:** `assets/font/press-start-2p/press_start_2p_regular.ttf`,
  aplicada por `theme_override_fonts/font` por nó (não há theme global em
  `project.godot` nem `.tres` de tema no projeto).
- Neon = `StyleBoxFlat` (borda + `shadow_color` roxo como glow) e
  `font_outline_color`/`font_shadow_color` nos Labels. **Sem shaders de glow
  em UI** (shader só em power-slider e fire-button).
- Paleta principal usada nas telas de menu:

  | Cor (hex) | Uso |
  |---|---|
  | `#22D3EE` ciano | título "FASES" (levels/custom), com sombra `#D946EF` |
  | `#D76BFD` rosa-lilás | título settings (outline `#5C1A8C`) |
  | `#A65CF5` lilás | borda de frame interno |
  | `#7B40D6` roxo médio | borda de painel |
  | `#732ED9 @35%` | shadow/glow de painel (`shadow_size=18`) |
  | `#120821 @97%` | fundo de painel (settings) / `#140D21 @95%` (custom) |
  | `#0D051A/#020206 @45%` | Dim full-screen |
  | `#F2E6FF @75%` | texto secundário ("VOLTAR", subtítulos) |
  | `#F59E0B` âmbar | hints |
  | `#232349` / `#69378C` / `#E6DCF5` | pílula do wallet (fundo/borda/texto) |
- Tamanhos de fonte: título de tela 36–40, seções 18, "VOLTAR" 12–14,
  saldo 30, hints 20.
- Padrão de painel neon (settings.tscn): `StyleBoxFlat_panel` (fundo quase
  preto roxo, borda 2px `#7B40D6`, radius 20, shadow roxo) + filho `Frame`
  (`draw_center=false`, borda 3px `#A65CF5`, radius 15) = moldura dupla.

### 1.7 Assets da loja (já fornecidos)

- `assets/sprite/buttons/store/inactive_store.png` (estado normal) e
  `assets/sprite/buttons/store/active_store.png` (estado pressionado) — banner
  "LOJA" + carrinho neon; **seguem exatamente a convenção
  `inactive_*`/`active_*` dos demais botões**.
- Proporção: exportados em **242:100** (`1549×640` nos dois), a mesma da
  caixa do botão no menu (`custom_minimum_size` 242×100), para que o
  `stretch_mode=5` (KEEP_ASPECT_CENTERED) desenhe o pill de ponta a ponta
  como PLAY/FASES. Originais eram ~1344×756 (16:9 com 20% de folga vertical)
  e saíam 178×100 — 73% da largura da caixa.
- Importados pelo editor (`.png.import` gerados); a pasta antiga
  `assets/sprite/store/` foi removida — caminho canônico é
  `assets/sprite/buttons/store/`.

### 1.8 Menções existentes a loja (gatilhos já previstos)

- `docs/PRD.md`: UC-06 "Gerenciar Loja / Cosméticos", RF-010, RN-08;
  IAP "fora de escopo do MVP" (mas a ser suportado).
- `docs/GDD.md` §Metagame: skins de canhão, trails, temas de UI.
- `wallet_control.gd`: botão "+" oculto — "quando houver loja".
- `coin_wallet.gd`: `spend()` — "débito para a futura loja".
- `AGENTS.md` §5.9: `add_pressed` e `spend()` "prontos p/ loja futura".
- **Não existe nenhuma cena/script de loja hoje** (grep shop/loja/store → 0
  em `.gd`/`.tscn`).

---

## 2. Proposta de implementação

Integração mínima e coerente com a arquitetura:

1. **Nova tela** `screens/shop.tscn` + `screens/shop.gd`, construída sobre o
   padrão exato das telas de menu (Background + Dim + Header/Back/Title +
   pílula do wallet + painel neon de conteúdo).
2. **Cinco seções** como abas (botões `toggle_mode` + `ButtonGroup`) dentro
   da própria tela; `shop.gd` alterna o conteúdo do painel. Nenhuma cena por
   seção nesta etapa.
3. **Botão da loja na home** como componente `ShopButton` seguindo a convenção
   de botões (par de sprites fornecidos + `pluck()` + `change_scene_to_file`).
4. **Pílula de moedas vira atalho**: `WalletControl` ganha
   `signal shop_pressed` (mantém `add_pressed` intacto) e passa a receber
   toque (mudança de `mouse_filter` só no nó `Row`, sem efeito colateral de
   layout). Quem hospeda a pílula decide a ação: home → abre a loja na seção
   **Moedas**; loja → apenas troca para a seção **Moedas**; jogo → abre a
   loja com teardown mínimo.
5. **Estado entre cenas** para pedir a seção: `static var requested_section`
   em `shop.gd` — mesmo mecanismo de `game.gd.return_scene`.
6. **Zero persistência nova e zero mudança no `CoinWallet`** nesta etapa.

### 2.1 Decisões concretas (com justificativa)

| # | Decisão | Por quê |
|---|---|---|
| D1 | Tela `screens/shop.tscn` com script `screens/shop.gd` (sem `class_name`) | Padrão das demais telas (`levels.gd`, `settings.gd`...); referenciada por `preload`/const de string |
| D2 | Abas = `Button` com `toggle_mode=true` + `ButtonGroup` + `StyleBoxFlat` | Não há sprites de aba e **não se deve inventar assets**; settings já usa pills de texto com `StyleBoxFlat` (ON/OFF, CtrlType) |
| D3 | Seção inicial do botão da home = **Skins** (primeira seção); pílula força **Moedas** | Padrão determinístico; pílula sempre cai em Moedas "independentemente da seção anterior" (o `static` é consumido em `_ready`) |
| D4 | Criar `screens/home.gd` novo (só com o wiring do wallet) | `home.tscn` não tem script; navegação por componente não serve aqui porque a pílula precisa de contexto (seção forçada). Arquivo novo, sem reescrever a home |
| D5 | Sinal **novo** `shop_pressed` no `WalletControl`; `add_pressed` continua intocado e oculto | `add_pressed` é do botão "+" (sem consumidor); misturar semânticas quebraria o hook existente |
| D6 | Tornar clicável apenas o nó `Row` (`mouse_filter=0 STOP`), raiz continua `IGNORE` | Sem mudança de layout (o `Row` já ocupa toda a pílula); filhos `IGNORE` deixam o evento subir para o pai; raiz `IGNORE` preserva o resto do comportamento |
| D7 | `game.gd` conecta o sinal com teardown mínimo (`paused=false` + `change_scene_to_file`) | Pílula só aparece no jogo durante a recompensa da vitória; cena inteira é liberada na troca (popup/flight/wallet morrem junto) — nenhum estado a limpar além do `paused` |
| D8 | Loja volta **sempre à home** (sem back-stack) | Projeto não tem back-stack; retorno explícito é a convenção |
| D9 | Sem novos arquivos `.json`/stores nesta etapa | Compras/aquisições são etapa futura; criar store vazio seria abstração prematura |
| D10 | Estados "loading/indisponível" **documentados como contrato, não implementados** | Hoje não há catálogo remoto nem async — não há o que carregar; implementar framework de estados agora seria complexidade prematura (só o estado vazio é real hoje) |

---

## 3. Estrutura da interface

### 3.1 Árvore de nós de `screens/shop.tscn`

```
ShopScreen (Control, anchors_preset=15, mouse_filter=2, script=res://screens/shop.gd)
├── Background            [instance components/environment/background/levels/Background.tscn]
├── Dim (ColorRect)       full-rect, color=Color(0.02,0.02,0.06,0.45), mouse_filter=2
├── Header (Control)      anchors_preset=10 (top-wide), offset_bottom=100, mouse_filter=2
│   ├── Back (HBoxContainer)  offsets (18,26)-(240,74), separation=10
│   │   ├── Home (TextureButton)  44×44, texture_normal=assets/sprite/buttons/back/inactive_back.png,
│   │   │        texture_pressed=.../active_back.png, ignore_texture_size=true, stretch_mode=5,
│   │   │        tooltip_text="Voltar para a home"
│   │   └── BackLabel (Label)  "VOLTAR", font press-start-2p, font_size=14,
│   │            font_color=Color(0.95,0.9,1,0.75), size_flags_vertical=4
│   └── Title (Label)     full-width centralizado, offset_top=26/bottom=82,
│            text="LOJA", theme_override_fonts/font=press-start-2p, font_size=40,
│            font_color=Color(0.133,0.827,0.933)            # ciano neon (padrão levels)
│            font_shadow_color=Color(0.851,0.275,0.937,0.9)  # sombra rosa = glow
│            shadow_offset_x/y=0, horizontal_alignment=1
├── Wallet                [instance components/ui/wallet/WalletControl.tscn]   ← sem overrides
├── Tabs (HBoxContainer)  anchors_preset=10 (top-wide), offset_top=112, offset_bottom=176,
│        alignment=1 (center), separation=12, mouse_filter=2
│   ├── Skins (Button)     toggle_mode=true, group=SectionGroup, custom_minimum_size≈(150,52)
│   ├── PowerUps (Button)  … text="POWER-UPS"
│   ├── Upgrades (Button)  … text="MELHORIAS"
│   ├── Coins (Button)     … text="MOEDAS"
│   └── NoAds (Button)     … text="SEM ANÚNCIOS"
├── Content (Panel)       anchors_preset=8 (center), ponto de partida offsets
│   │                     (±520, -170..+270) — acima do centro p/ não encostar nas abas;
│   │                     style=StyleBoxFlat_content (cópia do StyleBoxFlat_panel do settings:
│   │                     bg Color(0.07,0.03,0.13,0.97), borda 2px Color(0.48,0.25,0.84),
│   │                     corner_radius=20, shadow Color(0.45,0.18,0.85,0.35) size 18)
│   ├── Frame (Panel)      full-rect + margem 6px, draw_center=false,
│   │                      borda 3px Color(0.65,0.36,0.96), corner_radius=15
│   └── Margin (MarginContainer) full-rect, margins 48/36/48/44, mouse_filter=2
│       └── Body (VBoxContainer) separation=20, alignment=1 (center), mouse_filter=2
│           ├── SectionTitle (Label)  font press-start-2p 20, cor ciano Color(0.133,0.827,0.933),
│           │                         horizontal_alignment=1
│           └── EmptyState (VBoxContainer, alignment=1, separation=14, horizontal_alignment=1)
│               ├── EmptyTitle (Label)  "EM BREVE", font 24, cor Color(0.961,0.62,0.043)
│               │                        (âmbar, padrão hint), outline roxo
│               └── EmptyHint (Label)   font 14, cor Color(0.95,0.9,1,0.75), autowrap, alinhado
└── [connection] nenhum no .tscn — tudo conectado em _ready (convenção do projeto)
```

Recursos sub-resources do `shop.tscn` espelham `settings.tscn`
(`StyleBoxFlat_content`, `StyleBoxFlat_frame`, `ButtonGroup SectionGroup`,
ext_resource da fonte press-start-2p).

### 3.2 Estilo das abas (dentro da identidade neon)

`settings.gd` já constrói pills com `StyleBoxFlat` em runtime — mesmo
tratamento:

- **Inativa:** `bg Color(0.08,0.05,0.13,0.95)`, borda 2px `Color(0.48,0.25,0.84)`,
  radius 12, texto `Color(0.72,0.5,0.93)` (texto idle das pills), font 14.
- **Ativa (pressed/checked):** `bg Color(0.16,0.08,0.26)`, borda 2px
  `Color(0.133,0.827,0.933)` (ciano), texto `Color(0.4,0.93,1)`, sombra ciano
  `shadow_size 10 @30%` — o mesmo par roxo→ciano do resto do jogo.
- Mesmo `StyleBoxFlat` aplicado em `normal/hover/pressed/focus/disabled`
  (padrão `_apply_pill_style` de `settings.gd`).
- Alvo de toque ≥ 48px de altura (Android); `focus_mode` default p/ gamepad.
- Textos das abas: `SKINS`, `POWER-UPS`, `MELHORIAS`, `MOEDAS`,
  `SEM ANÚNCIOS`. Se em 1280px a soma estourar (Press Start 2P é monoespaçada
  ~1px/px de fonte), reduzir `font_size` para 12 e/ou padding para 16 —
  validar na etapa visual.

### 3.3 Textos das seções (status, sem inventar produtos)

`shop.gd` mantém dois `const Dictionary` indexados pelo enum — **copy de
status, não de produto** (nenhum nome de item, preço ou valor de moedas):

| Seção | `SectionTitle` | `EmptyHint` |
|---|---|---|
| Skins | `SKINS DO CANHÃO` | `Personalizações do canhão em preparação.` |
| Power-ups | `POWER-UPS` | `Itens de fase em preparação.` |
| Upgrades | `MELHORIAS DO CANHÃO` | `Melhorias permanentes em preparação.` |
| Coins | `MOEDAS` | `Pacotes de moedas disponíveis em breve.` |
| NoAds | `SEM ANÚNCIOS` | `Remoção de anúncios disponível em breve.` |

`EmptyTitle` = `EM BREVE` em todas. Se mais tarde qualquer texto precisar de
produto real, ele sai do catálogo (§7), não deste mapa.

### 3.4 Hierarquia e layout (resumo visual)

```
[ VOLTAR ]              LOJA                    (pílula: 🪙 saldo)
            SKINS | POWER-UPS | MELHORIAS | MOEDAS | SEM ANÚNCIOS
        ┌────────────────── painel neon (moldura dupla) ──────────────────┐
        │                     SKINS DO CANHÃO                             │
        │                          EM BREVE                               │
        │          Personalizações do canhão em preparação.               │
        └─────────────────────────────────────────────────────────────────┘
```

- Hierarquia: Título (40) > seção ativa (ciano) > conteúdo > hints.
- Adaptativo: tudo por anchors/containers (nenhum pixel fixo de tela);
  abas centralizadas sobrevivem a `aspect=expand`; painel central com offsets
  simétricos. Validar em 1280×720 e proporção 20:9.

---

## 4. Componentes e responsabilidades

### 4.1 Novos (esta etapa)

| Arquivo | Responsabilidade |
|---|---|
| `screens/shop.tscn` + `screens/shop.gd` | Tela: monta layout, gerencia `ButtonGroup` das abas, troca `SectionTitle`/`EmptyHint`, consome e zera `static requested_section`, conecta back e a pílula. Sem lógica de compra |
| `components/ui/buttons/shop-button/ShopButton.tscn` + `shop_button.gd` | Raiz `TextureButton` com `assets/sprite/buttons/store/inactive_store.png`/`active_store.png`, `ignore_texture_size=true`, `stretch_mode=5`, `custom_minimum_size` na linha do menu (ver §5.1); script = cópia do padrão `levels_button.gd` apontando para `SHOP_SCENE` |
| `screens/home.gd` (novo) | Só wiring: `@onready var wallet := $Wallet`; `wallet.shop_pressed.connect(_on_wallet_shop_pressed)` → define seção **Moedas** e troca de cena. Não toca em mais nada da home |

### 4.2 Modificados (esta etapa)

| Arquivo | Mudança | Risco |
|---|---|---|
| `screens/home.tscn` | + ext_resource `ShopButton.tscn`; + nó `Shop` no `VBox` (após `Levels`); + ext_resource/script `home.gd` no root; ajustar `focus_neighbor_*` do anel Play→Levels→Shop→Settings | Baixo — aditivo; VBox já é o local dos botões de menu |
| `components/ui/wallet/wallet_control.gd` | + `signal shop_pressed`; `Row` com `mouse_filter=0` (de 2); handler que emite o sinal; atualizar comentário do docstring ("loja futura" → "loja: shop_pressed") | Baixo — sem mudança de layout/API existente; `add_pressed` intacto |
| `components/ui/wallet/WalletControl.tscn` | `Row.mouse_filter = 0` (linha única) | Baixo — só esse nó muda |
| `screens/game.gd` | + `wallet.shop_pressed.connect(_on_wallet_shop_pressed)`; handler: `get_tree().paused=false` + `change_scene_to_file(SHOP_SCENE)` | Baixo — pílula do jogo só é visível durante a recompensa; nada de estado sobrevive à troca de cena |
| `AGENTS.md` | Após implementar: registrar loja na estrutura, fluxo e §5.9 (pílula) | Documental |

### 4.3 Reutilizados como estão (nenhuma modificação)

- `WalletControl`/`CoinFlight` (exibição e animação de saldo),
  `CoinWallet` (leitura via `balance()`), `Background.tscn` (levels),
  sprites `buttons/back/*`, fonte press-start-2p, `InterfaceSounds`
  (`pluck`/`select_sound`), padrão `StyleBoxFlat` de painel.
- **Não duplicar:** nenhum novo leitor de `wallet.json`, nenhum cache de
  saldo, nenhum "saldo local" na loja — a loja só instancia a pílula e chama
  `refresh()` (que ela mesma já faz em `_ready`).

### 4.4 Componentes futuros (NÃO criar agora — fronteiras já definidas)

| Componente (etapa futura) | Responsabilidade |
|---|---|
| `components/systems/shop/shop_catalog.gd` (static) | Definições de produtos por seção: `id, section, title, desc, price_coins | iap_product_id, asset_path`. Fonte única de dados (padrão `MaterialRules`) |
| `components/systems/shop/shop_ownership_store.gd` (static, `user://shop_owned.json`) | Itens adquiridos + flags (ex.: `ads_removed`); padrão `ScoreProgressStore` (versão, escrita atômica, monotonicidade) |
| `components/systems/shop/shop_purchase_backend.gd` (RefCounted base) | Fronteira de compras reais: `purchase(id)`, `restore()`, sinais `purchase_completed/failed/canceled`. Hoje: `StubPurchaseBackend`; futuro: `GooglePlayBillingBackend` (addon) |
| `components/ui/shop/product-card/ProductCard.tscn` + `.gd` | Card reutilizável: imagem, nome, descrição, preço (moeda ou R$), estados `owned/equippable/affordable/locked`, botão de compra |
| `components/ui/shop/` (seções) | Cada seção futura vira um `Control` filho de `Body`; a tela só troca visibilidade |

---

## 5. Fluxos de navegação

### 5.1 Home → Loja

```
home.tscn: VBox [Play, Levels, Shop(new)]
Shop (TextureButton) pressed
  → InterfaceSoundManager.pluck()
  → get_tree().change_scene_to_file("res://screens/shop.tscn")
```
- `shop_button.gd` é cópia literal do padrão de `levels_button.gd`
  (`const SHOP_SCENE := "res://screens/shop.tscn"`).
- Posição: terceiro item do `VBox` (abaixo de Levels), `custom_minimum_size`
  `Vector2(242,100)` (mesma largura da linha do menu; o banner ~1,77:1 é
  centralizado pelo `KEEP_ASPECT_CENTERED` — conferir o enquadramento ao
  implementar e ajustar para `Vector2(200,100)` se o respiro ficar ruim).
- Anel de foco (gamepad/teclado), ajustar em `home.tscn`:
  `Play.focus_neighbor_bottom = ../Shop`... na prática manter a cadeia
  `Play ⇄ Levels ⇄ Shop` e `Shop.focus_neighbor_bottom = ../../Settings`,
  `Settings.focus_neighbor_top = ../../Menu/VBox/Shop`.

### 5.2 Loja → Home (retorno)

- Botão `Header/Back/Home` (sprite `buttons/back/*`), em `shop.gd`:
  ```gdscript
  func _on_back_pressed() -> void:
      InterfaceSoundManager.pluck()
      get_tree().change_scene_to_file(HOME_SCENE)
  ```
  Idêntico a `settings.gd::_on_back_pressed`.

### 5.3 Pílula → Loja na seção Moedas

`WalletControl` (novo sinal):

```gdscript
signal shop_pressed          # novo; add_pressed continua como está

# em Row (agora mouse_filter=0): gui_input/click → emitir
func _on_row_gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed \
            and event.button_index == MOUSE_BUTTON_LEFT:
        shop_pressed.emit()
```
(Alternativa equivalente aceitável: conectar `gui_input` do `Row` em
`_ready` do próprio `WalletControl` — escolher a que ficar mais limpa, mas o
sinal e o dono são sempre o `WalletControl`.)

Consumidores:

1. **`screens/home.gd` (novo):**
   ```gdscript
   const ShopScript := preload("res://screens/shop.gd")

   func _on_wallet_shop_pressed() -> void:
       InterfaceSoundManager.pluck()
       ShopScript.requested_section = ShopScript.Section.COINS
       get_tree().change_scene_to_file(ShopScript.SHOP_SCENE)
   ```
2. **`screens/shop.gd` (dentro da loja):** troca direto de aba, sem troca de
   cena:
   ```gdscript
   func _on_wallet_shop_pressed() -> void:
       InterfaceSoundManager.select_sound()
       _select_section(Section.COINS)
   ```
3. **`screens/game.gd` (contexto de partida, pílula visível só na
   recompensa):**
   ```gdscript
   func _on_wallet_shop_pressed() -> void:
       get_tree().paused = false
       get_tree().change_scene_to_file(ShopScript.SHOP_SCENE)
   ```
   A cena do jogo é liberada por inteiro (popup, `CoinFlight`, pílula) — nenhum
   outro teardown é necessário; o retorno da loja é a home (D8).

### 5.4 Consumo do `static requested_section` (garantia da especificação)

```gdscript
# shop.gd
const HOME_SCENE := "res://screens/home.tscn"
const SHOP_SCENE := "res://screens/shop.tscn"
enum Section { SKINS, POWER_UPS, UPGRADES, COINS, NO_ADS }
static var requested_section: Section = Section.SKINS   # padrão game.gd

func _ready() -> void:
    _wire_buttons()
    _select_section(requested_section)   # aplica o pedido
    requested_section = Section.SKINS    # reseta — próxima abertura normal = Skins
```
Como cada visita é uma instância nova de cena, **toda abertura pela pílula
cai em Moedas independentemente da seção anterior** (D3), e uma eventual
memória futura de "última seção visitada" não conflita (só o reset importa).

---

## 6. Integração com o sistema de moedas

- **Leitura:** só via pílula instanciada (`WalletControl` →
  `CoinWallet.balance()`). A loja NÃO lê saldo diretamente, não guarda cópia,
  não cria service paralelo.
- **Exibição:** a instância na loja nasce com `reward_only=false` (default) →
  sempre visível, `refresh()` já roda no `_ready` da pílula.
- **Alteração de saldo:** **nada** nesta etapa. `CoinWallet.spend()` continua
  sem chamador; `claim_victory` intocado; `wallet.json` intocado.
- **Atualização futura de saldo na loja:** quando existir compra por moedas,
  o fluxo será `CoinWallet.spend()` → sucesso → `wallet.refresh()` +
  `play_balance_pop()` (API já existe). Se um dia houver sinal de saldo, o
  lugar natural é `CoinWallet` (hoje estático sem signals — mudança futura,
  fora do escopo).
- **Reset:** `reset_button.gd` zera save/score/wallet como hoje. Itens
  adquiridos futuros ficarão em `shop_owned.json`, que o Reset **não** tocará
  (compras reais nunca são apagadas por reset de progresso) — regra a
  documentar na etapa de compras.

---

## 7. Preparação para funcionalidades futuras

### 7.1 Compras com moedas do jogo (skins, power-ups, melhorias)

Camada de dados nova, estática, isolada em `components/systems/shop/`:

- `ShopCatalog`: tabela pura de produtos (seção, id, nome, descrição,
  `price_coins`, asset). Adicionar produto = adicionar entrada — **sem tocar
  na tela** (a loja itera o catálogo da seção ativa).
- `ShopOwnershipStore` (`user://shop_owned.json`): padrão idêntico a
  `ScoreProgressStore` (versão, escrita atômica tmp→bak→rename, sanitização).
- Fluxo de compra por moedas (futuro): valida saldo ≥ preço →
  `CoinWallet.spend(price)` → (true) grava ownership → `wallet.refresh()` +
  `play_balance_pop()` → card muda para estado "adquirido". **Toda validação
  de saldo é do `CoinWallet`; a loja só orquestra.**
- Power-ups consumíveis: o ownership store guarda inventário
  (`{power_up_extra_shot: 2}`) — mesma store, tipos por conta; consumos no
  gameplay futuros passam por ela.

### 7.2 Compras com dinheiro real (moedas + remover anúncios)

Princípio: **a UI da loja nunca fala com a loja da plataforma.**

```
screens/shop.tscn / ProductCard (UI)
        │  (sinais: buy_requested(product_id))
        ▼
ShopPurchaseService (componente futuro, orquestra)
        │                      │
        ▼                      ▼
CoinWallet.grant()        ShopOwnershipStore.set_owned()
(só p/ pacotes de moedas)  (ads_removed, itens)
        ▲
        │
ShopPurchaseBackend (interface/RefCounted)
   ├── StubPurchaseBackend        ← etapa atual (não existe ainda; nenhum código de compra agora)
   └── GooglePlayBillingBackend   ← futuro, integração Android
```

Requisitos da especificação × onde cabem:

| Requisito | Ponto de extensão |
|---|---|
| Compra de pacotes de moedas | Catálogo marca `iap_product_id`; ao confirmar, backend → `CoinWallet.grant()` (API futura — ver §7.4) |
| Compra única "remover anúncios" | Produto id `ads_removed` → `ShopOwnershipStore` (flag persistente; anúncios futuros consultam a store, não a UI) |
| Validação/confirmação de transação | `ShopPurchaseBackend.purchase()` emite `purchase_completed(product_id, receipt)`; receipt validation server-side fica atrás do mesmo método |
| Compra cancelada/malsucedida | Sinais `purchase_canceled` / `purchase_failed(reason)` → UI mostra estado de erro (o contrato de estados da §3 já prevê "indisponibilidade") |
| Restauração de compras | `ShopPurchaseBackend.restore()` → reconcilia com `ShopOwnershipStore`; botão "Restaurar compras" na seção Moedas/NoAds |
| Separação UI × processamento | Garantida pela fronteira `ShopPurchaseBackend` (§7.2) |

**Não fazer nesta etapa:** nenhum addon de billing, nenhum mock de produto,
nenhum botão de compra ativo.

### 7.3 Anúncios

Fora de escopo total por ora. Único preparo: a flag viverá em
`ShopOwnershipStore` (`ads_removed`), nunca em `SettingsManager` (é compra,
não preferência) e nunca em `save.json` (sobrevive a reset).

### 7.4 Touch-points obrigatórios a revisar na etapa IAP (marcados aqui para não esquecer)

1. **`CoinWallet.grant(amount, source)`** — hoje não existe meio de somar
   moedas fora de `claim_victory`. Criar na etapa IAP (com fonte/audit no
   `wallet.json`).
2. **Invariante `coins == Σ levels[*].coins`** — quebraria com moedas de IAP.
   A etapa IAP precisa evoluir o schema (`external_grants` somado ao total)
   + migração `WALLET_VERSION 1→2`. **Não resolver agora.**
3. **`reset_button.gd`** — passar a NÃO zerar (ou restaurar após zerar) a
   store de compras.
4. **`WalletControl` "+" (`add_pressed`)** — pode ser religado como atalho
   para a seção Moedas; decisão de UX futura.

---

## 8. Organização de arquivos

### 8.1 Criar (esta etapa)

```
screens/shop.tscn                                  ← tela da loja
screens/shop.gd                                    ← lógica da tela (enum, abas, static requested_section)
screens/home.gd                                    ← wiring do wallet na home (arquivo novo, home hoje não tem script)
components/ui/buttons/shop-button/ShopButton.tscn  ← botão da home (padrão TextureButton)
components/ui/buttons/shop-button/shop_button.gd
components/ui/buttons/shop-button/shop_button.gd.uid   (gerado pelo editor)
tests/probes/_probe_shop_nav.gd                    ← probe temporário de navegação (convenção tests/probes/)
```

### 8.2 Modificar (esta etapa)

```
screens/home.tscn                        ← + ShopButton no VBox, + home.gd, foco do anel
components/ui/wallet/wallet_control.gd   ← + signal shop_pressed, handler, docstring
components/ui/wallet/WalletControl.tscn  ← Row mouse_filter 2 → 0
screens/game.gd                          ← + conexão shop_pressed (teardown mínimo)
AGENTS.md                                ← documentar a loja após implementação (pós-etapa)
```

### 8.3 Criar (etapas futuras — referência, não agora)

```
components/systems/shop/shop_catalog.gd
components/systems/shop/shop_ownership_store.gd
components/systems/shop/shop_purchase_backend.gd   (+ stub + google_play_billing)
components/ui/shop/product-card/ProductCard.tscn|.gd
user://shop_owned.json   (gerado em runtime)
```

### 8.4 Explicitamente fora de escopo

`project.godot` (sem novos autoloads), `export_presets.cfg`,
`default_bus_layout.tres`, `CoinWallet`/`wallet.json`, `SaveManager`,
`SettingsManager`, `ScoreProgressStore`, qualquer cena de gameplay.

---

## 9. Etapas de implementação (ordem executável)

1. [feito] **Importar os sprites da loja:** rodar o editor uma vez em headless para
   gerar `assets/sprite/buttons/store/*.png.import`:
   `cmd /c "`"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe`" --headless --path . --editor --quit > %TEMP%\out.txt 2>&1"` e
   conferir `$LASTEXITCODE` (comando do AGENTS §2).
2. [feito] **`ShopButton`** (`components/ui/buttons/shop-button/`): cena + script
   copiando o padrão de `levels_button.gd` (sprites `store/*`, `SHOP_SCENE`,
   `pluck()`).
3. [feito] **Esqueleto da tela** `screens/shop.tscn` + `shop.gd`: Background, Dim,
   Header (Back + "VOLTAR" + Title "LOJA"), pílula `WalletControl` instanciada
   (sem overrides), `_on_back_pressed` → home.
4. [feito] **Abas + seções:** `Tabs` com os 5 botões `toggle_mode` + `ButtonGroup`,
   estilos `StyleBoxFlat` (§3.2), `_select_section()` aplicando
   `SectionTitle`/`EmptyHint` do mapa de copy (§3.3).
5. [feito] **Painel de conteúdo:** `Content` com moldura dupla + `EmptyState`.
6. [feito] **`static requested_section`** consumido/resetado em `_ready` (§5.4).
7. [feito] **`WalletControl`:** `signal shop_pressed` + `Row.mouse_filter=0` +
   emissão (§5.3); atualizar docstring.
8. [feito] **`screens/home.gd` + `home.tscn`:** instanciar `ShopButton` no `VBox`,
   ligar `wallet.shop_pressed`, ajustar `focus_neighbor_*` (§5.1).
9. [feito] **`screens/game.gd`:** conectar `wallet.shop_pressed` com teardown mínimo
   (§5.3, item 3).
10. [feito] **Probe de navegação** `tests/probes/_probe_shop_nav.gd` (padrão de
    `screens/tests/sandbox_nav_probe.gd`): home → loja (seção Skins) → home;
    home → pílula → loja (seção Moedas) → home; loja → pílula → troca para
    Moedas sem trocar de cena.
11. **Validações (AGENTS §7):**
    - `--headless --editor --quit` limpo (import dos novos sprites);
    - `--check-only --script` em `shop.gd`, `home.gd`, `shop_button.gd`,
      `wallet_control.gd`, `game.gd`;
    - smoke headless da home e da loja (`--quit-after 300`);
    - regressão do domínio de moedas: `coin_wallet_test`,
      `_probe_wallet_layout`, `_probe_wallet_reward` (nada deve mudar);
    - verificação visual janelada: `_probe_wallet_screenshot` + inspeção da
      loja (1280×720 e proporção 20:9).
12. **Pós-implementação:** atualizar `AGENTS.md` (estrutura, fluxo de
    navegação, §5.9 p/ pílula) — como manda o §8.12 do próprio AGENTS.

---

## 10. Critérios de aceitação (etapa atual)

1. `screens/shop.tscn` abre a partir do novo botão da home e do retorno
   `VOLTAR` leva à home, com `InterfaceSoundManager.pluck()` em ambos.
2. As 5 seções existem como abas, com exatamente uma ativa por vez
   (ButtonGroup), troca imediata de `SectionTitle` + `EmptyHint`, e estilo
   ativo/inativo coerente com a paleta neon (sem "tela vazia de protótipo":
   título, moldura dupla, pílula e copy de status presentes).
3. A pílula de saldo aparece na loja, com saldo atual correto (lido do
   `CoinWallet`), sem alteração de comportamento em `home.tscn`/`game.tscn`
   além do novo sinal.
4. Clicar na pílula **na home** abre a loja já na seção **Moedas** —
   independentemente da última seção visitada (provado pelo probe).
5. Clicar na pílula **dentro da loja** alterna para **Moedas** sem trocar de
   cena.
6. Clicar na pílula **na partida** (durante a recompensa) abre a loja sem
   deixar o jogo pausado nem causar erro de cena liberada.
7. Abrir pelo botão da home cai em **Skins** (seção padrão) sempre.
8. Nenhum produto, preço, nome de item ou valor de moedas fictício aparece em
   código ou UI (só copy de status "em preparação/EM BREVE").
9. `wallet.json`, `save.json`, `settings.json`, `score_progress.json` com
   bytes idênticos antes/depois de navegar pela loja (probe/não-leitura).
10. `CoinWallet` sem nenhuma alteração; `spend()` continua sem chamador; não
    existe segundo leitor/escritor de saldo.
11. Validações do §9.11 executadas sem erros novos (probes de moedas
    inalterados).
12. Layout funciona em 1280×720 e em proporção 20:9 (abas não estouram,
    alvos de toque ≥ 48px, nada encosta na pílula/`VOLTAR`).
13. Nenhum arquivo fora do escopo §8.2 foi modificado.
