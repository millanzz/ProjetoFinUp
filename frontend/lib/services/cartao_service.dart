import 'package:flutter/foundation.dart';

import '../core/chave_envio.dart';
import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/cartao_model.dart';
import '../models/lancamento_model.dart';
import 'api_client.dart';
import 'lancamento_service.dart';

/// As compras de um cartão que vencem no mesmo mês.
class Fatura {
  final CartaoModel cartao;

  /// Mês do vencimento (dia 1).
  final DateTime mes;
  final List<LancamentoModel> compras;

  const Fatura(this.cartao, this.mes, this.compras);

  double _soma(bool Function(LancamentoModel) teste) =>
      Fmt.centavos(compras.where(teste).fold(0.0, (s, l) => s + l.valor));

  double get total => _soma((_) => true);

  /// O que falta pagar do que já foi comprado.
  double get aPagar => _soma((l) => !l.pago && l.jaComprada);

  /// O que ainda vai ser cobrado: assinaturas com data depois de hoje.
  double get previsto => _soma((l) => !l.pago && !l.jaComprada);

  DateTime get fecha => cartao.fechaEm(mes);
  DateTime get vence => compras.isEmpty ? cartao.venceEm(mes) : compras.first.data;

  bool get fechada => !fecha.isAfter(Relogio.hoje);
  bool get paga => compras.isNotEmpty && compras.every((l) => l.pago);
  bool get atrasada => aPagar > 0 && vence.isBefore(Relogio.hoje);
}

/// Cartões de crédito (/cartoes).
///
/// Uma compra no cartão é uma despesa comum, em aberto até a fatura ser paga (ver
/// [LancamentoModel.cartaoId]). Por isso o limite usado e a fatura atual saem dos
/// lançamentos que já estão no aparelho, sem outra consulta.
class CartaoService {
  CartaoService._();

  static List<CartaoModel> _cartoes = [];
  static bool _carregado = false;

  static final ValueNotifier<int> revisao = ValueNotifier<int>(0);
  static final ValueNotifier<ApiException?> falha = ValueNotifier(null);

  static bool get carregado => _carregado;
  static List<CartaoModel> get cartoes => List.unmodifiable(_cartoes);
  static List<CartaoModel> get ativos => _cartoes.where((c) => !c.arquivado).toList();

  static CartaoModel? porId(String? id) => _cartoes.where((c) => c.id == id).firstOrNull;

  static Future<void> carregar() async {
    try {
      final dados = await ApiClient.get('/cartoes') as List;
      _cartoes = [
        for (final m in dados) CartaoModel.fromApi(Map<String, dynamic>.from(m as Map)),
      ];
      _carregado = true;
      falha.value = null;
      revisao.value++;
    } on ApiException catch (e) {
      falha.value = e;
      rethrow;
    } catch (_) {
      falha.value = ApiException('Não foi possível carregar seus cartões.');
      rethrow;
    }
  }

  static Map<String, dynamic> _corpo(String nome, int fechamento, int vencimento, double? limite) => {
        'nome': nome,
        'fechamento': fechamento,
        'vencimento': vencimento,
        'limite': limite,
      };

  /// Repetir com a mesma [chaveEnvio] não cria outro cartão.
  static Future<CartaoModel> criar({
    required String nome,
    required int fechamento,
    required int vencimento,
    double? limite,
    String? chaveEnvio,
  }) async =>
      _aplicar(await ApiClient.post('/cartoes', {
        ..._corpo(nome, fechamento, vencimento, limite),
        'chave_envio': chaveEnvio ?? novaChaveEnvio(),
      }));

  static Future<CartaoModel> editar(
    CartaoModel c, {
    required String nome,
    required int fechamento,
    required int vencimento,
    double? limite,
  }) async {
    final novo = _aplicar(
      await ApiClient.put('/cartoes/${c.id}', _corpo(nome, fechamento, vencimento, limite)),
    );
    // O vencimento novo vale também para as faturas que ainda vão vencer, e as
    // listas mostram o nome.
    await LancamentoService.recarregarDepoisDeGravar();
    return novo;
  }

