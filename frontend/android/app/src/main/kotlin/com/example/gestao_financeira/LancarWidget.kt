package com.example.gestao_financeira

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews

/**
 * Widget da tela inicial: abre o formulário de despesa ou de receita.
 * Não mostra valores, porque a tela inicial fica à vista de qualquer pessoa.
 */
class LancarWidget : AppWidgetProvider() {
    override fun onUpdate(contexto: Context, gerente: AppWidgetManager, ids: IntArray) =
        ids.forEach { desenhar(contexto, gerente, it) }

    override fun onAppWidgetOptionsChanged(
        contexto: Context, gerente: AppWidgetManager, id: Int, opcoes: Bundle
    ) = desenhar(contexto, gerente, id)

    private fun desenhar(contexto: Context, gerente: AppWidgetManager, id: Int) {
        val largura = gerente.getAppWidgetOptions(id)
            .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val telas = RemoteViews(contexto.packageName, R.layout.widget_lancar)
        // Estreito: o ícone sai para os botões continuarem legíveis.
        telas.setViewVisibility(
            R.id.widget_icone,
            if (largura in 1 until LARGURA_COM_ICONE) View.GONE else View.VISIBLE
        )
        fun aoTocar(vista: Int, intent: Intent) = telas.setOnClickPendingIntent(
            vista,
            PendingIntent.getActivity(
                contexto, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
        )
        aoTocar(R.id.widget_despesa, Atalhos.intent(contexto, Atalhos.DESPESA))
        aoTocar(R.id.widget_receita, Atalhos.intent(contexto, Atalhos.RECEITA))
        contexto.packageManager.getLaunchIntentForPackage(contexto.packageName)
            ?.let { aoTocar(R.id.widget_icone, it) }
        gerente.updateAppWidget(id, telas)
    }

    companion object {
        private const val LARGURA_COM_ICONE = 230

        /**
         * "Forçar parada" desativa os botões; abrir o app os traz de volta.
         * Sem o serviço de widgets (alguns aparelhos), não há o que fazer.
         */
        fun reativar(contexto: Context) {
            val gerente = AppWidgetManager.getInstance(contexto) ?: return
            val ids = gerente.getAppWidgetIds(ComponentName(contexto, LancarWidget::class.java))
            if (ids.isNotEmpty()) LancarWidget().onUpdate(contexto, gerente, ids)
        }

        fun podeFixar(contexto: Context): Boolean =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                AppWidgetManager.getInstance(contexto)?.isRequestPinAppWidgetSupported == true

        /** O Android pergunta à pessoa se quer adicionar. */
        fun fixar(contexto: Context): Boolean =
            podeFixar(contexto) && AppWidgetManager.getInstance(contexto)
                .requestPinAppWidget(ComponentName(contexto, LancarWidget::class.java), null, null)
    }
}
