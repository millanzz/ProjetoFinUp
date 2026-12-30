// Saldo de hoje e previsto (B1) nas telas reais do app, contra a API real (banco de teste).
// O relógio do app fica no dia 15 do mês atual, para haver sempre dias antes e depois.
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/previsao_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/formatters.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/core/theme_controller.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/api_client.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/widgets/saldo_card.dart';
import '../02-funcionais/app/suporte.dart';

final _agora = DateTime.now();
DateTime _dia(int dia, [int meses = 0]) => DateTime(_agora.year, _agora.month + meses, dia);

Future<LancamentoModel> _novo(String titulo, double valor, DateTime data,
        {bool pago = false, bool receita = false, int? parcelas}) =>
    LancamentoService.adicionar(
      LancamentoModel(
        id: '', titulo: titulo, valor: valor, data: data, pago: pago,
        tipo: receita ? TipoLancamento.receita : TipoLancamento.despesa,
        categoria: receita ? 'Outros' : 'Moradia',
      ),
      parcelas: parcelas,
    );

Future<void> _capturar(WidgetTester t, String nome) async {
  await assentar(t, 1200);
  await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/$nome.png'));
}

Future<void> _abrirApp(WidgetTester t) async {
  await telaDeCelular(t);
  await t.pumpWidget(comTela(const FinanceiroApp(logado: true)));
  await assentar(t, 1500);
}

Finder _noCard(String texto) =>
    find.descendant(of: find.byType(SaldoCard), matching: find.text(texto));

/// O saldo de hoje do aparelho tem de ser o que a API soma.
Future<void> _confereComServidor() async {
  final r = await ApiClient.get('/lancamentos?limit=0&situacao=pago') as Map;
  expect(LancamentoService.saldoHoje, closeTo((r['saldo'] as num).toDouble(), 0.001));
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  var n = 0;
  setUpAll(prepararAmbiente);
  setUp(() async {
    Relogio.agora = () => _dia(15).add(const Duration(hours: 14));
    await AuthService.register(
        nome: 'Bia', email: 'prev${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    Relogio.agora = DateTime.now;
    ThemeController.mode.value = ThemeMode.light;
    await AuthService.logout();
  });

  testWidgets('UI-PREV-01 hoje soma os meses anteriores; Fim do mês inclui o que falta; Paguei muda na hora', (t) async {
    await _novo('Salário', 1000, _dia(5, -1), pago: true, receita: true);
    await _novo('Mercado', 200, _dia(10), pago: true);
    await _novo('Aluguel antigo', 300, _dia(8, -1));
    await _novo('Freela', 500, _dia(20), receita: true);
    await _confereComServidor();
    await LancamentoService.carregar(force: true);
    await _confereComServidor();

    await _abrirApp(t);
    expect(find.text('Você tem'), findsOneWidget);
    expect(find.text('R\$ 800,00'), findsOneWidget);
    expect(find.text('Próximos meses'), findsNothing, reason: 'nada lançado para depois');
    expect(_noCard('A receber'), findsOneWidget);
    expect(_noCard('R\$ 300,00'), findsOneWidget, reason: 'A pagar: só o que falta');
    await _capturar(t, 'UI-PREV-01a-hoje');

    await tocar(t, find.text('Fim do mês'));
    await assentar(t, 900);
    expect(find.text('Deve sobrar'), findsOneWidget);
    expect(find.text('R\$ 1.000,00'), findsOneWidget);
    expect(_noCard('A receber'), findsNothing);
    expect(_noCard('Entradas previstas'), findsOneWidget);
    expect(_noCard('Saídas previstas'), findsOneWidget);
    expect(_noCard('R\$ 500,00'), findsNWidgets(2), reason: 'entram 500; saem 200 já pagos + 300');
    await _capturar(t, 'UI-PREV-01b-fim-do-mes');

    // De um mês anterior: fica fora da janela do aparelho depois de pago.
    await tocar(t, find.text('Paguei').first);
    await esperar(t, find.text('Marcada como paga'));
    await assentar(t, 1200);
    expect(find.text('R\$ 1.000,00'), findsOneWidget, reason: 'o previsto não muda');
    expect(LancamentoService.saldoHoje, 500);
    await _confereComServidor();
    await tocar(t, find.text('Desfazer'));
    await esperar(t, find.text('Aluguel antigo'));
    expect(LancamentoService.saldoHoje, 800);
    await _confereComServidor();

    await tocar(t, find.text('Recebi'));
    await esperar(t, find.text('Marcada como recebida'));
    await _confereComServidor();
    await tocar(t, find.text('Hoje').first);
    await assentar(t, 900);
    expect(find.text('R\$ 1.300,00'), findsOneWidget);
  });

  testWidgets('UI-PREV-02 editar e excluir, no mês e antes dele, mantêm o saldo igual ao do servidor', (t) async {
    final antigo = await _novo('Bônus', 700, _dia(3, -2), pago: true, receita: true);
    final atual = await _novo('Mercado', 90.35, _dia(9), pago: true);
    LancamentoModel mudar(LancamentoModel l, double valor, DateTime data) => LancamentoModel(
        id: l.id, titulo: l.titulo, valor: valor, data: data, tipo: l.tipo, categoria: l.categoria, pago: l.pago);
    expect(LancamentoService.saldoHoje, 609.65);
    await LancamentoService.editar(mudar(antigo, 750, _dia(3, -2)));
    expect(LancamentoService.saldoHoje, 659.65);
    await _confereComServidor();
    await LancamentoService.editar(mudar(antigo, 750, _dia(4)));
    await _confereComServidor();
    await LancamentoService.editar(mudar(atual, 90.35, _dia(9, -1)));
    expect(LancamentoService.saldoHoje, 659.65);
    await _confereComServidor();
    await LancamentoService.remover(mudar(atual, 90.35, _dia(9, -1)));
    expect(LancamentoService.saldoHoje, 750);
    await _confereComServidor();
  });

  testWidgets('UI-PREV-03 próximos meses: o que sobra passa adiante, e o toque mostra a conta', (t) async {
    await _novo('Salário', 1000, _dia(5), pago: true, receita: true);
    await _novo('Sofá', 900, _dia(18), parcelas: 3);
    await _novo('IPTU', 500, _dia(10, 1));
    await _abrirApp(t);
    // Este mês: 1000 − 300. Depois: −800 (sofá e IPTU) e −300 (sofá).
    final meses = [for (var i = 1; i <= 3; i++) Fmt.nomeMes(_dia(1, i))];
    await t.ensureVisible(find.textContaining('Conta só o que'));
    await _capturar(t, 'UI-PREV-03a-proximos-meses');
    expect(find.text('−R\$ 100,00'), findsOneWidget);
    expect(find.text('−R\$ 400,00'), findsNWidgets(2), reason: 'o 2º mês e o 3º, sem nada lançado');
    expect(find.text('Nada lançado'), findsOneWidget);

    await tocar(t, find.text(meses.first));
    await esperar(t, find.text('Deve terminar com'));
    expect(find.text('Começa com'), findsOneWidget);
    expect(find.text('− R\$ 800,00'), findsNWidgets(2), reason: 'na lista e no detalhe');
    expect(find.text('IPTU'), findsOneWidget);
    await _capturar(t, 'UI-PREV-03b-detalhe');
    await t.tapAt(const Offset(200, 40));
    await assentar(t, 600);
    ThemeController.mode.value = ThemeMode.dark;
    await _capturar(t, 'UI-PREV-03c-escuro');
  });
}
