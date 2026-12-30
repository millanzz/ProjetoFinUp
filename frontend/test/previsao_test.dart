import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:FinUp/core/app_theme.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/previsao.dart';
import 'package:FinUp/widgets/saldo_card.dart';

LancamentoModel _l(double valor, String data, {bool pago = false, bool receita = false}) =>
    LancamentoModel(
      titulo: 'x',
      valor: valor,
      data: DateTime.parse(data),
      tipo: receita ? TipoLancamento.receita : TipoLancamento.despesa,
      pago: pago,
    );

Previsao _calcular(double saldoHoje, List<LancamentoModel> ls, {String hoje = '2026-12-15'}) =>
    Previsao.calcular(saldoHoje: saldoHoje, lancamentos: ls, hoje: DateTime.parse(hoje));

void main() {
  test('PREV-01 fim do mês = hoje + a receber − a pagar, com os atrasados', () {
    final p = _calcular(3029.70, [
      _l(142.80, '2026-12-10'), // atrasada
      _l(300, '2026-10-05'), // atrasada de outro mês
      _l(99.90, '2026-12-31'), // último dia ainda é deste mês
      _l(600, '2026-12-22', receita: true),
      _l(1000, '2027-01-01'), // já é do mês que vem
      _l(640.30, '2026-12-12', pago: true), // já saiu do saldo de hoje
    ]);
    expect(p.saldoHoje, 3029.70);
    expect(p.aPagar, 542.70);
    expect(p.aReceber, 600);
    expect(p.fimDoMes, 3087);
  });

  test('PREV-02 linha do gráfico: começa com o que veio de antes e termina no previsto', () {
    // 500 de antes + 1000 no dia 5 − 200 no dia 10 = 1300 hoje
    final p = _calcular(1300, [
      _l(1000, '2026-12-05', pago: true, receita: true),
      _l(200, '2026-12-10', pago: true),
      _l(100, '2026-12-01'), // atrasada: conta a partir de amanhã
      _l(50, '2026-12-20'),
    ]);
    expect(p.passado, hasLength(15));
    expect(p.futuro, hasLength(16));
    expect(p.passado.first, 500);
    expect(p.passado[4], 1500);
    expect(p.passado.last, p.saldoHoje);
    expect(p.futuro.first, 1200);
    expect(p.futuro.last, p.fimDoMes);
  });

  test('PREV-03 pagar antes do vencimento já sai do saldo de hoje e não conta de novo', () {
    final p = _calcular(700, [
      _l(300, '2026-12-28', pago: true),
      _l(300, '2027-01-28', pago: true),
    ]);
    expect(p.passado.last, 700);
    expect(p.passado[13], 1300);
    expect(p.fimDoMes, 700);
    expect(p.proximos.first.itens, isEmpty);
    expect(p.proximos.first.termina, 700);
  });

  test('PREV-04 próximos meses: cada um começa com o que sobrou, virando o ano', () {
    final p = _calcular(1000, [
      _l(400, '2027-01-20'),
      _l(250, '2027-01-10'),
      _l(900, '2027-02-28'),
      _l(100, '2027-03-31', receita: true),
      _l(5000, '2027-04-01'), // depois dos três meses
    ]);
    expect(p.proximos.map((m) => m.mes), [DateTime(2027), DateTime(2027, 2), DateTime(2027, 3)]);
    expect(p.proximos.map((m) => m.comeca), [1000, 350, -550]);
    expect(p.proximos.map((m) => m.termina), [350, -550, -450]);
    expect(p.proximos.first.itens.map((l) => l.data.day), [10, 20]);
  });

  test('PREV-05 último dia do mês: o que falta conta depois de hoje', () {
    final aberto = _calcular(100, [_l(30, '2026-12-31')], hoje: '2026-12-31');
    expect(aberto.passado, hasLength(31));
    expect(aberto.passado.last, 100);
    expect(aberto.futuro, [70]);
    expect(aberto.fimDoMes, 70);
    expect(_calcular(100, [], hoje: '2026-12-31').futuro, isEmpty);
  });

  test('PREV-06 somas de centavos fecham em zero, sem sobra nem "−0"', () {
    final p = _calcular(0.1 + 0.2, [_l(0.3, '2026-12-20')]);
    expect(p.saldoHoje, 0.3);
    expect(p.fimDoMes, 0);
    expect(p.fimDoMes.isNegative, isFalse);
  });

  test('PREV-08 entradas e saídas previstas: o que já aconteceu no mês mais o que falta', () {
    final p = _calcular(1000, [
      _l(4200, '2026-12-05', pago: true, receita: true),
      _l(600, '2026-12-22', receita: true),
      _l(1200, '2026-12-08', pago: true),
      _l(99.90, '2026-12-28', pago: true), // paga antes do vencimento
      _l(142.80, '2026-12-10'), // atrasada
      _l(300, '2026-11-05'), // atrasada de outro mês
      _l(320, '2027-01-18', pago: true), // parcela adiantada: gasto de janeiro
      _l(320, '2027-02-18'),
    ]);
    expect(p.entradasPrevistas, 4800);
    expect(p.saidasPrevistas, 1742.70);
    expect(p.aReceber, 600);
    expect(p.aPagar, 442.80);
  });

  testWidgets('PREV-07 card em todos os dias do mês, com fonte de 200%, sem estourar', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    for (final escala in [1.0, 2.0]) {
      for (var dia = 1; dia <= 31; dia++) {
        final hoje = DateTime(2026, 12, dia);
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(escala), disableAnimations: true),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SaldoCard(
                  previsao: Previsao.calcular(
                      saldoHoje: 100, lancamentos: [_l(150, '2026-12-31')], hoje: hoje),
                  hoje: hoje,
                ),
              ),
            ),
          ),
        ));
        expect(t.takeException(), isNull, reason: 'dia $dia, fonte $escala');
        expect(find.text('Hoje'), findsNWidgets(2), reason: 'a aba e o gráfico');
      }
    }
    expect(find.text('Você tem'), findsOneWidget);
    await t.tap(find.text('Fim do mês'));
    await t.pump();
    expect(find.text('−R\$ 50,00'), findsOneWidget);
    expect(find.text('Deve terminar com'), findsOneWidget);
    expect(find.text('Saídas previstas'), findsOneWidget);
    expect(find.text('A pagar'), findsNothing);
  });
}
