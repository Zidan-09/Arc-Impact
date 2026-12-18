package com.arvenis.arcimpact.share;

import android.app.Activity;
import android.content.Intent;
import android.util.Log;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

/**
 * Plugin Android (arquitetura v2) do Arc Impact: expõe o singleton "ArcShare"
 * ao GDScript para abrir a Sharesheet nativa do Android com texto pré-preenchido.
 *
 * Registrado no manifest do app via meta-data
 * `org.godotengine.plugin.v2.ArcShare` (manifest merger do Gradle).
 */
public class ArcSharePlugin extends GodotPlugin {
	private static final String TAG = "ArcShare";

	public ArcSharePlugin(Godot godot) {
		super(godot);
		// Diagnóstico no logcat: confirma que a engine instanciou o plugin.
		Log.i(TAG, "ArcShare plugin carregado");
	}

	@Override
	public String getPluginName() {
		return "ArcShare";
	}

	/**
	 * Abre a tela nativa de compartilhamento (Sharesheet) com o texto enviado.
	 * Chamado do GDScript: ArcShare.shareText(mensagem).
	 *
	 * @return true se a Sharesheet foi aberta; false em caso de falha
	 *         (sem atividade, texto vazio ou nenhuma app compatível).
	 */
	@UsedByGodot
	public boolean shareText(String text) {
		if (text == null || text.trim().isEmpty()) {
			return false;
		}
		try {
			Activity activity = getActivity();
			if (activity == null) {
				return false;
			}
			Intent intent = new Intent(Intent.ACTION_SEND);
			intent.setType("text/plain");
			intent.putExtra(Intent.EXTRA_TEXT, text);
			// createChooser garante a Sharesheet do sistema mesmo quando só
			// existe um app capaz de receber (ex.: só WhatsApp instalado).
			activity.startActivity(Intent.createChooser(intent, null));
			return true;
		} catch (Exception e) {
			Log.e(TAG, "Falha ao abrir a Sharesheet: " + e.getMessage(), e);
			return false;
		}
	}
}