  static Future<void> reativar(CartaoModel c) async {
    _aplicar(await ApiClient.put('/cartoes/${c.id}', {'arquivado': false}));
  }

  static CartaoModel _aplicar(dynamic dados) {
    final c = CartaoModel.fromApi(Map<String, dynamic>.from(dados as Map));
    final i = _cartoes.indexWhere((x) => x.id == c.id);
    i >= 0 ? _cartoes[i] = c : _cartoes.add(c);
    revisao.value++;
    return c;
  }

  /// Exclui o cartão ou, se ele já tem compras, arquiva. Devolve se arquivou.
  static Future<bool> remover(CartaoModel c) async {
    final r = await ApiClient.delete('/cartoes/${c.id}');
    final arquivou = r is Map && r['arquivado'] == true;
    if (arquivou) {
      await carregar().catchError((_) {});
    } else {
      _cartoes.removeWhere((x) => x.id == c.id);
      revisao.value++;
    }
    return arquivou;
  }

  /// Marca a fatura como paga (só o que já foi comprado) ou volta para em aberto.
  /// Devolve as compras que mudaram; com [ids], mexe só nelas (para o "Desfazer").
  static Future<List<int>> pagarFatura(
    String cartaoId,
    DateTime mes,
    bool pago, {
    List<int>? ids,
  }) async {
    final r = await ApiClient.put('/cartoes/$cartaoId/faturas/${mesApi(mes)}', {
      'pago': pago,
      if (ids != null) 'ids': ids,
    });
    await LancamentoService.recarregarDepoisDeGravar();
    return (r['alteradas'] as List).cast<int>();
  }

  /// "2027-01"
  static String mesApi(DateTime mes) => LancamentoService.dia(mes).substring(0, 7);

  static Iterable<LancamentoModel> _compras(CartaoModel c) =>
      LancamentoService.comAtrasados.where((l) => l.cartaoId == c.id);

  /// Fatura em que cairia uma compra feita hoje.
  static Fatura atual(CartaoModel c) => doAparelho(c, c.faturaDe(Relogio.hoje));

  /// Completa só para o mês atual em diante (ver [LancamentoService.cobre]).
  static Fatura doAparelho(CartaoModel c, DateTime mes) => Fatura(
        c,
        mes,
        _compras(c).where((l) => Fmt.mesmoMes(l.data, mes)).toList(),
      );

  /// Uma fatura de mês anterior, buscada no servidor.
  static Future<Fatura> buscar(CartaoModel c, DateTime mes) async {
    final compras = <LancamentoModel>[];
    Object? offset = 0;
    while (offset != null) {
      final r = await ApiClient.get(
        '/lancamentos?cartao=${c.id}&month=${mesApi(mes)}&limit=1000&offset=$offset',
      ) as Map;
      compras.addAll((r['itens'] as List).map((m) => LancamentoService.doExtrato(m as Map)));
      offset = r['proximo_offset'];
    }
    return Fatura(c, mes, compras);
  }

  /// Quanto do limite está ocupado: tudo o que já foi comprado e não foi pago,
  /// inclusive as parcelas das próximas faturas.
  static double usado(CartaoModel c) => Fmt.centavos(_compras(c)
      .where((l) => !l.pago && l.jaComprada)
      .fold(0.0, (s, l) => s + l.valor));

  /// Meses das faturas com algo a pagar, da mais antiga para a mais nova.
  static List<DateTime> mesesComDivida(CartaoModel c) => {
        for (final l in _compras(c))
          if (!l.pago && l.jaComprada) DateTime(l.data.year, l.data.month),
      }.toList()
        ..sort();

  /// Última fatura com alguma compra no aparelho, ou a atual.
  static DateTime ultimaFatura(CartaoModel c) {
    var mes = c.faturaDe(Relogio.hoje);
    for (final l in _compras(c)) {
      if (l.data.isAfter(DateTime(mes.year, mes.month + 1, 0))) {
        mes = DateTime(l.data.year, l.data.month);
      }
    }
    return mes;
  }

  static void limpar() {
    _cartoes = [];
    _carregado = false;
    falha.value = null;
    revisao.value++;
  }
}
