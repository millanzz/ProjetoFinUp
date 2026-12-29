package com.example.gestao_financeira

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Entrega ao app o que foi tocado no atalho do ícone ou no widget. */
class MainActivity : FlutterActivity() {
    private var canal: MethodChannel? = null

    /** Tocado com o app fechado: o app busca quando estiver pronto. */
    private var pendente: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Recriada pelo sistema, ou reaberta pelos apps recentes: o toque é antigo.
        val antigo = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!antigo) pendente = Atalhos.tipoDe(intent)
        super.onCreate(savedInstanceState)
        Atalhos.publicar(this)
        LancarWidget.reativar(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        canal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finup/atalhos").apply {
            setMethodCallHandler { chamada, resposta ->
                when (chamada.method) {
                    "pendente" -> resposta.success(pendente).also { pendente = null }
                    "podeFixar" -> resposta.success(LancarWidget.podeFixar(this@MainActivity))
                    "fixar" -> resposta.success(LancarWidget.fixar(this@MainActivity))
                    else -> resposta.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        canal?.setMethodCallHandler(null)
        canal = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Atalhos.tipoDe(intent)?.let { canal?.invokeMethod("abrir", it) }
    }
}
