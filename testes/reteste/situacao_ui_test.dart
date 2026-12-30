// Pago ou em aberto (B3) nas telas reais do app, contra a API real (banco de teste).
// O relógio do app fica no dia 15 do mês atual, para haver sempre dias antes e depois.
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/situacao_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/api_client.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/widgets/saldo_card.dart';
import '../02-funcionais/app/suporte.dart';

final _agora = DateTime.now();
DateTime _dia(int dia, [int meses = 0]) => DateTime(_agora.year, _agora.month + meses, dia);

LancamentoModel _l(String titulo, double valor, DateTime data,
        {bool pago = false, TipoLancamento tipo = TipoLancamento.despesa}) =>
    LancamentoModel(
      id: '', titulo: titulo, valor: valor, data: data, tipo: tipo, pago: pago,
      categoria: tipo == TipoLancamento.receita ? 'Outros' : 'Moradia',
    );

Future<void> _capturar(WidgetTester t, String nome) async {
  await assentar(t, 400);
  await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/$nome.png'));
}

Future<void> _abrirApp(WidgetTester t) async {
  await telaDeCelular(t);
  await t.pumpWidget(comTela(const FinanceiroApp(logado: true)));
  await assentar(t, 1500);
}

Future<void> _aba(WidgetTester t, String nome) async {
  await t.tap(find.text(nome).last, warnIfMissed: false);
  await assentar(t, 1200);
}

Finder _noCard(String texto) =>
    find.descendant(of: find.byType(SaldoCard), matching: find.text(texto));

