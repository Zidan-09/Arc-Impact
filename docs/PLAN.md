# Plano técnico — Pontuação e estrelas

## 1. Diagnóstico da arquitetura atual

### Ciclo de fase

A fase é conduzida por screens/game.gd (screens/game.gd):

1. Carrega SaveManager.load_progress().
2. Gera uma LevelDefinition via FastLevelGenerator, ou recebe uma definição customizada no modo Sandbox.
3. LevelBuilder.build() materializa obstáculos, piso, alvo, estruturas e limites.
4. game.gd inicializa ammo_total e ammo_left a partir de LevelDefinition.ammo.
5. Em shoot(), a munição diminui somente quando o disparo é aceito.
6. Vitória ocorre exclusivamente pelo sinal Target.target_hit.
7. Derrota ocorre ao acabar a munição, não haver balas ativas, ou após END_DELAY.
8. A vitória procedural chama SaveManager.save_progress(level + 1, seed + 1); Sandbox não escreve em save.json.

Hoje game.gd já envia 0 como pontuação para HUD e popup. Portanto, o fluxo visual já tem uma integração provisória, mas nenhuma contabilidade real.

### Munição e disparos

ammo_left é a fonte confiável para o bônus:

- É inicializada com def.ammo.
- Só é decrementada em game.gd:shoot() (screens/game.gd:381), após todas as guardas de cooldown, pausa, carregamento e munição.
- Não deve ser inferida pela contagem de balas na árvore.
- O bônus deve ser fechado somente ao receber a vitória, pois a tentativa pode ter balas ainda em trânsito.

### Colisões e ricochetes

components/gameplay/bullet/bullet.gd (components/gameplay/bullet/bullet.gd) é o roteador central de impactos:

- Executa CCD manual com cast_motion, sondagem de sólidos e raycasts.
- Resolve o ricochete de sólidos em _apply_solid_bounce.
- Identifica os sólidos físicos do contato em _route_contact_hits.
- Já possui deduplicação por instância para evitar aplicar hit() mais de uma vez ao mesmo elemento por projétil.
- Tem deduplicação por frame para SFX/texto, mas essa regra não é suficiente, por si só, como modelo de pontuação.

Superfícies atuais:

- Vidro: atravessável; não é ricochete.
- Pedra: ricochete no primeiro impacto; destruição no segundo.
- Metal: ricochete pleno e indestrutível.
- Piso: ricochete parcial.
- Barreiras laterais/topo: ricochete pleno, material lógico metal.
- Alvo: não é superfície de ricochete; absorve a bala.

### Obstáculos e destruição

As classes relevantes são:

- Obstacle (components/gameplay/obstacles/obstacle.gd): base de pedra/metal, com animação de hit.
- GlassObstacle (components/gameplay/obstacles/glass/glass_obstacle.gd): quebra no primeiro impacto e faz queue_free().
- StoneObstacle (components/gameplay/obstacles/stone/stone_obstacle.gd): começa com stoneLife = 2; o primeiro hit racha, o segundo destrói.
- MetalObstacle (components/gameplay/obstacles/metal/metal_obstacle.gd): nunca é destruído.
- MaterialRules (components/systems/level/material_rules.gd): já é a fonte correta de HP e comportamento por material.

Não há sinal de “obstáculo destruído” hoje. Contar por queue_free, por shards ou por saída da árvore seria frágil e pode confundir limpeza de fase com destruição real.

### Dados de fase e geração

LevelDefinition (components/systems/level/level_definition.gd) contém todos os dados determinísticos da fase: munição, obstáculos, pisos, tags composicionais e solução do solver.

Cada ObstacleDefinition já tem:

- id determinístico (obs_01, etc.);
- kind;
- role;
- mechanic;
- group;
- anchor.

As tags e arquétipos atuais permitem reconhecer intenção de fase:

- Precisão/tiro aberto: open_shot.
- Destruição: glass_barrier, stone_gate.
- Ricochete/rota indireta: blocked_direct, combo_order, alguns bunker.
- As faixas de dificuldade 11+ já registram requisito mínimo de ricochetes no gerador/solver.

