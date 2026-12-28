// Relatórios (B4) nas telas reais do app, contra a API real (banco de teste).
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/relatorios_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/app_routes.dart';
import 'package:FinUp/core/app_theme.dart';
import 'package:FinUp/core/formatters.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/core/theme_controller.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/screens/relatorios_screen.dart';
import 'package:FinUp/services/api_client.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/services/relatorio.dart';
import 'package:FinUp/widgets/grafico_meses.dart';
import '../02-funcionais/app/suporte.dart';

/// O app acha que é 15 de fevereiro de 2026: o 1º trimestre está pela metade.
final _hoje = DateTime(2026, 2, 15, 14);

Future<void> _novo(double valor, int ano, int mes, int dia, String categoria,
        {bool receita = false, bool pago = true}) =>
    LancamentoService.adicionar(LancamentoModel(
      id: '', titulo: categoria, valor: valor, data: DateTime(ano, mes, dia), pago: pago, categoria: categoria,
      tipo: receita ? TipoLancamento.receita : TipoLancamento.despesa,
    ));

Future<void> _exemplo() async {
  await _novo(3000, 2025, 10, 5, 'Salário', receita: true);
  await _novo(3000, 2025, 11, 5, 'Salário', receita: true);
  await _novo(3000, 2025, 12, 5, 'Salário', receita: true);
  await _novo(3200, 2026, 1, 5, 'Salário', receita: true);
  await _novo(3200, 2026, 2, 5, 'Salário', receita: true);
  await _novo(400, 2025, 10, 10, 'Alimentação');
  await _novo(600, 2025, 11, 10, 'Alimentação');
  await _novo(5000, 2025, 12, 10, 'Compras');
  await _novo(700, 2026, 1, 10, 'Alimentação');
  await _novo(500.10, 2026, 2, 10, 'Alimentação');
  await _novo(120, 2026, 2, 28, 'Moradia', pago: false);
  await _novo(999, 2026, 3, 10, 'Moradia', pago: false);
  await _novo(80, 2025, 11, 20, 'Lazer');
}

Future<void> _capturar(WidgetTester t, String nome) async {
  await assentar(t, 1200);
  await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/$nome.png'));
}

/// Volta ao topo da lista, para os filtros existirem de novo.
Future<void> _topo(WidgetTester t) async {
  t.state<ScrollableState>(find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first)
      .position.jumpTo(0);
  await assentar(t, 400);
}

