import 'dart:math' as math;

import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/lancamento_model.dart';
import 'api_client.dart';
import 'lancamento_service.dart';

enum TipoPeriodo {
  mes('Mês', 1),
  trimestre('Trimestre', 3),
  semestre('Semestre', 6),
  ano('Ano', 12),
  livre('Período', 0);

  final String rotulo;

  /// Duração em meses (0 = as datas são escolhidas).
  final int meses;

  const TipoPeriodo(this.rotulo, this.meses);
}

DateTime _ultimoDia(DateTime mes) => DateTime(mes.year, mes.month + 1, 0);
int _meses(DateTime a, DateTime b) => (b.year - a.year) * 12 + b.month - a.month;
DateTime _maisDias(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
int _dias(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Período de um relatório: mês, trimestre, semestre ou ano do calendário, ou
/// duas datas quaisquer. Nunca passa do fim do mês atual, como no Histórico: as
/// parcelas dos próximos meses ainda não foram gastas.
class PeriodoRelatorio {
  static const maximoLivre = 24;

  /// Quantos meses o gráfico mostra, no mínimo, para haver o que comparar.
  static const _noGrafico = 6;

  final TipoPeriodo tipo;
  final DateTime de;
  final DateTime ate;

  /// Último dia do trimestre, semestre ou ano, mesmo que ainda não tenha chegado.
  final DateTime fim;

  const PeriodoRelatorio._(this.tipo, this.de, this.ate, this.fim);

  /// O mês, trimestre, semestre ou ano em que [dia] cai.
  factory PeriodoRelatorio.de(TipoPeriodo tipo, DateTime dia) {
    final primeiro = (dia.month - 1) ~/ tipo.meses * tipo.meses + 1;
    final de = DateTime(dia.year, primeiro);
    final fim = _ultimoDia(DateTime(dia.year, primeiro + tipo.meses - 1));
    final limite = Relogio.fimDoMes;
    return PeriodoRelatorio._(tipo, de, fim.isAfter(limite) ? limite : fim, fim);
  }

  factory PeriodoRelatorio.livre(DateTime de, DateTime ate) =>
      PeriodoRelatorio._(TipoPeriodo.livre, de, ate, ate);

  bool get _mesesInteiros => de.day == 1 && ate == _ultimoDia(ate);

  /// Quantos meses do calendário o período toca.
  int get quantosMeses => _meses(de, ate) + 1;

  /// `null` se o período tem um mês cortado: a média por mês enganaria.
  int? get mesesInteiros => _mesesInteiros ? quantosMeses : null;

  /// Com o que comparar: o mesmo trecho do trimestre, semestre ou ano anterior
  /// (em março, janeiro a março do outro ano) ou, em datas livres, os dias
  /// imediatamente antes. Começando no dia 1º, compara os mesmos dias do mês.
  ({DateTime de, DateTime ate}) get anterior {
    if (de.day != 1) {
      final n = _dias(de, ate) + 1;
      return (de: _maisDias(de, -n), ate: _maisDias(de, -1));
    }
    final n = tipo == TipoPeriodo.livre ? quantosMeses : tipo.meses;
    final ultimo = _ultimoDia(DateTime(ate.year, ate.month - n));
    return (
      de: DateTime(de.year, de.month - n),
      ate: _mesesInteiros || ate.day > ultimo.day
          ? ultimo
          : DateTime(ultimo.year, ultimo.month, ate.day),
    );
  }

  /// Meses do gráfico, do mais antigo ao mais novo. Períodos curtos ganham os
  /// meses anteriores; com um mês cortado, só os do período.
  List<DateTime> get mesesDoGrafico {
    final n = _mesesInteiros ? math.max(quantosMeses, _noGrafico) : quantosMeses;
    return [for (var i = n - 1; i >= 0; i--) DateTime(ate.year, ate.month - i)];
  }

  bool contem(DateTime mes) => !mes.isBefore(DateTime(de.year, de.month)) && !mes.isAfter(ate);

  bool get temProximo => tipo != TipoPeriodo.livre && fim.isBefore(Relogio.fimDoMes);

  /// O período vai até um mês que ainda não terminou.
  bool get emAndamento => ate.isAfter(Relogio.hoje);

  /// O anterior ([passo] −1) ou o próximo (1).
  PeriodoRelatorio mover(int passo) =>
      PeriodoRelatorio.de(tipo, DateTime(de.year, de.month + passo * tipo.meses));

  /// Refaz com a data de hoje: o mês pode ter virado com o app aberto.
  PeriodoRelatorio atualizado() =>
      tipo == TipoPeriodo.livre ? this : PeriodoRelatorio.de(tipo, de);

  String get rotulo => rotular(de, fim);
  String get rotuloAnterior => rotular(anterior.de, anterior.ate);

  /// "dezembro de 2026", "outubro a dezembro de 2026", "2026" ou, sem meses
  /// inteiros, "10/11/2026 a 20/12/2026".
  static String rotular(DateTime de, DateTime ate) {
    if (de.day != 1 || ate != _ultimoDia(ate)) {
      return de == ate ? Fmt.dataCurta(de) : '${Fmt.dataCurta(de)} a ${Fmt.dataCurta(ate)}';
    }
    final a = Fmt.meses[de.month - 1], b = '${Fmt.meses[ate.month - 1]} de ${ate.year}';
    if (de.year != ate.year) return '$a de ${de.year} a $b';
    if (de.month == ate.month) return b;
    return de.month == 1 && ate.month == 12 ? '${de.year}' : '$a a $b';
  }
}

/// Uma categoria no período e no anterior.
class CategoriaNoPeriodo {
  final String nome;
  final double valor;
  final double antes;

  const CategoriaNoPeriodo(this.nome, this.valor, this.antes);
}

class _Soma {
  final DateTime mes;
  final TipoLancamento tipo;
  final String categoria;
  final double total;
  final double aberto;

  _Soma(Map m)
      : mes = DateTime.parse('${m['mes']}-01'),
        tipo = m['tipo'] == 'receita' ? TipoLancamento.receita : TipoLancamento.despesa,
        categoria = m['categoria'] == 'Sem categoria' ? 'Outros' : '${m['categoria']}',
        total = (m['total'] as num).toDouble(),
        aberto = (m['aberto'] as num).toDouble();
}

/// Totais de um período, do anterior e de cada mês, por categoria. As somas vêm
/// prontas da API (GET /lancamentos/evolucao).
class Relatorio {
  final PeriodoRelatorio periodo;
  final List<_Soma> _atual;
  final List<_Soma> _antes;
  final List<_Soma> _grafico;

  Relatorio._(this.periodo, this._atual, this._antes, this._grafico);

  static Future<List<_Soma>> _buscar(DateTime de, DateTime ate) async {
    final r = await ApiClient.get(
      '/lancamentos/evolucao?from=${LancamentoService.dia(de)}&to=${LancamentoService.dia(ate)}',
    ) as List;
    return [for (final m in r) _Soma(m as Map)];
  }

  static Future<Relatorio> buscar(PeriodoRelatorio p) async {
    final antes = p.anterior;
    if (p.mesesInteiros == null) {
      final r = await Future.wait([_buscar(p.de, p.ate), _buscar(antes.de, antes.ate)]);
      return Relatorio._(p, r[0], r[1], r[0]);
    }
    // Só meses inteiros: um pedido cobre o período, o anterior e o gráfico.
    final grafico = p.mesesDoGrafico.first;
    final tudo = await _buscar(antes.de.isBefore(grafico) ? antes.de : grafico, p.ate);
    return Relatorio._(
      p,
      tudo.where((s) => p.contem(s.mes)).toList(),
      tudo.where((s) => !s.mes.isBefore(antes.de) && !s.mes.isAfter(antes.ate)).toList(),
      tudo.where((s) => !s.mes.isBefore(grafico)).toList(),
    );
  }

  static double _somar(Iterable<_Soma> somas, TipoLancamento tipo, {String? categoria}) =>
      Fmt.centavos(somas
          .where((s) => s.tipo == tipo && (categoria == null || s.categoria == categoria))
          .fold(0.0, (t, s) => t + s.total));

  double total(TipoLancamento tipo) => _somar(_atual, tipo);
  double totalAntes(TipoLancamento tipo) => _somar(_antes, tipo);

  double get sobrou =>
      Fmt.centavos(total(TipoLancamento.receita) - total(TipoLancamento.despesa));
  double get sobrouAntes =>
      Fmt.centavos(totalAntes(TipoLancamento.receita) - totalAntes(TipoLancamento.despesa));

  double aberto(TipoLancamento tipo) => Fmt.centavos(
      _atual.where((s) => s.tipo == tipo).fold(0.0, (t, s) => t + s.aberto));

  bool get vazio => _atual.isEmpty;
  bool get temAnterior => _antes.isNotEmpty;

  /// Da maior para a menor. As que só existiam no período anterior vêm no fim.
  List<CategoriaNoPeriodo> categorias(TipoLancamento tipo) {
    final nomes = {
      for (final s in [..._atual, ..._antes])
        if (s.tipo == tipo) s.categoria,
    };
    return [
      for (final n in nomes)
        CategoriaNoPeriodo(
          n,
          _somar(_atual, tipo, categoria: n),
          _somar(_antes, tipo, categoria: n),
        ),
    ]..sort((a, b) {
        final v = b.valor.compareTo(a.valor);
        return v != 0 ? v : b.antes.compareTo(a.antes);
      });
  }

  List<DateTime> get meses => periodo.mesesDoGrafico;

  /// Um valor para cada mês de [meses].
  List<double> serie(TipoLancamento tipo, {String? categoria}) => [
        for (final m in meses)
          _somar(_grafico.where((s) => s.mes == m), tipo, categoria: categoria),
      ];
}
