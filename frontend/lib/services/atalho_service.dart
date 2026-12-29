import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/lancamento_model.dart';

/// Lançar a partir da tela inicial do celular: atalhos ao segurar o ícone e, no
/// Android, o widget. O código de cada sistema só avisa o que foi tocado; quem
/// abre o formulário é a [MainNavigationScreen], depois do login.
class AtalhoService {
  AtalhoService._();

  static const canal = MethodChannel('finup/atalhos');

  /// Tocado e ainda não aberto.
  static final pendente = ValueNotifier<TipoLancamento?>(null);

  /// A tela inicial deste aparelho aceita receber o widget pelo app.
  static final podeFixar = ValueNotifier(false);

  static Future<void> iniciar() async {
    canal.setMethodCallHandler((chamada) async {
      if (chamada.method == 'abrir') _receber(chamada.arguments);
    });
    try {
      _receber(await canal.invokeMethod<String>('pendente'));
      podeFixar.value = await canal.invokeMethod<bool>('podeFixar') ?? false;
    } on MissingPluginException {
      // Web e computador não têm atalhos.
    } on PlatformException catch (e) {
      debugPrint('Atalhos: $e');
    }
  }

  static void _receber(Object? tipo) {
    final t = TipoLancamento.values.asNameMap()[tipo];
    if (t != null) pendente.value = t;
  }

  /// Entrega o pedido uma vez só.
  static TipoLancamento? pegar() {
    final t = pendente.value;
    pendente.value = null;
    return t;
  }

  /// Pede ao Android para pôr o widget na tela inicial; ele pergunta à pessoa.
  static Future<bool> fixar() async {
    try {
      return await canal.invokeMethod<bool>('fixar') ?? false;
    } catch (_) {
      return false;
    }
  }
}
