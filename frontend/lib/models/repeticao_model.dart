import 'lancamento_model.dart';

/// De quanto em quanto tempo um lançamento se repete.
enum Frequencia {
  semana('Toda semana', 'Semanal'),
  mes('Todo mês', 'Mensal'),
  ano('Todo ano', 'Anual');

  final String rotulo;

  /// Forma curta, para as linhas das listas.
  final String curto;

  const Frequencia(this.rotulo, this.curto);

  static Frequencia? daApi(Object? nome) =>
      values.where((f) => f.name == nome).firstOrNull;
}

/// Uma conta ou receita que se repete, como cadastrada (GET /recorrencias).
class RepeticaoModel {
  final String id;
  final TipoLancamento tipo;
  final String titulo;
  final double valor;
  final String? categoria;
  final Frequencia frequencia;
  final bool pausada;

  final String? cartaoNome;

  /// Próximo vencimento em aberto ou, no cartão, a próxima cobrança (`null` se estiver pausada).
  final DateTime? proxima;

  const RepeticaoModel({
    required this.id,
    required this.tipo,
    required this.titulo,
    required this.valor,
    required this.frequencia,
    this.categoria,
    this.cartaoNome,
    this.pausada = false,
    this.proxima,
  });

  factory RepeticaoModel.fromApi(Map<String, dynamic> m) {
    final categoria = m['category_name']?.toString();
    final descricao = m['description']?.toString() ?? '';
    return RepeticaoModel(
      id: m['id'].toString(),
      tipo: m['tipo'] == 'receita' ? TipoLancamento.receita : TipoLancamento.despesa,
      titulo: descricao.isNotEmpty ? descricao : (categoria ?? 'Sem descrição'),
      valor: (m['amount'] as num).toDouble(),
      categoria: categoria,
      cartaoNome: m['cartao_nome']?.toString(),
      frequencia: Frequencia.daApi(m['frequencia']) ?? Frequencia.mes,
      pausada: m['pausada'] == 1,
      proxima: DateTime.tryParse('${m['proxima']}'),
    );
  }

  bool get isReceita => tipo == TipoLancamento.receita;
}