Importante: a vitória atual sempre é “acertar o alvo”. Não existe condição de vitória por destruir todos os obstáculos. O plano não deve inventar essa condição; uma fase “baseada em destruição” deve significar que sua composição incentiva ou exige remover bloqueios para atingir o alvo.

### Fases personalizadas

CustomLevel.to_level_definition() (components/systems/sandbox/custom_level.gd) cria uma LevelDefinition com:

- level_number = 0;
- tags custom e sandbox;
- munição escolhida pelo editor;
- sem geração procedural;
- retorno ao editor via estado estático em game.gd.

Essa separação já é suficiente para compartilhar a contagem de pontos e excluir estrelas/progressão de campanha.

### Persistência e mapa

SaveManager (components/systems/save/save_manager.gd) persiste somente:

{"version": 1, "level": 1, "seed": 1}

Ele reescreve o arquivo com esse formato; portanto, resultados de pontuação não devem ser acrescentados informalmente a save.json, pois seriam descartados por futuras gravações de progresso.

O mapa de fases em components/ui/level-map (components/ui/level-map) possui apenas os estados bloqueada, atual e concluída. Ainda não representa estrelas.

### UI atual

- components/ui/hud/hud.tscn (components/ui/hud/hud.tscn) já tem Pontos: 0.
- components/ui/game-popup/GamePopup.tscn (components/ui/game-popup/GamePopup.tscn) já mostra score e munição, mas não detalha categorias nem estrelas.
- GamePopup (components/ui/game-popup/game_popup.gd) possui variações corretas para vitória, derrota, pausa e Sandbox.
- O HUD atualmente oculta score no Sandbox; isso deve mudar, pois o requisito pede pontuação também em fases personalizadas.

## 2. Arquitetura proposta

Criar um domínio isolado em components/systems/score/:

| Novo arquivo | Responsabilidade |
|---|---|
| score_profile.gd | Configuração serializável de pesos, superfícies elegíveis e limites de 1/2/3 estrelas. |
| score_result.gd | Snapshot imutável de uma tentativa: eventos, subtotais, total, estrelas, munição inicial/restante. |
| score_tracker.gd | Estado por tentativa; recebe eventos, deduplica, calcula parciais e fecha o resultado. |
| score_progress_store.gd | Persiste melhores resultados da campanha em user://score_progress.json, com escrita atômica. |
| tests/score_tracker_test.gd | Testes puros de fórmula, deduplicação e fechamento. |
| tests/score_progress_store_test.gd | Migração, monotonicidade, corrupção e escrita atômica. |

O ScoreTracker será criado por game.gd a cada carregamento de fase. Ele não será autoload e não deverá conhecer Nodes de UI, SaveManager, geração ou Sandbox.

Fluxo:

LevelDefinition.score_profile
          ↓
game.gd cria ScoreTracker
          ↓
Bullet / Obstacle emitem eventos semanticamente corretos
          ↓
ScoreTracker atualiza ScoreResult parcial
          ↓
HUD recebe score_changed
          ↓
vitória → close_victory(ammo_total, ammo_left)
          ↓
campanha: ScoreProgressStore.record_best()
sandbox: apenas popup, sem persistência de estrelas

## 3. Modelo de dados por fase

Adicionar a LevelDefinition:

score_profile: ScoreProfile

ScoreProfile será serializado por LevelDefinition.to_dict()/from_dict(), com fallback determinístico para defs antigas.

Campos propostos:

profile_id: StringName
ricochet_points: Dictionary[surface_kind, int]
destroy_points: Dictionary[obstacle_kind, int]
remaining_ammo_bonus: int
star_1_score: int
star_2_score: int
star_3_score: int
eligible_ricochet_surfaces: Array[StringName]

Regras de validação do perfil:

