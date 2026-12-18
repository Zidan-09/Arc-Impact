# SANDBOX — Guia de uso (Modo Criação de Fases)

> Planejamento técnico: `docs/PLAN.md`. Este arquivo é o guia do jogador.

## O que é

O Sandbox permite criar fases personalizadas com os mesmos elementos e a
mesma física das fases da campanha, testar na tela Game, salvar no
aparelho (offline) e compartilhar via **seed textual** (texto copiável,
sem servidor, sem internet).

**Garantias:**
- Testar uma fase personalizada **nunca** altera o progresso da campanha
  (`user://save.json` intacto, sem avanço de fase no mapa).
- Tudo fica em `user://custom_levels.json` (fases) — separado do save e
  das configurações.
- Vitória no teste mostra **"VITÓRIA (TESTE)"**, sem botão "Próxima".

## Como chegar

```
Fases (mapa) ──▶ canto inferior-direito: botão [Personalizados]
  ──▶ lista "PERSONALIZADOS" ──▶ [+ NOVA] ──▶ Editor
```

Ou, pela lista: **Editar** (abre o editor), **Testar** (joga direto),
**Seed** (mostra a seed para copiar), **X** (exclui — pede 2 toques).

## Editor

- **Ferramentas** (coluna direita): Canhão, Alvo, Floor,
  Vidro (1 hit), Pedra (2 hits), Metal (rebate, indestrutível), Viga
  (só visual, sem colisão — como no procedural).
- **Toque/clique pinta** (arrastar pinta contínuo). Clicar numa célula que
  já tem a ferramenta atual **apaga** (arrastar segue apagando as iguais);
  célula com outro elemento é ignorada — sem substituição acidental.
  Canhão e Alvo são únicos: pintar move o existente.
- **Munição 1–4** (seletor na paleta). **Nome** editável no topo.
- **PREENCHER BASE** refaz a linha de Floor da base.
- Botão direito/meio (ou 2 dedos) = mover câmera; roda/pinça = zoom;
  `R` ou duplo-clique = reenquadrar.
- **Salvamento automático** a cada alteração (sem botão obrigatório) +
  botão **SALVAR** explícito.

### Regras para testar (validação ao vivo)

O botão **TESTAR** só libera quando tudo abaixo passa (mensagem na
paleta indica o que falta):

1. Exatamente **1 canhão**, na **zona esquerda** (4 primeiras colunas),
   com **Floor embaixo** e **2 células à frente livres**.
2. Exatamente **1 alvo**, fora da linha do Floor e **longe** do canhão.
3. **Base de Floor contínua** (sem buracos na última linha).

Avisos (não bloqueiam, só alertam): peça flutuando, viga isolada, fase
fácil demais ou possivelmente impossível — dá para testar assim mesmo.

## Testar

TESTAR valida → monta a fase na tela Game com física, controles, câmera
e HUD idênticos aos da campanha, com 3 diferenças:

1. Vitória **não** salva progresso (nem toca no `save.json`).
2. Sem botão "Próxima" (vitória mostra "(TESTE)").
3. Voltar (Home/Fases do popup, ou pausar → Fases) **retorna ao editor
   com a grade intacta** — nada se perde.

Derrota/retry recarrega a **mesma** fase (não regenera).

## Compartilhar (seeds ARC1)

- **COMPARTILHAR** (editor) ou **Compartilhar** (lista): copia a seed
  `ARC1.…` (40–120 caracteres típicos) para a área de transferência e
  abre direto a **Sharesheet nativa do Android** com a mensagem de desafio
  pré-preenchida (plugin `ArcShare`, `addons/arc_share`) — sem popup.
  Fora do Android o fallback é só a cópia.
- **IMPORTAR SEED** (lista): abre um campo no topo com o teclado
  virtual — cole a seed (ou a mensagem de desafio inteira, de onde a
  seed é extraída automaticamente) e pressione **Enter** para importar.
  Seeds inválidas (lixo, cortada, checksum errado, versão
  futura, fase inválida) são **rejeitadas com mensagem específica** —
  nada é salvo.
- Mesma seed ⇒ mesma fase, em qualquer aparelho (offline).

## Limites do MVP

- Grade fixa **26×16** (mesma área física das fases procedurais).
- Alvo sempre com rotação 0 (sem versão 90°).
- Máximo **50 fases** salvas.
- Sem botão/portão/levitação (não existem no jogo ainda — entrarão como
  novas células quando existirem).

## Arquivos locais

| Arquivo | Conteúdo |
|---|---|
| `user://custom_levels.json` | Fases personalizadas (`CustomLevelStore`) |
| `user://save.json` | Progresso da campanha (**nunca tocado** pelo Sandbox) |
| `user://settings.json` | Preferências (**nunca tocado** pelo Sandbox) |
