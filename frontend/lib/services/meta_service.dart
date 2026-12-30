import 'package:flutter/foundation.dart';

import '../core/chave_envio.dart';
import '../core/movimento.dart';
import '../models/meta_model.dart';
import 'api_client.dart';

/// Serviço de metas financeiras integrado ao backend (/goals).
class MetaService {
  MetaService._();

  static List<MetaModel> _metas = [];

  /// Incrementado a cada mudança (a Início mostra a primeira meta).
  static final ValueNotifier<int> revisao = ValueNotifier<int>(0);

  static List<MetaModel> get metas => List.unmodifiable(_metas);

  static bool _carregado = false;

  /// Se as metas já foram carregadas nesta sessão (ver LancamentoService.carregado).
  static bool get carregado => _carregado;

  /// Erro da última carga, ou `null` se ela deu certo.
  static final ValueNotifier<ApiException?> falha = ValueNotifier(null);

  static Future<List<MetaModel>> carregar({bool marcarNovas = false}) async {
    try {
      final metas = await _carregar(marcarNovas);
      falha.value = null;
      return metas;
    } on ApiException catch (e) {
      falha.value = e;
      rethrow;
    } catch (_) {
      falha.value = ApiException('Não foi possível carregar suas metas.');
      rethrow;
    }
  }

  static Future<List<MetaModel>> _carregar(bool marcarNovas) async {
    final dados = await ApiClient.get('/goals');
    final antes = {for (final m in _metas) m.chave};
    _metas = (dados as List)
        .map((m) => MetaModel.fromApi(Map<String, dynamic>.from(m as Map)))
        .toList();
    if (marcarNovas) {
      ListasVivas.marcarNovos(
        _metas.map((m) => m.chave).where((k) => !antes.contains(k)),
      );
    }
    _carregado = true;
    revisao.value++;
    return _metas;
  }

  /// Repetir com a mesma [chaveEnvio] não cria outra meta.
  static Future<void> criar({
    required String titulo,
    required double valorMeta,
    double valorInicial = 0,
    String icone = 'flag',
    String? chaveEnvio,
  }) async {
    final dados = await ApiClient.post('/goals', {
      'title': titulo,
      'target_amount': valorMeta,
      'current_amount': valorInicial,
      'icon': icone,
      'chave_envio': chaveEnvio ?? novaChaveEnvio(),
    });
    await _aplicar(dados);
  }

  /// Soma um aporte à meta. A soma é feita no servidor, então dois
  /// aportes ao mesmo tempo não se sobrescrevem. Repetir com a mesma
  /// [chaveEnvio] não soma de novo.
  static Future<void> aportar(MetaModel meta, double valor, {String? chaveEnvio}) async {
    final dados = await ApiClient.post('/goals/${meta.id}/aportes', {
      'amount': valor,
      'chave_envio': chaveEnvio ?? novaChaveEnvio(),
    });
    await _aplicar(dados);
  }

  /// Põe na lista a meta devolvida pela API. Não depende de outra consulta:
  /// se ela falhasse, um aporte já gravado apareceria como erro.
  static Future<void> _aplicar(dynamic dados) async {
    if (!_carregado) {
      // A lista ainda não veio: uma falha aqui fica em [falha].
      await carregar(marcarNovas: true).catchError((_) => _metas);
      return;
    }
    final meta = MetaModel.fromApi(Map<String, dynamic>.from(dados as Map));
    final i = _metas.indexWhere((m) => m.id == meta.id);
    if (i >= 0) {
      _metas[i] = meta;
    } else {
      _metas.insert(0, meta);
      ListasVivas.marcarNovos([meta.chave]);
    }
    revisao.value++;
  }

  static Future<void> remover(String id) async {
    await ApiClient.delete('/goals/$id');
    _metas.removeWhere((m) => m.id == id);
    revisao.value++;
  }

  static void limpar() {
    _metas = [];
    _carregado = false;
    falha.value = null;
    revisao.value++;
  }
}
