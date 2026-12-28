import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/services/relatorio.dart';
import 'package:FinUp/widgets/grafico_meses.dart';

String d(DateTime x) => x.toIso8601String().substring(0, 10);
String faixa(PeriodoRelatorio p) => '${d(p.de)} ${d(p.ate)}';
String antes(PeriodoRelatorio p) => '${d(p.anterior.de)} ${d(p.anterior.ate)}';
PeriodoRelatorio livre(int a, int m, int dia, int a2, int m2, int dia2) =>
    PeriodoRelatorio.livre(DateTime(a, m, dia), DateTime(a2, m2, dia2));

void main() {
  setUp(() => Relogio.agora = () => DateTime(2027, 2, 10, 14));
  tearDown(() => Relogio.agora = DateTime.now);

  test('RELAT-01 períodos do calendário param no fim do mês atual', () {
    PeriodoRelatorio p(TipoPeriodo t, [DateTime? dia]) => PeriodoRelatorio.de(t, dia ?? Relogio.hoje);
    expect(faixa(p(TipoPeriodo.mes)), '2027-02-01 2027-02-28');
    expect(faixa(p(TipoPeriodo.trimestre)), '2027-01-01 2027-02-28');
    expect(faixa(p(TipoPeriodo.semestre)), '2027-01-01 2027-02-28');
    expect(faixa(p(TipoPeriodo.ano)), '2027-01-01 2027-02-28');
    expect(faixa(p(TipoPeriodo.trimestre, DateTime(2026, 12, 31))), '2026-10-01 2026-12-31');
    expect(faixa(p(TipoPeriodo.semestre, DateTime(2026, 6, 30))), '2026-01-01 2026-06-30');
    expect(faixa(p(TipoPeriodo.ano, DateTime(2024, 5, 5))), '2024-01-01 2024-12-31');
    expect([p(TipoPeriodo.ano).rotulo, p(TipoPeriodo.trimestre).rotulo, p(TipoPeriodo.mes).rotulo],
        ['2027', 'janeiro a março de 2027', 'fevereiro de 2027']);
  });

  test('RELAT-02 compara com o mesmo trecho do período anterior', () {
    PeriodoRelatorio p(TipoPeriodo t, [DateTime? dia]) => PeriodoRelatorio.de(t, dia ?? Relogio.hoje);
    expect(antes(p(TipoPeriodo.mes)), '2027-01-01 2027-01-31');
    expect(antes(p(TipoPeriodo.trimestre)), '2026-10-01 2026-11-30');
    expect(antes(p(TipoPeriodo.semestre)), '2026-07-01 2026-08-31');
    expect(antes(p(TipoPeriodo.ano)), '2026-01-01 2026-02-28');
    expect(p(TipoPeriodo.ano).rotuloAnterior, 'janeiro a fevereiro de 2026');
    expect(antes(p(TipoPeriodo.ano, DateTime(2026, 3))), '2025-01-01 2025-12-31');
    expect(p(TipoPeriodo.ano, DateTime(2026, 3)).rotuloAnterior, '2025');
    expect(antes(p(TipoPeriodo.trimestre, DateTime(2026, 2))), '2025-10-01 2025-12-31');
  });

  test('RELAT-03 datas livres: mesmos dias do mês anterior ou os dias logo antes', () {
    expect(antes(livre(2027, 2, 1, 2027, 2, 10)), '2027-01-01 2027-01-10');
    expect(antes(livre(2027, 1, 1, 2027, 1, 30)), '2026-12-01 2026-12-30');
    expect(antes(livre(2026, 3, 1, 2026, 3, 30)), '2026-02-01 2026-02-28');
    expect(antes(livre(2026, 11, 1, 2027, 1, 31)), '2026-08-01 2026-10-31');
    expect(antes(livre(2026, 12, 10, 2027, 1, 8)), '2026-11-10 2026-12-09');
    expect(antes(livre(2026, 3, 5, 2026, 3, 5)), '2026-03-04 2026-03-04');
    expect(livre(2026, 3, 5, 2026, 3, 5).rotulo, '05/03/2026');
    expect(livre(2026, 11, 1, 2027, 1, 31).rotulo, 'novembro de 2026 a janeiro de 2027');
    expect(livre(2026, 11, 2, 2027, 1, 31).rotulo, '02/11/2026 a 31/01/2027');
  });

  test('RELAT-04 em todo dia de 2 anos, o anterior termina na véspera e tem o mesmo tamanho', () {
    for (var i = 0; i < 731; i++) {
      Relogio.agora = () => DateTime(2027, 1, 1 + i, 12);
      for (final t in TipoPeriodo.values.where((t) => t != TipoPeriodo.livre)) {
        final p = PeriodoRelatorio.de(t, Relogio.hoje);
        final passado = p.mover(-1);
        expect(passado.fim.add(const Duration(hours: 30)).day, 1, reason: '$t ${faixa(p)}');
        expect(DateTime(passado.fim.year, passado.fim.month, passado.fim.day + 1), p.de);
        expect(p.anterior.de, passado.de);
        expect((p.anterior.ate.year - p.anterior.de.year) * 12 + p.anterior.ate.month - p.anterior.de.month + 1,
            p.quantosMeses);
        expect(p.temProximo, isFalse);
        expect(passado.temProximo, isTrue);
        expect(faixa(passado.mover(1)), faixa(p));
      }
    }
  });

  test('RELAT-05 gráfico: pelo menos 6 meses, e só os do período se houver mês cortado', () {
    String g(PeriodoRelatorio p) => '${d(p.mesesDoGrafico.first)} ${p.mesesDoGrafico.length}';
    expect(g(PeriodoRelatorio.de(TipoPeriodo.mes, Relogio.hoje)), '2026-09-01 6');
    expect(g(PeriodoRelatorio.de(TipoPeriodo.ano, DateTime(2026))), '2026-01-01 12');
    expect(g(PeriodoRelatorio.de(TipoPeriodo.ano, Relogio.hoje)), '2026-09-01 6');
    expect(g(livre(2026, 12, 10, 2027, 1, 8)), '2026-12-01 2');
    final p = PeriodoRelatorio.de(TipoPeriodo.ano, Relogio.hoje);
    expect(p.mesesDoGrafico.where(p.contem).map(d), ['2027-01-01', '2027-02-01']);
    final c = livre(2026, 12, 10, 2027, 1, 8);
    expect(c.mesesDoGrafico.every(c.contem), isTrue);
    expect(c.mesesInteiros, isNull);
  });

  test('RELAT-06 eixo com valores redondos que cobrem o maior valor', () {
    expect(GraficoMeses.eixo(0), [0]);
    expect(GraficoMeses.eixo(0.01).last, greaterThanOrEqualTo(0.01));
    expect(GraficoMeses.eixo(1000), [0, 500, 1000]);
    expect(GraficoMeses.eixo(4999), [0, 2000, 4000, 6000]);
    for (var v = 0.05; v < 1e8; v *= 1.07) {
      final e = GraficoMeses.eixo(v);
      expect(e.last, greaterThanOrEqualTo(v * 0.999), reason: '$v: $e');
      expect(e.length, inInclusiveRange(3, 5), reason: '$v: $e');
      expect(e.toSet(), hasLength(e.length));
    }
    expect([800, 1500, 2000, 1250, 20000, 150000, 2000000, 2.5, 100, 0].map((v) => GraficoMeses.curto(v.toDouble())),
        ['800', '1,5 mil', '2 mil', '1,25 mil', '20 mil', '150 mil', '2 mi', '2,5', '100', '0']);
  });
}
