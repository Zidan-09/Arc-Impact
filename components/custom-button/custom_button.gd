extends TextureButton

## Botão "Personalizado": visual/discreto da entrada do Sandbox.
## A navegação é feita por `screens/levels.gd` (`_on_custom_pressed`,
## PLAN §9) — este script NÃO troca de cena sozinho, para o sinal
## `pressed` não disparar duas trocas (a 2ª quebraria: `get_tree()`
## nulo no nó já fora da árvore).
