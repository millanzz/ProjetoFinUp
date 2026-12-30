// Busca e exportação (B6) nas telas reais do app, contra a API real (banco de teste).
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/busca_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:FinUp/core/app_routes.dart';
import 'package:FinUp/core/app_theme.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/core/theme_controller.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/screens/busca_screen.dart';
import 'package:FinUp/screens/historico_screen.dart';
import 'package:FinUp/services/api_client.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/busca.dart';
import 'package:FinUp/services/exportacao.dart';
import 'package:FinUp/services/lancamento_service.dart';
import '../02-funcionais/app/suporte.dart';

final _hoje = DateTime(2026, 12, 15, 14);

class _Saida extends SaidaArquivo {
  final enviados = <ArquivoExportado>[];
  final salvos = <ArquivoExportado>[];
  bool desistir = false, falhar = false;

  @override
  Future<void> enviar(ArquivoExportado a, Rect? origem) async {
    expect(origem, isNotNull);
    enviados.add(a);
  }

  @override
  Future<bool> salvar(ArquivoExportado a) async {
    if (falhar) throw Exception('sem espaço');
    if (!desistir) salvos.add(a);
    return !desistir;
  }
}

Future<void> _novo(String titulo, double valor, int ano, int mes, int dia, String categoria,
        {bool receita = false, bool pago = true}) =>
    LancamentoService.adicionar(LancamentoModel(
      id: '', titulo: titulo, valor: valor, data: DateTime(ano, mes, dia), pago: pago, categoria: categoria,
      tipo: receita ? TipoLancamento.receita : TipoLancamento.despesa,
    ));

Future<void> _exemplo() async {
  await _novo('Mercado da esquina', 58.3, 2026, 12, 6, 'Alimentação');
  await _novo('Supermercado', 312.4, 2026, 12, 3, 'Alimentação');
  await _novo('Supermercado', 268.75, 2026, 11, 20, 'Alimentação');
  await _novo('Venda no mercado', 40, 2026, 11, 21, 'Freelance', receita: true);
  await _novo('Mercado de janeiro', 90, 2027, 1, 6, 'Alimentação', pago: false);
  await _novo('Farmácia São João', 189.9, 2026, 12, 14, 'Saúde');
  await _novo('Luz', 138, 2026, 12, 12, 'Moradia', pago: false);
  await _novo('Salário', 5200, 2026, 12, 5, 'Salário', receita: true);
  await _novo('IPVA', 1184.3, 2025, 1, 20, 'Impostos');
}

Future<void> _capturar(WidgetTester t, String nome) async {
  await assentar(t, 1000);
  await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/$nome.png'));
}

Future<void> _abrir(WidgetTester t, Widget tela, {double fonte = 1, Size tamanho = const Size(412, 915)}) async {
  await t.binding.setSurfaceSize(tamanho);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(comTela(ValueListenableBuilder(
    valueListenable: ThemeController.mode,
    builder: (_, modo, __) => MaterialApp(
      theme: AppTheme.light, darkTheme: AppTheme.dark, themeMode: modo, debugShowCheckedModeBanner: false,
      routes: AppRoutes.routes,
      builder: (ctx, f) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(fonte)), child: f!),
      home: tela,
    ),
  )));
  await assentar(t, 900);
}

final _campo = find.descendant(of: find.byType(BuscaScreen), matching: find.byType(TextField)).first;

Future<void> _procurar(WidgetTester t, String texto, String resultado) async {
  await t.enterText(_campo, texto);
  await esperar(t, find.text(resultado));
  await assentar(t, 200);
}

/// Texto com o trecho achado marcado com [ ].
Iterable<String> _destaques(WidgetTester t) sync* {
  for (final w in t.widgetList<RichText>(find.byType(RichText))) {
    var tem = false;
    final s = StringBuffer();
    w.text.visitChildren((x) {
      if (x is TextSpan && x.text != null) {
        final m = x.style?.backgroundColor != null;
        tem = tem || m;
        s.write(m ? '[${x.text}]' : x.text);
      }
      return true;
    });
    if (tem) yield s.toString();
  }
}

/// Texto dentro da folha aberta: o Histórico, atrás, tem filtros com o mesmo nome.
Finder _naFolha(String s) => find.descendant(of: find.byType(BottomSheet), matching: find.text(s));