- Valores não negativos.
- star_1_score <= star_2_score <= star_3_score.
- Apenas vidro e pedra podem ter destroy_points > 0.
- Metal nunca recebe pontuação de destruição.
- Superfícies elegíveis devem ser apenas floor, stone, metal e boundary.
- Perfis de campanha sempre têm três limites configurados.
- Perfis Sandbox não usam nem calculam estrelas.

### Perfis iniciais recomendados

Os valores abaixo são defaults iniciais; ficam nos dados, não hard-coded no tracker.

| Perfil | Uso | Ricochete | Destruição | Munição |
|---|---|---:|---:|---:|
| precision | open_shot | baixo ou 0 | normal, se houver peça opcional | alto |
| destruction | glass_barrier, stone_gate | normal | vidro baixo; pedra alto | normal |
| ricochet | blocked_direct, combo_order | alto, especialmente metal/boundary | normal | normal |
| hybrid | bunker e combinações | normal | normal | normal |
| sandbox | custom, sandbox | normal | normal | normal; sem estrelas |

Sugestão de calibragem inicial:

| Evento | Pontos-base |
|---|---:|
| Vidro destruído | 100 |
| Pedra destruída | 300 |
| Ricochete no piso | 50 |
| Ricochete em pedra | 75 |
| Ricochete em metal | 100 |
| Ricochete em barreira | 100 |
| Munição restante | 1.000 por disparo |

Esses valores devem ser tratados como valores de primeiro passe de balanceamento, não como regra global. Cada ScoreProfile poderá substituí-los.

## 4. Pontuação adaptativa

A seleção de perfil será feita quando a LevelDefinition é produzida, nunca em runtime por heurística visual.

### Procedural

Modificar GridLevelGenerator.to_def() (components/systems/level/grid/grid_level_generator.gd) para preencher def.score_profile a partir do arquétipo que já entra em composition_tags.

Mapeamento inicial obrigatório:

| Arquétipo | Perfil |
|---|---|
| open_shot | precision |
| glass_barrier | destruction |
| stone_gate | destruction |
| blocked_direct | ricochet |
| combo_order | ricochet |
| bunker | hybrid |
| fallback/ultimate | destruction |

A seleção deve ser uma função pura, por exemplo no novo ScoreProfileFactory, para preservar geração determinística.

### Limites por fase

Mesmo que dois níveis recebam o mesmo perfil, os limites das estrelas devem ser gravados no LevelDefinition gerado para aquela fase. Isso permite alterar posteriormente casos específicos sem mudar a fórmula de todos os níveis.

Os limites podem ser derivados inicialmente de:

- munição final;
- materiais realmente presentes;
- arquétipo;
- ricochetes mínimos já exigidos pelo DifficultyConfig;
- solução encontrada pelo solver, quando disponível.

O resultado é uma definição autoexplicativa e reproduzível: mesma seed/versão/fase produz o mesmo perfil e os mesmos limites.

### Caso de fases de precisão com pouca munição

Não deve ser criado bônus de “acerto no alvo”, pois ele não foi solicitado. Em fases com uma única munição e nenhum evento pontuável, as três estrelas não podem ser diferenciadas apenas pelos três critérios pedidos.

A regra de conteúdo proposta é: perfis precision com três estrelas devem ser gerados apenas para fases que tenham margem de munição ou outro evento pontuável intencional. Se uma fase legada inevitavelmente tiver total máximo zero, seus três limites serão 0, garantindo três estrelas por conclusão sem inventar uma quarta fonte de pontos.

## 5. Contabilização de ricochetes

### Fonte do evento

Adicionar em Bullet um sinal semântico, emitido somente após um ricochete CCD confirmado:

signal ricochet_confirmed(bullet, surface, surface_kind, physics_frame)

O ponto correto é _route_contact_hits(), depois que:

1. a colisão sólida foi confirmada pelo CCD;
2. _apply_solid_bounce() foi aplicada;
3. a velocidade de chegada tinha componente entrando na normal;
4. a resposta possui componente saindo da normal.

Não usar:

- body_entered isoladamente;
- _swept_check() isoladamente;
- SFX/onomatopeia;
- Obstacle.hit();
- contagem de colisões do motor.

