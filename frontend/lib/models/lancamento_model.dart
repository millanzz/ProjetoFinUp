import '../core/relogio.dart';

enum TipoLancamento { receita, despesa }

class LancamentoModel {
  final String id;
  final String titulo;
  final double valor;

  /// Só o dia, sem hora: um lançamento criado agora é igual ao que volta da API.
  final DateTime data;
  final TipoLancamento tipo;
  final String? categoria;
  final bool parcelado;

  /// Já foi pago (ou recebido). Em aberto, [data] é o vencimento.
  final bool pago;

  /// Parcelamento: todas as parcelas de uma compra têm o mesmo grupo.
  final String? parcelaGrupo;
  final int? parcelaNumero;
  final int? parcelaTotal;

  LancamentoModel({
    String? id,
    required this.titulo,
    required this.valor,
    required DateTime data,
    required this.tipo,
    this.categoria,
    this.parcelado = false,
    this.pago = true,
    this.parcelaGrupo,
    this.parcelaNumero,
    this.parcelaTotal,
  })  : id = id ?? DateTime.now().millisecondsSinceEpoch.toString(),
        data = DateTime(data.year, data.month, data.day);

  bool get isReceita => tipo == TipoLancamento.receita;

  /// Em aberto e com o vencimento antes de hoje.
  bool get atrasado => !pago && data.isBefore(Relogio.hoje);

  /// "Atrasada", "Vence hoje", "Em aberto"… (`null` quando já foi pago).
  String? get rotuloSituacao {
    if (pago) return null;
    if (atrasado) return 'Atrasada';
    if (!data.isAfter(Relogio.hoje)) return isReceita ? 'A receber hoje' : 'Vence hoje';
    return isReceita ? 'A receber' : 'Em aberto';
  }

  /// "paga" ou "recebida".
  String get textoPago => isReceita ? 'recebida' : 'paga';

  /// Identifica a linha nas listas (receitas e despesas têm ids separados).
  String get chave => '${tipo.name}-$id';

  /// Faz parte de um parcelamento com 2 ou mais parcelas.
  bool get isParcela => parcelaGrupo != null && (parcelaTotal ?? 0) > 1;

  /// "Parcela 3/12" (ou null quando não é parcela).
  String? get rotuloParcela =>
      isParcela ? 'Parcela $parcelaNumero/$parcelaTotal' : null;

  /// Data no formato exibido no app (DD/MM/AAAA)
  String get dataFormatada =>
      "${data.day.toString().padLeft(2, '0')}/"
      "${data.month.toString().padLeft(2, '0')}/"
      "${data.year}";

  /// Data no formato aceito pelo backend (YYYY-MM-DD)
  String get dataApi =>
      "${data.year.toString().padLeft(4, '0')}-"
      "${data.month.toString().padLeft(2, '0')}-"
      "${data.day.toString().padLeft(2, '0')}";

  /// Cria a partir do JSON retornado pela API (/incomes e /expenses)
  factory LancamentoModel.fromApi(
    Map<String, dynamic> map,
    TipoLancamento tipo,
  ) {
    final descricao = map['description'];
    final categoria = map['category_name'];

    return LancamentoModel(
      id: map['id'].toString(),
      titulo: (descricao != null && descricao.toString().isNotEmpty)
          ? descricao.toString()
          : (categoria?.toString() ?? 'Sem descrição'),
      valor: (map['amount'] as num).toDouble(),
      data: DateTime.tryParse(map['date'].toString()) ?? DateTime.now(),
      tipo: tipo,
      categoria: categoria?.toString(),
      parcelado: map['parcelado'] == 1 || map['parcelado'] == true,
      pago: map['pago'] != 0,
      parcelaGrupo: map['parcela_grupo']?.toString(),
      parcelaNumero: (map['parcela_numero'] as num?)?.toInt(),
      parcelaTotal: (map['parcela_total'] as num?)?.toInt(),
    );
  }

  /// Corpo enviado para a API na criação/edição.
  /// Com [parcelas] ≥ 2, o backend divide [valor] (total) em parcelas mensais.
  /// [chaveEnvio] identifica o envio: repeti-lo não grava outro lançamento.
  Map<String, dynamic> toApiJson({int? categoryId, int? parcelas, String? chaveEnvio}) => {
        'amount': valor,
        'description': titulo,
        'date': dataApi,
        if (categoryId != null) 'category_id': categoryId,
        'parcelado': parcelado,
        'pago': pago,
        if (parcelas != null && parcelas >= 2) 'parcelas': parcelas,
        if (chaveEnvio != null) 'chave_envio': chaveEnvio,
      };

  LancamentoModel comSituacao(bool pago) => LancamentoModel(
        id: id,
        titulo: titulo,
        valor: valor,
        data: data,
        tipo: tipo,
        categoria: categoria,
        parcelado: parcelado,
        pago: pago,
        parcelaGrupo: parcelaGrupo,
        parcelaNumero: parcelaNumero,
        parcelaTotal: parcelaTotal,
      );
}