Future<List<Map>> _noServidor([String filtro = '']) async =>
    ((await ApiClient.get('/lancamentos?$filtro') as Map)['itens'] as List).cast<Map>();

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  var n = 0;
  setUpAll(prepararAmbiente);
  setUp(() async {
    Relogio.agora = () => _dia(15).add(const Duration(hours: 14));
    await AuthService.register(
        nome: 'Bia', email: 'sit${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    Relogio.agora = DateTime.now;
    await AuthService.logout();
  });

  testWidgets('UI-SIT-01 formulário: hoje já vem como paga; desligar salva em aberto, e a Início mostra', (t) async {
    await _abrirApp(t);
    expect(find.text('Em aberto'), findsNothing);
    await tocar(t, find.text('Despesa'));
    await esperar(t, find.text('Salvar despesa'));
    expect(find.text('Data'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '80');
    await digitar(t, campo('Descrição'), 'Luz');
    await tocar(t, find.text('Moradia'));
    await tocar(t, find.text('Já foi paga'));
    expect(find.text('Vencimento'), findsOneWidget);
    await _capturar(t, 'UI-SIT-01a-formulario');
    await tocar(t, find.text('Salvar despesa'));
    await esperar(t, find.text('Em aberto'));
    await assentar(t, 1200);
    expect(find.text('Vence hoje'), findsOneWidget);
    expect(_noCard('R\$ 80,00'), findsOneWidget, reason: 'A pagar, no card');
    expect((await _noServidor()).single['pago'], 0);
  });

  testWidgets('UI-SIT-02 Início: atrasado de outro mês aparece primeiro; um toque marca como paga; Desfazer volta', (t) async {
    await LancamentoService.adicionar(_l('Internet', 100, _dia(20)));
    await LancamentoService.adicionar(_l('Aluguel antigo', 900, _dia(5, -1)));
    await LancamentoService.adicionar(_l('Reembolso', 50, _dia(20), tipo: TipoLancamento.receita));
    await LancamentoService.adicionar(_l('Mercado', 30, _dia(10), pago: true));
    await LancamentoService.adicionar(_l('IPTU', 70, _dia(5, 1)));
    await LancamentoService.carregar(force: true);
    expect(LancamentoService.emAberto.map((l) => l.titulo).first, 'Aluguel antigo');
    expect(LancamentoService.emAberto, hasLength(3), reason: 'nem o pago nem o do mês que vem');

    await _abrirApp(t);
    expect(_noCard('R\$ 1.000,00'), findsOneWidget, reason: 'A pagar: 900 atrasados + 100');
    expect(_noCard('R\$ 50,00'), findsOneWidget, reason: 'A receber');
    expect(find.text('Atrasada'), findsOneWidget);
    expect(find.text('A receber'), findsNWidgets(2), reason: 'no card e na lista');
    await t.ensureVisible(find.text('Recebi'));
    await _capturar(t, 'UI-SIT-02a-inicio');

    await tocar(t, find.text('Paguei').first);
    await esperar(t, find.text('Marcada como paga'));
    await assentar(t, 800);
    expect(find.text('Aluguel antigo'), findsNothing);
    expect((await _noServidor('situacao=aberto')).map((l) => l['description']), isNot(contains('Aluguel antigo')));
    await tocar(t, find.text('Desfazer'));
    await esperar(t, find.text('Aluguel antigo'));
    expect((await _noServidor('situacao=aberto')).map((l) => l['description']), contains('Aluguel antigo'));

    await tocar(t, find.text('Recebi'));
    await esperar(t, find.text('Marcada como recebida'));
    await assentar(t, 800);
    expect(_noCard('R\$ 20,00'), findsOneWidget, reason: 'saldo de hoje: recebeu 50, pagou 30');
  });

  testWidgets('UI-SIT-03 parcelada: a 1ª sai paga e as próximas em aberto; Despesas marca pela lista e pelo menu', (t) async {
    await LancamentoService.adicionar(_l('Sofá', 300, _dia(15), pago: true), parcelas: 3);
    expect(LancamentoService.getAll().map((l) => l.pago), [false, false, true]);
    await LancamentoService.adicionar(_l('Gás', 120, _dia(10)));
    await _abrirApp(t);
    await _aba(t, 'Despesas');
    expect(find.text('Inclui R\$ 120,00 a pagar'), findsWidgets);
    expect(find.text('2 lançamentos'), findsOneWidget);
    await _capturar(t, 'UI-SIT-03a-despesas');

    await tocar(t, find.text('Paguei').last);
    await esperar(t, find.text('Marcada como paga'));
    await assentar(t, 800);
    expect(find.text('Gás'), findsWidgets, reason: 'continua na lista');
    expect(find.text('Paguei').hitTestable(), findsNothing);
    expect(find.text('R\$ 220,00'), findsWidgets, reason: 'o total não muda');

    await tocar(t, find.text('Gás').last);
    await esperar(t, find.text('Voltar para em aberto'));
    await _capturar(t, 'UI-SIT-03b-menu');
    await tocar(t, find.text('Voltar para em aberto'));
    await esperar(t, find.text('Atrasada'));
  });

  testWidgets('UI-SIT-04 editar mantém a situação; Histórico "Tudo" soma o que está em aberto no período', (t) async {
    await LancamentoService.adicionar(_l('Água', 60, _dia(10)));
    await LancamentoService.adicionar(_l('Condomínio', 400, _dia(5, -2)));
    await _abrirApp(t);
    await _aba(t, 'Histórico');
    expect(find.text('Inclui R\$ 60,00 a pagar').hitTestable(), findsOneWidget);
    await tocar(t, find.text('Tudo'));
    await esperar(t, find.text('Inclui R\$ 460,00 a pagar'));
    await _capturar(t, 'UI-SIT-04a-historico');

    await tocar(t, find.text('Água').last);
    await esperar(t, find.text('Editar lançamento'));
    await tocar(t, find.text('Editar lançamento'));
    await esperar(t, find.text('Editar despesa'));
    expect(find.text('Vencimento'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '65');
    await tocar(t, find.text('Salvar alterações'));
    await esperar(t, find.text('Inclui R\$ 465,00 a pagar'));
    expect((await _noServidor('situacao=aberto')).map((l) => l['amount']).toSet(), {65, 400});
  });
}