Esses caminhos incluem detecções preditivas, eventos duplicados e vidro, que não corresponde a ricochete.

### Deduplicação

O ScoreTracker manterá, por bala:

last_ricochet[surface_instance_id] = physics_frame

E aceitará um evento somente se:

- a superfície estiver na whitelist do perfil;
- não for o alvo, shard, canhão ou estrutura visual;
- não for o mesmo par bala/superfície no mesmo frame nem no frame imediatamente consecutivo;
- a bala realmente entrou e saiu da superfície, conforme os vetores normal/velocidade fornecidos pelo Bullet.

Isso evita pontuar tremores de repouso ou os múltiplos caminhos internos de detecção do mesmo contato, mas permite ricochetear novamente na mesma parede após a bala se afastar e retornar.

## 6. Pontuação por destruição

Adicionar ao Obstacle base:

signal destroyed(obstacle_id, kind)
var definition_id: String
var definition_kind: StringName

O LevelBuilder deverá preencher esses dois campos ao instanciar cada obstáculo a partir de seu ObstacleDefinition.

Emissões:

- GlassObstacle: imediatamente antes de queue_free().
- StoneObstacle: apenas na transição destrutiva do segundo impacto, imediatamente antes do queue_free().
- MetalObstacle: nunca emite.
- Estruturas, piso, barreiras, shards e alvo: nunca emitem.

O ScoreTracker manterá destroyed_obstacle_ids: Dictionary, aceitando cada ID exatamente uma vez. Assim:

- o primeiro hit de pedra não pontua;
- a destruição efetiva da pedra pontua uma vez;
- um vidro pontua uma vez;
- eventos duplicados de CCD/raycast não produzem pontuação repetida;
- limpeza de fase/retry não cria pontos.

## 7. Pontuação por munição restante

No momento de vitória:

ammo_bonus = ammo_left * profile.remaining_ammo_bonus

O tracker receberá ammo_total e ammo_left apenas para produzir o resultado auditável. O cálculo usa exclusivamente ammo_left, pois ele já representa disparos aceitos e consumidos.

O bônus:

- não é aplicado no HUD durante a tentativa;
- não é aplicado na derrota;
- não é aplicado duas vezes se alvo emitir mais de um evento;
- é fechado antes do popup e antes de persistir o recorde.

## 8. Estrelas e melhores resultados

### Cálculo

Para campanha:

0 estrelas: total < star_1_score
1 estrela: total >= star_1_score
2 estrelas: total >= star_2_score
3 estrelas: total >= star_3_score

Para Sandbox: stars = -1 ou campo has_stars = false; o UI nunca deve tratar isso como zero estrelas.

### Persistência

Criar user://score_progress.json, separado de save.json:

{
  "version": 1,
  "levels": {
    "1": { "best_score": 2350, "best_stars": 2 },
    "2": { "best_score": 4150, "best_stars": 3 }
  }
}

Regras:

- best_score = max(anterior, atual).
- best_stars = max(anterior, atual).
- Uma tentativa inferior nunca reduz dados.
- Persistir imediatamente após vitória da campanha.
- Replays de níveis antigos atualizam seu resultado sem afetar o nível desbloqueado.
- Fases Sandbox nunca chamam ScoreProgressStore.
- Arquivo ausente, vazio ou corrompido resulta em recordes vazios.
- Escrita usa o mesmo protocolo atômico tmp → bak → rename já adotado pelos stores existentes.

O reset de progresso deve resetar também score_progress.json, para não deixar estrelas de uma campanha anterior associadas a um mapa reiniciado. Isso altera components/ui/buttons/reset-button/reset_button.gd (components/ui/buttons/reset-button/reset_button.gd), que atualmente só chama SaveManager.reset_progress().

## 9. Interface

### Durante a fase

Alterar Hud:

- Manter Pontos: N.
- Adicionar set_score(score: int).
- Exibir score também no Sandbox.
- Atualizar por sinal do ScoreTracker, nunca por polling.
- Não mostrar bônus de munição restante antes da vitória; ele é bônus final.