Future<void> _abrir(WidgetTester t, {double fonte = 1, Size tela = const Size(412, 915)}) async {
  await t.binding.setSurfaceSize(tela);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(comTela(ValueListenableBuilder(
    valueListenable: ThemeController.mode,
    builder: (_, modo, __) => MaterialApp(
      theme: AppTheme.light, darkTheme: AppTheme.dark, themeMode: modo, debugShowCheckedModeBanner: false,
      routes: AppRoutes.routes,
      builder: (ctx, f) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(fonte)), child: f!),
      home: const RelatoriosScreen(),
    ),
  )));
  await assentar(t, 900);
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  var n = 0;
  setUpAll(prepararAmbiente);
  setUp(() async {
    Relogio.agora = () => _hoje;
    await AuthService.register(
        nome: 'Bia', email: 'relat${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    Relogio.agora = DateTime.now;
    ThemeController.mode.value = ThemeMode.light;
    await AuthService.logout();
  });

  testWidgets('UI-REL-01 trimestre pela metade compara com o mesmo trecho do anterior; categoria mostra a evolução', (t) async {
    await _exemplo();
    await _abrir(t);
    expect(find.text('Fevereiro de 2026'), findsWidgets);
    expect(find.text('Comparado com janeiro de 2026'), findsOneWidget);
    expect(find.text('Inclui R\$ 120,00 a pagar.'), findsOneWidget);

    await tocar(t, find.text('Trimestre'));
    await esperar(t, find.text('Comparado com outubro a novembro de 2025'));
    expect(find.text('Janeiro a março de 2026'), findsOneWidget);
    expect(find.text('até fevereiro'), findsOneWidget);
    expect(find.text('R\$ 6.400,00'), findsOneWidget);
    expect(find.text('R\$ 1.320,10'), findsOneWidget, reason: 'sem a parcela de março');
    expect(find.text('R\$ 5.079,90'), findsOneWidget);
    expect(find.text('R\$ 400,00 a mais (+7%)'), findsOneWidget);
    expect(find.text('R\$ 240,10 a mais (+22%)'), findsOneWidget);
    expect(find.text('Fevereiro ainda não terminou, então a comparação pode mudar.'), findsOneWidget);
    await _capturar(t, 'UI-REL-01a-trimestre');

    // Alimentação: 1.200,10 agora, 1.000,00 antes. Lazer só existia antes; Moradia, só agora.
    await t.ensureVisible(find.text('Lazer'));
    expect(find.text('R\$ 200,10 a mais (+20%)'), findsOneWidget);
    expect(find.text('Nada no período anterior'), findsOneWidget);
    expect(find.text('R\$ 80,00 a menos (−100%)'), findsOneWidget);
    expect(find.text('Compras'), findsNothing, reason: 'dezembro fica fora dos dois trechos');
    await _capturar(t, 'UI-REL-01b-categorias');
    await tocar(t, find.text('Alimentação'));
    await esperar(t, find.text('Média por mês'));
    await assentar(t, 900);
    expect(find.text('R\$ 600,05'), findsOneWidget);
    expect(find.text('Alimentação: R\$ 500,10'), findsOneWidget, reason: 'começa no mês mais novo');
    final g = find.descendant(of: find.byType(BottomSheet), matching: find.byType(GraficoMeses));
    final area = t.getRect(find.descendant(of: g, matching: find.byType(CustomPaint)).last);
    await t.tapAt(Offset(area.right - (area.width - 40) / 6 * 1.5, area.center.dy));
    await assentar(t, 300);
    expect(find.text('Alimentação: R\$ 700,00'), findsOneWidget, reason: 'tocar escolhe o mês');
    await _capturar(t, 'UI-REL-01c-evolucao');
    Navigator.pop(t.element(find.text('Média por mês')));
    await assentar(t, 600);

    await tocar(t, find.text('Receitas'));
    await assentar(t, 400);
    expect(find.text('Salário'), findsOneWidget);
    expect(find.text('Alimentação'), findsNothing);
    await tocar(t, find.text('Mês a mês'));
    await esperar(t, find.text('Faltou'));
    expect(find.text('R\$ 2.000,00'), findsOneWidget, reason: 'dezembro: 3.000 − 5.000');
    await _capturar(t, 'UI-REL-01d-mes-a-mes');
  });

  testWidgets('UI-REL-02 semestre, ano, setas e datas livres; os totais são os do extrato', (t) async {
    await _exemplo();
    await _abrir(t);
    Future<void> confere(DateTime de, DateTime ate) async {
      final r = await ApiClient.get('/lancamentos?limit=0&from=${LancamentoService.dia(de)}&to=${LancamentoService.dia(ate)}');
      for (final campo in ['receitas', 'despesas']) {
        expect(find.text(Fmt.brl((r[campo] as num).toDouble())), findsWidgets, reason: '$campo $de $ate');
      }
    }

    await tocar(t, find.text('Ano'));
    await esperar(t, find.text('Sem lançamentos em janeiro a fevereiro de 2025 para comparar.'));
    expect(find.textContaining('a mais'), findsNothing);
    await confere(DateTime(2026), DateTime(2026, 2, 28));
    await tocar(t, find.byTooltip('Próximo período'));
    expect(find.text('2026'), findsOneWidget, reason: 'não passa do período atual');
    await tocar(t, find.byTooltip('Período anterior'));
    await esperar(t, find.text('Sem lançamentos em 2024 para comparar.'));
    await confere(DateTime(2025), DateTime(2025, 12, 31));
    await _capturar(t, 'UI-REL-02-ano');

    await _topo(t);
    await tocar(t, find.text('Semestre'));
    await esperar(t, find.text('Julho a dezembro de 2025'));
    await assentar(t, 600);
    await confere(DateTime(2025, 7), DateTime(2025, 12, 31));
    await tocar(t, find.byTooltip('Próximo período'));
    await esperar(t, find.text('Sem lançamentos em julho a agosto de 2025 para comparar.'));

    await _topo(t);
    await tocar(t, find.text('Período'));
    await esperar(t, find.text('De'));
    expect(find.text('15/02/2026'), findsOneWidget, reason: 'até hoje');
    await tocar(t, find.text('De'));
    await assentar(t, 600);
    // O calendário monta também os meses vizinhos: só vale o dia que está à vista.
    await t.tap(find.text('10').hitTestable());
    await assentar(t, 600);
    await tocar(t, find.text('OK'));
    await esperar(t, find.text('10/01/2026'));
    await esperar(t, find.text('Comparado com 04/12/2025 a 09/01/2026'));
    await confere(DateTime(2026, 1, 10), DateTime(2026, 2, 15));
    await _capturar(t, 'UI-REL-02-livre');
  });

  testWidgets('UI-REL-03 vazio, e muda sozinho com um lançamento novo', (t) async {
    await _abrir(t);
    await esperar(t, find.text('Nenhum lançamento neste período.'));
    expect(find.byType(GraficoMeses), findsNothing);
    await _novo(50, 2026, 2, 3, 'Lazer');
    await esperar(t, find.text('Por categoria'));
    expect(find.text('R\$ 50,00'), findsWidgets);
    final r = await Relatorio.buscar(PeriodoRelatorio.de(TipoPeriodo.mes, Relogio.hoje));
    expect([r.sobrou, r.temAnterior, r.meses.length], [-50, false, 6]);
    expect(find.text('Faltou'), findsOneWidget);
  });

  testWidgets('UI-REL-04 abre pelo Histórico e pela Início', (t) async {
    await _exemplo();
    await telaDeCelular(t);
    await t.pumpWidget(comTela(const FinanceiroApp(logado: true)));
    await esperar(t, find.text('Comparar períodos'));
    await _capturar(t, 'UI-REL-04-inicio');
    await tocar(t, find.text('Comparar períodos'));
    await esperar(t, find.text('Comparado com janeiro de 2026'));
    Navigator.pop(t.element(find.byType(RelatoriosScreen)));
    await assentar(t, 900);
    await tocar(t, find.text('Histórico'));
    await esperar(t, find.byTooltip('Relatórios'));
    await assentar(t, 600);
    await tocar(t, find.byTooltip('Relatórios'));
    await esperar(t, find.text('Comparado com janeiro de 2026'));
  });

  testWidgets('UI-REL-05 fonte grande em tela estreita, no tema escuro, sem estourar', (t) async {
    await _exemplo();
    await _novo(1234567.89, 2025, 9, 10, 'Impostos');
    ThemeController.mode.value = ThemeMode.dark;
    await _abrir(t, fonte: 2, tela: const Size(320, 640));
    await tocar(t, find.text('Ano'));
    await assentar(t, 600);
    await tocar(t, find.byTooltip('Período anterior'));
    await esperar(t, find.text('2025'));
    await _capturar(t, 'UI-REL-05a-fonte-grande');
    await t.ensureVisible(find.byType(GraficoMeses));
    await _capturar(t, 'UI-REL-05b-fonte-grande');
    await t.ensureVisible(find.text('Impostos'));
    await _capturar(t, 'UI-REL-05c-fonte-grande');
    await tocar(t, find.text('Impostos'));
    await _capturar(t, 'UI-REL-05d-fonte-grande');
    Navigator.pop(t.element(find.text('Média por mês')));
    await assentar(t, 600);
    await _topo(t);
    await tocar(t, find.text('Período'));
    await _capturar(t, 'UI-REL-05e-fonte-grande');
    expect(t.getSize(find.text('31/12/2025')).height, lessThan(60), reason: 'a data cabe numa linha');
    expect(t.takeException(), isNull);
  });

  testWidgets('UI-REL-06 tema escuro', (t) async {
    await _exemplo();
    ThemeController.mode.value = ThemeMode.dark;
    await _abrir(t);
    await tocar(t, find.text('Trimestre'));
    await esperar(t, find.text('Comparado com outubro a novembro de 2025'));
    await _capturar(t, 'UI-REL-06-escuro');
  });
}
