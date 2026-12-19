class_name SeedSharer extends RefCounted
## Compartilhamento da seed de fase personalizada (Sandbox).
##
## Fluxo do botão compartilhar: copia a seed para a área de transferência e
## abre a Sharesheet nativa do Android com a mensagem de desafio pré-preenchida
## (singleton `ArcShare` do plugin v2 em `addons/arc_share`). Sem popup — o
## toque no botão já dispara o compartilhamento direto.
##
## Fora do Android (editor/desktop) ou sem o plugin carregado, o fallback é
## apenas a cópia para a área de transferência: o fluxo manual continua
## funcionando pela tela "Importar seed" de `custom_levels`.

const PLUGIN_NAME := "ArcShare"

## Mensagem padrão do desafio. A seed fica isolada na última linha, sem
## aspas/blocos/marcadores, para permitir seleção manual no WhatsApp e em
## outros apps que não linkificam texto longo.
const MESSAGE_TEMPLATE := "Estou te desafiando a passar de um nível que eu fiz, acha que consegue?\n\nCOPIE ESTA SEED PARA JOGAR:\n%s"

## Resultado de `share()` — usado pela UI para escolher o hint.
enum Result {
	FAILED,          ## nada copiado e nada aberto
	CLIPBOARD_ONLY,  ## seed copiada, sem Sharesheet (desktop/editor)
	SHARED,          ## Sharesheet nativa aberta
}


## Monta a mensagem de desafio com a seed isolada na linha final.
static func build_message(seed: String) -> String:
	return MESSAGE_TEMPLATE % seed


## Copia a seed. A escrita na área de transferência é sempre tentada; a
## confirmação por round-trip (get == seed) só é usada fora do Android,
## porque o Android 10+ nega a LEITURA (`clipboard_get`) para apps sem foco
## de janela — ex.: o diálogo de modo imersivo que aparece na largada —
## mesmo que a escrita tenha sido aceita (ClipboardService só bloqueia reads).
static func copy_seed(seed: String) -> bool:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return false
	DisplayServer.clipboard_set(seed)
	if OS.has_feature("android"):
		return true
	return DisplayServer.clipboard_get() == seed


## Executa o compartilhamento: 1) copiar a seed; 2) abrir a Sharesheet nativa
## com a mensagem já preenchida. Nunca abre popup próprio e nunca lança erro —
## devolve o `Result` para a tela mostrar o hint adequado.
static func share(seed: String) -> Result:
	var clipboard_ok := copy_seed(seed)
	if Engine.has_singleton(PLUGIN_NAME):
		var plugin: Object = Engine.get_singleton(PLUGIN_NAME)
		if plugin != null and _plugin_can_share(plugin):
			if bool(plugin.call("shareText", build_message(seed))):
				return Result.SHARED
	if clipboard_ok:
		return Result.CLIPBOARD_ONLY
	return Result.FAILED


## O singleton é um `JNISingleton`: `has_method` NÃO enxerga os métodos Java
## expostos com `@UsedByGodot` (eles vivem no method_map interno, resolvidos
## por `JNISingleton.callp`). O teste correto é `has_java_method`; a chamada em
## si é `call("shareText", …)`. Fallback para `has_method` caso o objeto venha
## de outra implementação.
static func _plugin_can_share(plugin: Object) -> bool:
	if plugin.has_method("has_java_method"):
		return bool(plugin.call("has_java_method", "shareText"))
	return plugin.has_method("shareText")


## Hint amigável para a UI (pt-BR) a partir do resultado de `share()`.
static func hint_for(result: Result) -> String:
	match result:
		Result.SHARED:
			return "Seed copiada — escolha o app para enviar o desafio"
		Result.CLIPBOARD_ONLY:
			return "Seed copiada (compartilhamento nativo disponível no Android)"
		_:
			return "Não foi possível copiar a seed"