Não é necessário mostrar contador separado de ricochetes/destruições no HUD inicial. O score em tempo real é suficiente e preserva a HUD compacta atual.

### Popup de vitória

Expandir o popup apenas de vitória com:

PONTOS FINAIS: 3.450
Ricochetes:      450
Obstáculos:      1.000
Munição extra:   2.000

★ ★ ☆
Melhor anterior: 2.900 / ★★☆
Novo recorde!       (somente quando aplicável)

Regras visuais:

- Estrelas preenchidas em ciano/magenta neon existente.
- Estrelas não conquistadas visíveis, mas esmaecidas.
- Popup Sandbox mostra score e subtotais, mas não mostra bloco de estrelas, recorde nem “melhor anterior”.
- Pause mostra score parcial atual, mas não apresenta estrelas.
- Derrota pode mostrar score parcial, sem bônus de munição e sem atualizar recordes.

A apresentação deve usar Containers e âncoras existentes, preservando o painel central e a responsividade. Nenhum asset novo é necessário se as estrelas forem desenhadas como texto/glyph com o font existente; se a direção de arte exigir sprites de estrela, o trabalho deve parar para solicitar assets, conforme a regra do projeto.

### Mapa de fases

Modificar LevelNode e LevelMap para receber o recorde da fase ao criar/reutilizar um nó:

setup(level, state, stars)

Exibir três microestrelas abaixo do número para fases concluídas. Fases desbloqueadas, porém não vencidas, mostram nenhuma estrela. Fases bloqueadas não carregam dados de estrelas.

screens/levels.gd (screens/levels.gd) deverá carregar ScoreProgressStore uma vez e entregá-lo ao mapa durante setup.

## 10. Arquivos a alterar

| Arquivo existente | Mudança |
|---|---|
| screens/game.gd | Criar/resetar tracker por tentativa; conectar sinais; atualizar HUD; fechar resultado em vitória/derrota; persistir somente campanha; passar resultado ao popup. |
| components/gameplay/bullet/bullet.gd | Expor evento semântico de ricochete confirmado, sem alterar a física/CCD. |
| components/gameplay/obstacles/obstacle.gd | Adicionar ID/tipo de definição e sinal de destruição. |
| components/gameplay/obstacles/glass/glass_obstacle.gd | Emitir destruição única antes de liberar o nó. |
| components/gameplay/obstacles/stone/stone_obstacle.gd | Emitir destruição somente no segundo impacto. |
| components/systems/level/level_builder.gd | Copiar ID/tipo de ObstacleDefinition para a instância. |
| components/systems/level/level_definition.gd | Serializar/deserializar ScoreProfile com fallback compatível. |
| components/systems/level/grid/grid_level_generator.gd | Atribuir perfil e limites à definição gerada. |
| components/systems/level/difficulty_table.gd | Expor parâmetros-base de scoring por banda, se a fábrica de perfis usar dados de banda. |
| components/systems/sandbox/custom_level.gd | Atribuir perfil sandbox, sem thresholds de estrelas. |
| components/ui/hud/hud.gd e hud.tscn | Atualização event-driven do score e visibilidade correta no Sandbox. |
| components/ui/game-popup/game_popup.gd e GamePopup.tscn | Aceitar ScoreResult, exibir subtotais, estrelas e recordes. |
| components/ui/level-map/level_map.gd | Repassar estrelas para nós renderizados. |
| components/ui/level-map/level_node.gd | Desenhar até três estrelas sem alterar os estados de bloqueio. |
| screens/levels.gd | Carregar resultados persistidos para o mapa. |
| components/ui/buttons/reset-button/reset_button.gd | Resetar também resultados de campanha. |
| Testes existentes de popup, save, level data e mapa | Atualizar assinaturas e cenários afetados. |

## 11. Etapas de implementação