String _aba(ArquivoExportado a, [int n = 1]) =>
    utf8.decode(ZipDecoder().decodeBytes(a.bytes).findFile('xl/worksheets/sheet$n.xml')!.content);

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  var n = 0;
  late _Saida saida;
  setUpAll(prepararAmbiente);
  setUp(() async {
    Relogio.agora = () => _hoje;
    SaidaArquivo.atual = saida = _Saida();
    await AuthService.register(
        nome: 'Bia', email: 'busca${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    Relogio.agora = DateTime.now;
    ThemeController.mode.value = ThemeMode.light;
    await AuthService.logout();
  });

  testWidgets('UI-BUS-01 do Histórico: acha, destaca, soma por mês, abre os futuros e lembra a busca', (t) async {
    await _exemplo();
    await telaDeCelular(t);
    await t.pumpWidget(comTela(const FinanceiroApp(logado: true)));
    await esperar(t, find.text('Comparar períodos'));
    await tocar(t, find.text('Histórico'));
    await esperar(t, find.byTooltip('Buscar'));
    await _capturar(t, 'UI-BUS-01a-historico');
    await tocar(t, find.byTooltip('Buscar'));
    await esperar(t, find.text('O que você procura?'));
    expect(find.text('Buscas recentes'), findsNothing);
    await _capturar(t, 'UI-BUS-01b-inicio');

    await _procurar(t, 'MERCADO', '4 lançamentos');
    expect(find.text('Saídas R\$ 639,45 · Entradas R\$ 40,00'), findsOneWidget);
    expect(find.text('Dezembro de 2026'), findsOneWidget);
    expect(find.text('− R\$ 370,70'), findsOneWidget, reason: 'saldo de dezembro');
    expect(find.text('− R\$ 228,75'), findsOneWidget, reason: 'novembro: 40,00 − 268,75');
    expect(_destaques(t), containsAll(['[Mercado] da esquina', 'Super[mercado]', 'Venda no [mercado]']));
    expect(find.text('Ver 1 que ainda vai vencer'), findsOneWidget);
    expect(find.text('Saídas R\$ 90,00 depois deste mês'), findsOneWidget);
    await _capturar(t, 'UI-BUS-01c-resultado');

    await tocar(t, find.text('Ver 1 que ainda vai vencer'));
    await esperar(t, find.text('5 lançamentos'));
    expect(find.text('Saídas R\$ 729,45 · Entradas R\$ 40,00'), findsOneWidget);
    expect(find.text('Janeiro de 2027'), findsOneWidget);
    await _capturar(t, 'UI-BUS-01d-futuros');
    await tocar(t, find.text('Esconder 1 que ainda vai vencer'));
    await esperar(t, find.text('4 lançamentos'));

    await tocar(t, find.byTooltip('Voltar'));
    await assentar(t, 900);
    expect(find.byType(BuscaScreen), findsNothing);
    await tocar(t, find.byTooltip('Buscar'));
    await esperar(t, find.text('Buscas recentes'));
    await _capturar(t, 'UI-BUS-01e-recentes');
    await tocar(t, find.text('MERCADO'));
    await esperar(t, find.text('4 lançamentos'));
    await tocar(t, find.byTooltip('Apagar busca'));
    await esperar(t, find.byTooltip('Remover MERCADO'));
    await tocar(t, find.byTooltip('Remover MERCADO'));
    expect(find.text('Buscas recentes'), findsNothing);
  });

  testWidgets('UI-BUS-02 filtros de tipo, categoria, valor e data, sozinhos e juntos', (t) async {
    await _exemplo();
    await _abrir(t, const BuscaScreen());
    await tocar(t, find.text('Categoria'));
    await esperar(t, find.text('Escolha uma ou mais.'));
    await tocar(t, find.text('Alimentação'));
    await tocar(t, find.text('Saúde'));
    await esperar(t, find.text('Ver 4'));
    await _capturar(t, 'UI-BUS-02a-categorias');
    await tocar(t, find.text('Ver 4'));
    await assentar(t, 500);
    expect(find.text('2 categorias'), findsOneWidget);
    expect(find.text('4 lançamentos'), findsOneWidget);

    await tocar(t, find.text('Valor'));
    await esperar(t, find.text('Preencha um dos dois ou os dois.'));
    await digitar(t, campo('De (R\$)'), '100');
    await esperar(t, find.text('Ver 3'));
    await digitar(t, campo('Até (R\$)'), '189,90');
    await esperar(t, find.text('Ver 1'));
    await _capturar(t, 'UI-BUS-02b-valor');
    await tocar(t, find.text('Ver 1'));
    await assentar(t, 1300);
    expect(find.text('R\$ 100,00 a R\$ 189,90'), findsOneWidget);
    expect(find.text('Farmácia São João'), findsOneWidget);

    // Um texto que os filtros escondem: "Limpar filtros" mantém o texto.
    await _procurar(t, 'ipva', 'Nenhum lançamento encontrado');
    await _capturar(t, 'UI-BUS-02c-nada');
    await tocar(t, find.text('Limpar filtros'));
    await esperar(t, find.text('1 lançamento'));
    expect(find.text('Janeiro de 2025'), findsOneWidget);

    await t.enterText(_campo, '');
    await assentar(t, 300);
    await tocar(t, find.text('Data'));
    await tocar(t, find.text('Este mês'));
    await esperar(t, find.text('Ver 5'));
    await tocar(t, find.text('Datas'));
    await esperar(t, find.text('Escolher'));
    expect(find.text('Fechar'), findsOneWidget, reason: 'sem nenhuma data ainda não há filtro');
    await tocar(t, find.text('De'));
    await assentar(t, 600);
    await t.tap(find.text('12').hitTestable());
    await assentar(t, 500);
    await tocar(t, find.text('OK'));
    await esperar(t, find.text('Ver 2'));
    await _capturar(t, 'UI-BUS-02d-datas');
    await tocar(t, find.text('Ver 2'));
    await assentar(t, 500);
    expect(find.text('Desde 12/12/2026'), findsOneWidget);
    expect(find.text('Ver 1 que ainda vai vencer'), findsOneWidget);

    await tocar(t, find.text('Tipo'));
    await tocar(t, find.text('Receitas'));
    await assentar(t, 800);
    await tocar(t, find.text('Limpar'));
    await assentar(t, 800);
    expect(find.text('Tipo'), findsOneWidget);
    expect(find.text('2 lançamentos'), findsOneWidget);
  });

  testWidgets('UI-BUS-03 valor, "Paguei" e excluir direto do resultado; limite do que a pessoa digita', (t) async {
    await _exemplo();
    await _abrir(t, const BuscaScreen());
    await _procurar(t, '189', '1 lançamento');
    expect(find.text('Farmácia São João'), findsOneWidget);
    await _procurar(t, 'luz 138,00', '1 lançamento');
    await assentar(t, 400);
    await tocar(t, find.text('Paguei'));
    await esperar(t, find.text('Marcada como paga'));
    await assentar(t, 800);
    expect(find.text('Paguei'), findsNothing);
    expect(find.text('1 lançamento'), findsOneWidget);
    expect((await ApiClient.get('/lancamentos?q=luz') as Map)['itens'][0]['pago'], 1);

    await tocar(t, find.text('Luz'));
    await tocar(t, find.text('Excluir lançamento'));
    await tocar(t, find.text('Excluir'));
    await esperar(t, find.text('Nenhum lançamento encontrado'));
    expect(find.text('Limpar filtros'), findsNothing);

    await _procurar(t, 'x' * 300, 'Nenhum lançamento encontrado');
    expect(t.takeException(), isNull);
  });

  testWidgets('UI-BUS-04 digitar rápido fica com a última busca; sair da conta apaga as recentes', (t) async {
    await _exemplo();
    await _abrir(t, const BuscaScreen());
    for (final s in ['s', 'su', 'sup', 'far', 'farm', 'sal', 'salario']) {
      await t.enterText(_campo, s);
      await t.pump(const Duration(milliseconds: 120));
    }
    await esperar(t, find.text('Salário'));
    await assentar(t, 900);
    expect(find.text('1 lançamento'), findsOneWidget);
    expect(find.text('Supermercado'), findsNothing);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await assentar(t, 300);
    expect(BuscasRecentes.lista.value, ['salario']);
    await BuscasRecentes.guardar('Salário');
    expect(BuscasRecentes.lista.value, ['Salário'], reason: 'a mesma busca com acento não repete');
    for (var i = 0; i < 7; i++) {
      await BuscasRecentes.guardar('busca $i');
    }
    expect(BuscasRecentes.lista.value.length, 5);
    await t.pumpWidget(const SizedBox());
    await AuthService.logout();
    expect(BuscasRecentes.lista.value, isEmpty);
    expect((await SharedPreferences.getInstance()).getStringList('buscas_recentes'), isNull);
  });

  testWidgets('UI-EXP-01 exportar um período: prévia, planilha e PDF, enviar e salvar', (t) async {
    await _exemplo();
    await _abrir(t, const HistoricoScreen());
    await tocar(t, find.byTooltip('Exportar'));
    await esperar(t, find.text('Exportar 5 lançamentos'));
    expect(find.text('Dezembro de 2026, até o fim deste mês.'), findsOneWidget);
    await _capturar(t, 'UI-EXP-01a-planilha');
    await tocar(t, _naFolha('3 meses'));
    await esperar(t, find.text('Exportar 7 lançamentos'));
    expect(find.text('Outubro a dezembro de 2026, até o fim deste mês.'), findsOneWidget);
    await tocar(t, find.text('Exportar 7 lançamentos'));
    await esperar(t, find.text('Arquivo pronto'));
    expect(find.text('FinUp-outubro-a-dezembro-2026.xlsx'), findsOneWidget);
    await _capturar(t, 'UI-EXP-01b-pronto');
    await tocar(t, find.text('Enviar'));
    final xlsx = saida.enviados.single;
    expect('<row>'.allMatches(_aba(xlsx)).length, 8);
    expect(_aba(xlsx, 2), contains('<v>4272.65</v>'), reason: 'o saldo é o do extrato');
    final r = await ApiClient.get('/lancamentos?limit=0&from=2026-10-01&to=2026-12-31');
    expect(r['saldo'], 4272.65);

    await tocar(t, find.text('Voltar'));
    await tocar(t, find.text('PDF'));
    await tocar(t, _naFolha('Tudo'));
    await esperar(t, find.text('Exportar 8 lançamentos'));
    await _capturar(t, 'UI-EXP-01c-pdf');
    await tocar(t, find.text('Exportar 8 lançamentos'));
    await esperar(t, find.text('FinUp-todo-o-periodo.pdf'));
    saida.desistir = true;
    await tocar(t, find.text('Salvar no aparelho'));
    expect(find.text('Arquivo pronto'), findsOneWidget, reason: 'desistir de salvar não fecha');
    saida
      ..desistir = false
      ..falhar = true;
    await tocar(t, find.text('Salvar no aparelho'));
    await esperar(t, find.text('Não foi possível salvar o arquivo.'));
    saida.falhar = false;
    await tocar(t, find.text('Salvar no aparelho'));
    await esperar(t, find.text('Arquivo salvo'));
    await assentar(t, 600);
    expect(find.text('Arquivo pronto'), findsNothing);
    expect(latin1.decode(saida.salvos.single.bytes.sublist(0, 5)), '%PDF-');
    expect(saida.salvos.single.mime, 'application/pdf');
  });

  testWidgets('UI-EXP-02 exportar só o que a busca achou, com os futuros se estiverem abertos, e trocar', (t) async {
    await _exemplo();
    await _abrir(t, const BuscaScreen());
    await _procurar(t, 'mercado', '4 lançamentos');
    await tocar(t, find.text('Ver 1 que ainda vai vencer'));
    await esperar(t, find.text('5 lançamentos'));
    await assentar(t, 400);
    await tocar(t, find.text('Exportar'));
    await esperar(t, find.text('Exportar 5 lançamentos'));
    expect(find.text('Busca “mercado”'), findsOneWidget);
    await _capturar(t, 'UI-EXP-02-da-busca');
    await tocar(t, find.text('Exportar 5 lançamentos'));
    await esperar(t, find.text('FinUp-busca-mercado.xlsx'));
    await tocar(t, find.text('Enviar'));
    final aba = _aba(saida.enviados.single);
    expect(aba, contains('Mercado de janeiro'));
    expect(aba, isNot(contains('Farmácia')));
    await tocar(t, find.text('Voltar'));
    await tocar(t, find.text('Trocar'));
    await esperar(t, find.text('Exportar 5 lançamentos'));
    expect(find.text('Dezembro de 2026, até o fim deste mês.'), findsOneWidget);

    await tocar(t, find.text('Datas'));
    await esperar(t, find.text('01/12/2026'));
    await esperar(t, find.text('Exportar 5 lançamentos'));
    await tocar(t, find.text('Até'));
    await assentar(t, 600);
    await t.tap(find.text('4').hitTestable());
    await assentar(t, 500);
    await tocar(t, find.text('OK'));
    await esperar(t, find.text('Exportar 1 lançamento'));
    expect(find.text('04/12/2026'), findsOneWidget);
    await tocar(t, find.text('De'));
    await assentar(t, 600);
    await t.tap(find.text('1').hitTestable());
    await assentar(t, 500);
    await tocar(t, find.text('OK'));
    await assentar(t, 500);
    expect(find.text('Exportar 1 lançamento'), findsOneWidget);
  });

  testWidgets('UI-EXP-03 mais de mil lançamentos vão todos para o arquivo; período vazio não exporta', (t) async {
    await _abrir(t, const HistoricoScreen());
    await tocar(t, find.byTooltip('Exportar'));
    await esperar(t, find.descendant(of: find.byType(BottomSheet), matching: find.text('Nenhum lançamento neste período.')));
    await tocar(t, find.text('Exportar 0 lançamentos'));
    expect(find.text('Arquivo pronto'), findsNothing);
    Navigator.pop(t.element(find.text('Exportar lançamentos')));
    await assentar(t, 600);

    for (var lote = 0; lote < 21; lote++) {
      await Future.wait([
        for (var i = 0; i < 50; i++)
          ApiClient.post('/expenses', {
            'amount': 1.01, 'date': '2026-12-0${i % 9 + 1}', 'description': 'Item ${lote * 50 + i}',
            'category_id': await _categoria(),
          }),
      ]);
    }
    await tocar(t, find.byTooltip('Exportar'));
    await esperar(t, find.text('Exportar 1050 lançamentos'));
    await tocar(t, find.text('Exportar 1050 lançamentos'));
    await esperar(t, find.text('Arquivo pronto'));
    await tocar(t, find.text('Enviar'));
    final aba = _aba(saida.enviados.single);
    expect({for (final m in RegExp('Item [0-9]+').allMatches(aba)) m[0]}.length, 1050);
    expect(_aba(saida.enviados.single, 2), contains('<v>-1060.5</v>'));
  });

  testWidgets('UI-BUS-05 fonte grande em tela estreita, no tema escuro, sem estourar', (t) async {
    await _exemplo();
    ThemeController.mode.value = ThemeMode.dark;
    await _abrir(t, const HistoricoScreen(), fonte: 2, tamanho: const Size(320, 640));
    await _capturar(t, 'UI-BUS-05a-fonte-grande');
    await tocar(t, find.byTooltip('Buscar'));
    await esperar(t, find.text('O que você procura?'));
    await _procurar(t, 'mercado', '4 lançamentos');
    await _capturar(t, 'UI-BUS-05b-fonte-grande');
    await tocar(t, find.text('Valor'));
    await _capturar(t, 'UI-BUS-05c-fonte-grande');
    await tocar(t, find.text('Ver 4'));
    await assentar(t, 1300);
    await tocar(t, find.text('Exportar'));
    await esperar(t, find.text('Exportar 4'));
    await _capturar(t, 'UI-BUS-05d-fonte-grande');
    await t.ensureVisible(find.text('Exportar 4'));
    await _capturar(t, 'UI-BUS-05e-fonte-grande');
    await tocar(t, find.text('Exportar 4'));
    await esperar(t, find.text('Arquivo pronto'));
    await _capturar(t, 'UI-BUS-05f-fonte-grande');
    expect(t.takeException(), isNull);
  });

  testWidgets('UI-BUS-06 tema escuro', (t) async {
    await _exemplo();
    ThemeController.mode.value = ThemeMode.dark;
    await _abrir(t, const BuscaScreen());
    await _procurar(t, 'mercado', '4 lançamentos');
    await _capturar(t, 'UI-BUS-06a-escuro');
    await tocar(t, find.text('Exportar'));
    await esperar(t, find.text('Exportar 4 lançamentos'));
    await _capturar(t, 'UI-BUS-06b-escuro');
  });
}

int? _idCategoria;
String? _token;
Future<int> _categoria() async {
  if (_idCategoria != null && _token == AuthService.email) return _idCategoria!;
  final c = await ApiClient.get('/categories?type=expense') as List;
  _token = AuthService.email;
  return _idCategoria = c.first['id'] as int;
}
