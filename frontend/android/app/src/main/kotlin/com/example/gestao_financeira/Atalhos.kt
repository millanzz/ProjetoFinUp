package com.example.gestao_financeira

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build

/** "Nova despesa" e "Nova receita", ao segurar o ícone do app. */
object Atalhos {
    const val DESPESA = "despesa"
    const val RECEITA = "receita"
    private const val ACAO = "br.com.finup.app.NOVA_"

    /** Abre o app no formulário, sem fechar o que já estiver aberto nele. */
    fun intent(contexto: Context, tipo: String): Intent =
        Intent(contexto, MainActivity::class.java)
            .setAction(ACAO + tipo)
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )

    fun tipoDe(intent: Intent?): String? = when (intent?.action) {
        ACAO + DESPESA -> DESPESA
        ACAO + RECEITA -> RECEITA
        else -> null
    }

    // Publicados pelo código, e não pelo manifesto: os do manifesto sempre
    // reiniciam o app, e um formulário pela metade se perderia.
    fun publicar(contexto: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        fun atalho(tipo: String, nome: Int, icone: Int, ordem: Int) =
            ShortcutInfo.Builder(contexto, "nova_$tipo")
                .setShortLabel(contexto.getString(nome))
                .setIcon(Icon.createWithResource(contexto, icone))
                .setIntent(intent(contexto, tipo))
                .setRank(ordem)
                .build()
        try {
            contexto.getSystemService(ShortcutManager::class.java)?.dynamicShortcuts = listOf(
                atalho(DESPESA, R.string.nova_despesa, R.drawable.atalho_despesa, 0),
                atalho(RECEITA, R.string.nova_receita, R.drawable.atalho_receita, 1),
            )
        } catch (_: RuntimeException) {
            // Um aparelho que recuse os atalhos não pode impedir o app de abrir.
        }
    }
}