1. [Feito] Criar ScoreProfile, ScoreResult e ScoreTracker como classes puras, com testes unitários.
2. [Feito] Adicionar score_profile a LevelDefinition, incluindo fallback compatível para dados antigos.
3. [Feito] Criar ScoreProfileFactory e integrar perfis no gerador procedural e no Sandbox.
4. [Feito] Adicionar sinais explícitos de destruição em vidro/pedra e metadata de obstáculos pelo LevelBuilder.
5. [Feito] Adicionar sinal de ricochete confirmado em Bullet, mantendo intacta a física/CCD.
6. [Feito] Integrar tracker em game.gd, HUD e fluxo de vitória/derrota.
7. [Feito] Criar ScoreProgressStore com testes de persistência e monotonicidade.
8. [Feito] Persistir recordes somente em vitória de campanha.
9. [Feito] Expandir popup de vitória e Sandbox.
10. [Feito] Exibir estrelas no mapa.
11. [Feito] Aplicar perfis e thresholds determinísticos iniciais; a calibragem de balanceamento continua iterativa com telemetria de jogo.
12. [Em validação] Rodar validações Godot, smoke tests e probes de bala/geração/Sandbox.

## 12. Testes necessários

### ScoreTracker

- Vidro destruído uma vez concede pontos uma vez.
- Pedra primeiro hit não pontua; segundo hit pontua uma vez.
- Metal nunca gera pontos de destruição.
- Ricochete em vidro não conta.
- Piso/pedra/metal/barreira contam somente se habilitados no perfil.
- Dois caminhos internos da mesma colisão contam uma vez.
- Contato de repouso não acumula ricochetes.
- Retorno posterior à mesma superfície pode contar novo ricochete.
- Derrota não concede bônus de munição.
- Vitória concede bônus exatamente uma vez.
- Score parcial e score final batem com os subtotais.
- Thresholds retornam 0–3 estrelas corretamente.

### Integração física

- Probes existentes de bullet/tests/ continuam passando.
- Ricochete contra piso, metal, pedra, barreira e canto não muda resposta física.
- Vidro continua atravessável e pedra continua com dois hits.
- Acerto no alvo durante o mesmo frame de uma destruição fecha score sem perder eventos que ocorreram antes da absorção.

### Persistência

- Save antigo sem score_progress.json continua abrindo.
- Arquivo de resultados corrompido não bloqueia o jogo.
- Melhor score e estrelas não diminuem.
- Recorde de fase antiga atualiza sem regressão de campanha.
- Reset remove resultados.
- Sandbox não cria nem modifica score_progress.json.

### UX

- HUD atualiza por eventos.
- Popup campanha mostra estrelas e comparação de recorde.
- Popup Sandbox mostra score, mas nenhuma estrela.
- Mapa mostra corretamente 0–3 estrelas.
- Painel continua legível em viewport base, tela estreita e resolução expandida.
- Navegação de popup permanece igual: retry/home/next/fases/editor.

## 13. Riscos técnicos e decisões antes de iniciar

1. Calibragem: os valores e limites precisam ser validados em fases reais 1–20; números iniciais não devem ser tratados como balanceamento final.
2. Fases de precisão com munição igual a um: com apenas as três fontes solicitadas, não há como distinguir desempenhos quando não há ricochete/destruição nem munição restante. A decisão proposta é garantir margem de munição em novos perfis de precisão; para legado sem fontes pontuáveis, thresholds iguais a zero concedem três estrelas por conclusão.
3. Evento de ricochete: deve ser adicionado sem alterar CCD, raycasts ou materiais. A instrumentação precisa ficar após o bounce físico confirmado.
4. Compatibilidade determinística: score_profile entra em LevelDefinition; isso muda seu dicionário serializado. A definição de perfil precisa ser pura e determinística para não quebrar reprodutibilidade de fases.
5. Persistência: usar arquivo separado evita violar o contrato atual de SaveManager e elimina risco de apagar resultados durante um save_progress.
6. Assets: o plano pressupõe estrelas desenhadas com tipografia/estilo existente. Se forem exigidos ícones raster próprios, é necessário receber assets antes de implementar.
