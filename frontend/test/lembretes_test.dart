import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/lembrete_service.dart';

LancamentoModel conta(String titulo, double valor, DateTime data,
        {bool pago = false, TipoLancamento tipo = TipoLancamento.despesa}) =>
    LancamentoModel(id: titulo, titulo: titulo, valor: valor, data: data, tipo: tipo, pago: pago);

List<Lembrete> planejar(List<LancamentoModel> contas,
        {int antecedencia = 1, int hora = 9, DateTime? agora}) =>
    LembreteService.planejar(contas,
        antecedencia: antecedencia, hora: hora, agora: agora ?? DateTime(2027, 3, 10, 14));

void main() {
  test('LEM-01 avisa antes e no dia, no horário escolhido', () {
    final a = planejar([conta('Luz', 80, DateTime(2027, 3, 20))], antecedencia: 3, hora: 18);
    expect(a.map((l) => l.quando), [DateTime(2027, 3, 17, 18), DateTime(2027, 3, 20, 18)]);
    expect(a.map((l) => l.titulo), ['Conta vence em 3 dias, 20/03', 'Conta vence hoje, 20/03']);
    expect(a.first.texto, 'Luz · R\$ 80,00');
    // O antecipado some quando chega o do dia; o do dia fica até a pessoa ver.
    expect(a.map((l) => l.validade), [const Duration(days: 3), null]);
  });

  test('LEM-02 "só no dia" gera um aviso só', () {
    final a = planejar([conta('Luz', 80, DateTime(2027, 3, 20))], antecedencia: 0);
    expect(a.single.quando, DateTime(2027, 3, 20, 9));
  });

  test('LEM-03 pagas, receitas e vencidas não avisam', () {
    expect(
      planejar([
        conta('Paga', 10, DateTime(2027, 3, 20), pago: true),
        conta('Salário', 10, DateTime(2027, 3, 20), tipo: TipoLancamento.receita),
        conta('Atrasada', 10, DateTime(2027, 3, 1)),
        conta('Hoje, depois do horário', 10, DateTime(2027, 3, 10)),
      ]),
      isEmpty,
    );
  });

  test('LEM-04 vence amanhã e o horário de hoje já passou: fica só o do dia', () {
    final a = planejar([conta('Luz', 80, DateTime(2027, 3, 11))]);
    expect(a.single.quando, DateTime(2027, 3, 11, 9));
    expect(a.single.titulo, 'Conta vence hoje, 11/03');
  });

  test('LEM-05 contas do mesmo dia viram um aviso só, com o total', () {
    final dia = DateTime(2027, 3, 20);
    final duas = [conta('Luz', 80.10, dia), conta('Aluguel', 1200, dia)];
    expect(planejar(duas, antecedencia: 0).single.texto, 'Aluguel e Luz · R\$ 1.280,10 no total');
    final a = planejar([...duas, conta('Água', 50, dia), conta('Gás', 30, dia)]);
    expect(a, hasLength(2));
    expect(a.first.titulo, '4 contas vencem amanhã, 20/03');
    expect(a.first.texto, 'Aluguel, Luz e mais 2 · R\$ 1.360,10 no total');
  });

  test('LEM-06 no máximo 60 avisos, os mais próximos, sem ids repetidos', () {
    final a = planejar([for (var i = 48; i >= 1; i--) conta('P$i', 10, DateTime(2027, 3 + i, 20))]);
    expect(a, hasLength(LembreteService.maximo));
    expect(a.first.quando, DateTime(2027, 4, 19, 9));
    expect(a.map((l) => l.id).toSet(), hasLength(a.length));
    expect(a.every((l) => l.id < 1 << 31), isTrue);
  });

  test('LEM-07 dia 1º: o aviso antecipado cai no mês anterior', () {
    final a = planejar([conta('Luz', 80, DateTime(2027, 4, 1))], antecedencia: 3);
    expect(a.first.quando, DateTime(2027, 3, 29, 9));
  });
}
