import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/models/cartao_model.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/cartao_service.dart';
import 'package:FinUp/services/lembrete_service.dart';

CartaoModel cartao(int fecha, int vence) =>
    CartaoModel(id: '1', nome: 'Roxo', fechamento: fecha, vencimento: vence);

LancamentoModel compra(String titulo, double valor, DateTime vence, DateTime em,
        {bool pago = false, String cartaoId = '1'}) =>
    LancamentoModel(
      id: titulo, titulo: titulo, valor: valor, data: vence, compraEm: em, pago: pago,
      tipo: TipoLancamento.despesa, cartaoId: cartaoId, cartaoNome: cartaoId == '1' ? 'Roxo' : 'Azul',
    );

void main() {
  setUp(() => Relogio.agora = () => DateTime(2027, 1, 15, 14));
  tearDown(() => Relogio.agora = DateTime.now);

  test('CARD-01 fatura da compra: os mesmos casos do servidor (CAR-01)', () {
    DateTime fatura(int f, int v, int a, int m, int d) => cartao(f, v).faturaDe(DateTime(a, m, d));
    expect(fatura(3, 10, 2027, 1, 2), DateTime(2027, 1));
    expect(fatura(3, 10, 2027, 1, 3), DateTime(2027, 2));
    expect(fatura(25, 5, 2027, 1, 24), DateTime(2027, 2));
    expect(fatura(25, 5, 2027, 1, 25), DateTime(2027, 3));
    expect(fatura(25, 5, 2027, 12, 25), DateTime(2028, 2));
    expect(fatura(31, 10, 2027, 2, 27), DateTime(2027, 3));
    expect(fatura(31, 10, 2027, 2, 28), DateTime(2027, 4));
    expect(cartao(20, 31).venceEm(DateTime(2027, 2)), DateTime(2027, 2, 28));
    expect(cartao(20, 31).venceEm(DateTime(2028, 2)), DateTime(2028, 2, 29));
    expect(cartao(31, 10).fechaEm(DateTime(2027, 3)), DateTime(2027, 2, 28));
  });

  test('CARD-02 toda compra cai entre dois fechamentos e vence depois', () {
    // Viradas de mês e de ano, com o mês curto. O teste do servidor cobre todos os dias.
    final dias = [
      for (final (m, d) in [(12, 15), (12, 30), (12, 31), (13, 1), (13, 31), (14, 28), (14, 29), (15, 1), (15, 31)])
        DateTime(2027, m, d),
    ];
    for (var f = 1; f <= 31; f++) {
      for (var v = 1; v <= 31; v++) {
        final c = cartao(f, v);
        for (final dia in dias) {
          final mes = c.faturaDe(dia);
          final ok = dia.isBefore(c.fechaEm(mes)) &&
              !dia.isBefore(c.fechaEm(DateTime(mes.year, mes.month - 1))) &&
              !c.venceEm(mes).isBefore(c.fechaEm(mes));
          if (!ok) fail('fecha $f, vence $v, compra $dia: $mes');
        }
      }
    }
  });

  test('CARD-03 juntar: uma linha por fatura em aberto, sem perder centavos', () {
    final fev = DateTime(2027, 2, 10), mar = DateTime(2027, 3, 10), em = DateTime(2027, 1, 14);
    final luz = LancamentoModel(
        id: 'luz', titulo: 'Luz', valor: 80, data: DateTime(2027, 2, 20), tipo: TipoLancamento.despesa, pago: false);
    final linhas = LancamentoModel.juntarFaturas([
      compra('c', 0.1, mar, em), luz, compra('a', 0.1, fev, em), compra('b', 0.2, fev, em),
      compra('paga', 9, fev, em, pago: true), compra('azul', 5, fev, em, cartaoId: '2'),
    ]);
    expect(linhas.where((l) => l.isFatura).map((l) => '${l.titulo} ${l.dataApi} ${l.valor} ${l.comprasDaFatura!.length}'),
        unorderedEquals(['Fatura Roxo 2027-02-10 0.3 2', 'Fatura Azul 2027-02-10 5.0 1', 'Fatura Roxo 2027-03-10 0.1 1']));
    expect(linhas.where((l) => !l.isFatura).map((l) => l.titulo), unorderedEquals(['Luz', 'paga']));
    expect(linhas.map((l) => l.data), [...linhas.map((l) => l.data)]..sort());
    expect({for (final l in linhas) l.chave}, hasLength(5));
  });

  test('CARD-04 fatura: a pagar, previsto, paga, fechada e atrasada', () {
    final c = cartao(3, 10);
    final fev = DateTime(2027, 2, 10), jan = DateTime(2027, 1, 10);
    final f = Fatura(c, DateTime(2027, 2), [
      compra('a', 10, fev, DateTime(2027, 1, 15), pago: true),
      compra('b', 20, fev, DateTime(2027, 1, 15)),
      compra('assinatura', 40, fev, DateTime(2027, 1, 20)),
    ]);
    expect([f.total, f.aPagar, f.previsto, f.paga, f.fechada, f.atrasada], [70, 20, 40, false, false, false]);
    final velha = Fatura(c, DateTime(2027, 1), [compra('x', 5, jan, DateTime(2026, 12, 20))]);
    expect([velha.fechada, velha.atrasada, velha.paga], [true, true, false]);
    expect(Fatura(c, DateTime(2027, 2), const []).paga, isFalse);
  });

  test('CARD-05 lembrete: a fatura avisa uma vez, com o total', () {
    final fev = DateTime(2027, 2, 10), em = DateTime(2027, 1, 14);
    final avisos = LembreteService.planejar(
      LancamentoModel.juntarFaturas([compra('a', 30, fev, em), compra('b', 70, fev, em)]),
      antecedencia: 0, hora: 9, agora: Relogio.agora(),
    );
    expect(avisos.single.titulo, 'Conta vence hoje, 10/02');
    expect(avisos.single.texto, 'Fatura Roxo · R\$ 100,00');
  });
}
