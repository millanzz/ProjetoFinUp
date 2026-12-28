import '../core/formatters.dart';
import '../core/relogio.dart';
import 'repeticao_model.dart';

enum TipoLancamento { receita, despesa }

/// Até onde vale uma edição: só este, este e os próximos em aberto, ou todas as
/// parcelas da compra.
enum Alcance { este, proximos, todos }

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

  /// Vencimento original de uma parcela antecipada ([data] é o dia do pagamento).
  final DateTime? antecipadaDe;

  /// De quanto em quanto tempo se repete (`null` se não se repete ou se a
  /// repetição já foi encerrada).
  final Frequencia? repete;

  /// Repetição: todas têm o mesmo [recorrenciaId], na ordem de [recorrenciaOrdem].
  final String? recorrenciaId;
  final int? recorrenciaOrdem;

  /// Compra no cartão: [data] é o vencimento da fatura em que ela caiu, e
  /// [compraEm] é o dia da compra. É paga junto com a fatura.
  final String? cartaoId;
  final String? cartaoNome;
  final DateTime? compraEm;

  /// Só na linha que representa uma fatura inteira (ver [juntarFaturas]).
  final List<LancamentoModel>? comprasDaFatura;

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
    this.antecipadaDe,
    this.repete,
    this.recorrenciaId,
    this.recorrenciaOrdem,
    this.cartaoId,
    this.cartaoNome,
    this.compraEm,
    this.comprasDaFatura,
  })  : id = id ?? DateTime.now().millisecondsSinceEpoch.toString(),
        data = DateTime(data.year, data.month, data.day);

  bool get isReceita => tipo == TipoLancamento.receita;

  /// Em aberto e com o vencimento antes de hoje.
  bool get atrasado => !pago && data.isBefore(Relogio.hoje);

  bool get noCartao => cartaoId != null;
  bool get isFatura => comprasDaFatura != null;

  /// Falso numa assinatura no cartão que ainda vai ser cobrada.
  bool get jaComprada => compraEm == null || !compraEm!.isAfter(Relogio.hoje);

  /// Troca as compras em aberto no cartão por uma linha para cada fatura, com o
  /// total: é assim que a pessoa paga. As outras contas ficam como estão.
  static List<LancamentoModel> juntarFaturas(Iterable<LancamentoModel> contas) {
    final linhas = <LancamentoModel>[];
    final faturas = <String, List<LancamentoModel>>{};
    for (final l in contas) {
      if (!l.noCartao || l.pago) {
        linhas.add(l);
      } else {
        faturas.putIfAbsent('${l.cartaoId}-${l.data.year}-${l.data.month}', () => []).add(l);
      }
    }
    for (final MapEntry(key: chave, value: compras) in faturas.entries) {
      linhas.add(LancamentoModel(
        id: 'fatura-$chave',
        titulo: 'Fatura ${compras.first.cartaoNome}',
        valor: compras.fold<int>(0, (s, l) => s + (l.valor * 100).round()) / 100,
        data: compras.first.data,
        tipo: TipoLancamento.despesa,
        categoria: 'Cartão',
        pago: false,
        cartaoId: compras.first.cartaoId,
        cartaoNome: compras.first.cartaoNome,
        comprasDaFatura: compras,
      ));
    }
    return linhas..sort((a, b) => a.data.compareTo(b.data));
  }

  /// "Atrasada", "Vence hoje", "Em aberto"… (`null` quando já foi pago).
  String? get rotuloSituacao {
    if (pago) return null;
    if (noCartao && !isFatura) {
      return 'Fatura $cartaoNome de ${Fmt.meses[data.month - 1]}${atrasado ? ', atrasada' : ''}';
    }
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
  String get dataApi => _dia(data);

  static String _dia(DateTime d) =>
      "${d.year.toString().padLeft(4, '0')}-"
      "${d.month.toString().padLeft(2, '0')}-"
      "${d.day.toString().padLeft(2, '0')}";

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
      antecipadaDe: DateTime.tryParse('${map['antecipada_de']}'),
      repete: Frequencia.daApi(map['repete']),
      recorrenciaId: map['recorrencia_id']?.toString(),
      recorrenciaOrdem: (map['recorrencia_ordem'] as num?)?.toInt(),
      cartaoId: map['cartao_id']?.toString(),
      cartaoNome: map['cartao_nome']?.toString(),
      compraEm: DateTime.tryParse('${map['compra_em']}'),
    );
  }

  /// Corpo enviado para a API na criação/edição.
  /// Com [parcelas] ≥ 2, o backend divide [valor] (total) em parcelas mensais.
  /// Com [repetir], o backend cria os próximos conforme o tempo passa.
  /// [chaveEnvio] identifica o envio: repeti-lo não grava outro lançamento.
  /// No cartão vão o dia da compra e a fatura (o mês de [data]); a situação é a
  /// da fatura, que o servidor conhece.
  Map<String, dynamic> toApiJson({
    int? categoryId,
    int? parcelas,
    Frequencia? repetir,
    String? chaveEnvio,
  }) =>
      {
        'amount': valor,
        'description': titulo,
        if (noCartao) ...{
          'cartao_id': int.parse(cartaoId!),
          'compra_em': _dia(compraEm!),
          'fatura': dataApi.substring(0, 7),
        } else ...{
          'date': dataApi,
          'pago': pago,
          if (!isReceita) 'cartao_id': null,
        },
        if (categoryId != null) 'category_id': categoryId,
        'parcelado': parcelado,
        if (parcelas != null && parcelas >= 2) 'parcelas': parcelas,
        if (repetir != null) 'repetir': repetir.name,
        if (chaveEnvio != null) 'chave_envio': chaveEnvio,
      };

  LancamentoModel copiar({
    String? id,
    double? valor,
    DateTime? data,
    bool? pago,
    bool semRepeticao = false,
  }) =>
      LancamentoModel(
        id: id ?? this.id,
        titulo: titulo,
        valor: valor ?? this.valor,
        data: data ?? this.data,
        tipo: tipo,
        categoria: categoria,
        parcelado: parcelado,
        pago: pago ?? this.pago,
        parcelaGrupo: parcelaGrupo,
        parcelaNumero: parcelaNumero,
        parcelaTotal: parcelaTotal,
        antecipadaDe: antecipadaDe,
        repete: semRepeticao ? null : repete,
        recorrenciaId: recorrenciaId,
        recorrenciaOrdem: recorrenciaOrdem,
        cartaoId: cartaoId,
        cartaoNome: cartaoNome,
        compraEm: compraEm,
      );
}
