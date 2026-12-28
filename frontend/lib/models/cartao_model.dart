/// Um cartão de crédito: só o nome, os dias e o limite. O FinUp nunca pede o
/// número do cartão.
///
/// A fatura é identificada pelo mês em que vence ([DateTime] no dia 1). As contas
/// de datas são as mesmas do servidor (backend/src/utils/cartoes.js).
class CartaoModel {
  final String id;
  final String nome;

  /// Dia do mês (1 a 31). Em mês mais curto, vale o último dia.
  final int fechamento;
  final int vencimento;
  final double? limite;

  /// Não aparece mais para novas compras; as faturas continuam.
  final bool arquivado;

  /// Mês da fatura mais antiga com compras (`null` se não há nenhuma).
  final DateTime? primeiraFatura;

  const CartaoModel({
    required this.id,
    required this.nome,
    required this.fechamento,
    required this.vencimento,
    this.limite,
    this.arquivado = false,
    this.primeiraFatura,
  });

  factory CartaoModel.fromApi(Map<String, dynamic> m) {
    final comCompras = [
      for (final f in m['faturas'] as List? ?? const [])
        if ((f['compras'] as num) > 0) f['mes'].toString(),
    ];
    return CartaoModel(
      id: m['id'].toString(),
      nome: m['nome'].toString(),
      fechamento: (m['fechamento'] as num).toInt(),
      vencimento: (m['vencimento'] as num).toInt(),
      limite: (m['limite'] as num?)?.toDouble(),
      arquivado: m['arquivado'] == 1 || m['arquivado'] == true,
      primeiraFatura: comCompras.isEmpty ? null : DateTime.parse('${comCompras.first}-01'),
    );
  }

  static DateTime _noMes(DateTime mes, int dia) {
    final ultimo = DateTime(mes.year, mes.month + 1, 0).day;
    return DateTime(mes.year, mes.month, dia < ultimo ? dia : ultimo);
  }

  /// Dia em que vence a fatura de [mes].
  DateTime venceEm(DateTime mes) => _noMes(mes, vencimento);

  /// Dia em que fecha a fatura de [mes]: no mesmo mês ou, se o fechamento vem
  /// depois do vencimento, no anterior.
  DateTime fechaEm(DateTime mes) =>
      _noMes(fechamento < vencimento ? mes : DateTime(mes.year, mes.month - 1), fechamento);

  /// Fatura em que cai uma compra feita em [dia]. No dia do fechamento, já vai
  /// para a seguinte.
  DateTime faturaDe(DateTime dia) {
    final compra = DateTime(dia.year, dia.month, dia.day);
    var mes = DateTime(dia.year, dia.month);
    while (!fechaEm(mes).isAfter(compra)) {
      mes = DateTime(mes.year, mes.month + 1);
    }
    return mes;
  }
}
