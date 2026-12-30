import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/lancamento_model.dart';
import 'lancamento_service.dart';

/// Quanto deve sobrar no fim de um dos próximos meses, só com o que já foi
/// lançado e ainda está em aberto.
class MesPrevisto {
  final DateTime mes;

  /// Em aberto com vencimento neste mês, do primeiro ao último.
  final List<LancamentoModel> itens;
  final double comeca;
  final double aReceber;
  final double aPagar;

  const MesPrevisto({
    required this.mes,
    required this.itens,
    required this.comeca,
    required this.aReceber,
    required this.aPagar,
  });

  double get termina => Fmt.centavos(comeca + aReceber - aPagar);
}

/// Saldo de hoje e saldo previsto (B1).
///
/// - **Hoje**: tudo o que já foi recebido menos tudo o que já foi pago, desde o
///   primeiro lançamento. O que sobrou nos meses anteriores continua contando.
/// - **Fim do mês**: o de hoje mais o que falta receber e menos o que falta
///   pagar até o último dia, inclusive os atrasados.
/// - **Próximos meses**: cada um começa com o que sobrou do anterior.
class Previsao {
  static const mesesAFrente = 3;

  final double saldoHoje;
  final double aReceber;
  final double aPagar;

  /// Tudo o que deve entrar e sair no mês: o que já foi pago ou recebido mais o
  /// que está em aberto até o último dia, com os atrasados.
  final double entradasPrevistas;
  final double saidasPrevistas;

  /// Saldo no fim de cada dia, do dia 1 até hoje.
  final List<double> passado;

  /// Saldo previsto para cada dia, de amanhã até o fim do mês. O que está
  /// atrasado ou vence hoje conta a partir de amanhã.
  final List<double> futuro;
  final List<MesPrevisto> proximos;

  const Previsao({
    required this.saldoHoje,
    required this.aReceber,
    required this.aPagar,
    required this.entradasPrevistas,
    required this.saidasPrevistas,
    required this.passado,
    required this.futuro,
    required this.proximos,
  });

  double get fimDoMes => Fmt.centavos(saldoHoje + aReceber - aPagar);

  /// Com os lançamentos que estão no aparelho.
  factory Previsao.atual() => Previsao.calcular(
        saldoHoje: LancamentoService.saldoHoje,
        lancamentos: LancamentoService.comAtrasados,
        hoje: Relogio.hoje,
      );

  /// [lancamentos] precisa ter os do mês de [hoje] em diante e tudo o que está
  /// em aberto de antes.
  factory Previsao.calcular({
    required double saldoHoje,
    required Iterable<LancamentoModel> lancamentos,
    required DateTime hoje,
  }) {
    final inicio = DateTime(hoje.year, hoje.month);
    final fim = DateTime(hoje.year, hoje.month + 1, 0);
    double comSinal(LancamentoModel l) => l.isReceita ? l.valor : -l.valor;

    // Uma posição a mais: no último dia do mês, o que falta conta depois dele.
    final porDia = List<double>.filled(fim.day + 2, 0);
    final porMes = [for (var i = 0; i < mesesAFrente; i++) <LancamentoModel>[]];
    var pagoNoMes = 0.0, recebido = 0.0, pago = 0.0, aReceber = 0.0, aPagar = 0.0;

    for (final l in lancamentos) {
      if (l.pago) {
        if (l.data.isBefore(inicio)) continue;
        // Pago antes da data (uma parcela adiantada): já saiu do saldo de hoje.
        porDia[l.data.isAfter(hoje) ? hoje.day : l.data.day] += comSinal(l);
        pagoNoMes += comSinal(l);
        // Uma parcela adiantada é gasto do mês dela, como na aba Despesas.
        if (!l.data.isAfter(fim)) l.isReceita ? recebido += l.valor : pago += l.valor;
      } else if (!l.data.isAfter(fim)) {
        porDia[l.data.isAfter(hoje) ? l.data.day : hoje.day + 1] += comSinal(l);
        l.isReceita ? aReceber += l.valor : aPagar += l.valor;
      } else {
        final i = (l.data.year - hoje.year) * 12 + l.data.month - hoje.month - 1;
        if (i < mesesAFrente) porMes[i].add(l);
      }
    }

    var saldo = saldoHoje - pagoNoMes;
    final passado = [for (var d = 1; d <= hoje.day; d++) saldo += porDia[d]];
    final ultimo = hoje.day == fim.day && porDia[fim.day + 1] != 0 ? fim.day + 1 : fim.day;
    final futuro = [for (var d = hoje.day + 1; d <= ultimo; d++) saldo += porDia[d]];

    double soma(List<LancamentoModel> ls, bool receita) => Fmt.centavos(
        ls.where((l) => l.isReceita == receita).fold(0.0, (s, l) => s + l.valor));
    var comeca = Fmt.centavos(saldoHoje + aReceber - aPagar);
    final proximos = <MesPrevisto>[];
    for (var i = 0; i < mesesAFrente; i++) {
      final m = MesPrevisto(
        mes: DateTime(hoje.year, hoje.month + 1 + i),
        itens: porMes[i]..sort((a, b) => a.data.compareTo(b.data)),
        comeca: comeca,
        aReceber: soma(porMes[i], true),
        aPagar: soma(porMes[i], false),
      );
      proximos.add(m);
      comeca = m.termina;
    }

    return Previsao(
      saldoHoje: Fmt.centavos(saldoHoje),
      aReceber: Fmt.centavos(aReceber),
      aPagar: Fmt.centavos(aPagar),
      entradasPrevistas: Fmt.centavos(recebido + aReceber),
      saidasPrevistas: Fmt.centavos(pago + aPagar),
      passado: passado,
      futuro: futuro,
      proximos: proximos,
    );
  }
}
