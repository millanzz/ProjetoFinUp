// Contas e receitas que se repetem (B2) nas telas reais do app, contra a API real (banco de teste).
// Usa a data de hoje: o servidor cria as repetições a partir dela.
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/repeticoes_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/app_theme.dart';
import 'package:FinUp/core/formatters.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/core/theme_controller.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/models/repeticao_model.dart';
import 'package:FinUp/screens/lancamento_form_screen.dart';
import 'package:FinUp/screens/repeticoes_screen.dart';
import 'package:FinUp/services/api_client.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/services/previsao.dart';
import 'package:FinUp/services/repeticao_service.dart';
import 'package:FinUp/widgets/fin_controls.dart';
import '../02-funcionais/app/suporte.dart';

/// Dia 1º do mês que fica [n] meses depois deste.
DateTime _mes(int n) => DateTime(Relogio.hoje.year, Relogio.hoje.month + n);

Future<LancamentoModel> _novo(String titulo, double valor, DateTime data,
        {bool? pago, bool receita = false, Frequencia? repetir}) =>
    LancamentoService.adicionar(
      LancamentoModel(
        id: '', titulo: titulo, valor: valor, data: data, pago: pago ?? !data.isAfter(Relogio.hoje),
        tipo: receita ? TipoLancamento.receita : TipoLancamento.despesa,
        categoria: receita ? 'Salário' : 'Moradia',
      ),
      repetir: repetir,
    );

Future<void> _capturar(WidgetTester t, String nome) async {
  await assentar(t, 1200);
  await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/$nome.png'));
}

Future<void> _abrir(WidgetTester t, Widget app) async {
  await telaDeCelular(t);
  await t.pumpWidget(comTela(app));
  await assentar(t, 1500);
}

/// Lançamentos do servidor, do mais antigo para o mais novo: "título valor pago".
Future<List<String>> _servidor() async {
  final r = await ApiClient.get('/lancamentos') as Map;
  return [
    for (final l in (r['itens'] as List).reversed) '${l['description']} ${l['amount']} ${l['pago']}',
  ];
}

/// O que está no aparelho tem de ser o que uma recarga traria.
Future<void> _confereComServidor() async {
  String foto() => [
        for (final l in LancamentoService.getAll())
          '${l.chave} ${l.dataApi} ${l.valor} ${l.pago} ${l.repete} ${l.recorrenciaId} ${l.recorrenciaOrdem}',
      ].join('\n');
  final antes = foto(), saldo = LancamentoService.saldoHoje;
  await LancamentoService.carregar(force: true);
  expect(antes, foto());
  expect(saldo, LancamentoService.saldoHoje);
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  var n = 0;
  setUpAll(prepararAmbiente);
  setUp(() async {
    await AuthService.register(
        nome: 'Bia', email: 'rep${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    ThemeController.mode.value = ThemeMode.light;
    await AuthService.logout();
  });

  testWidgets('UI-REP-01 cadastrar com Repetir, ver nas próximas e desfazer', (t) async {
    await _abrir(t, const FinanceiroApp(logado: true));
    await tocar(t, find.text('Despesa').first);
    await esperar(t, find.text('Nova despesa'));
    await assentar(t, 800);
    await digitar(t, find.byType(TextField).first, '1.200,00');
    await digitar(t, campo('Descrição'), 'Aluguel');
    await tocar(t, find.text('Moradia'));
    await tocar(t, find.text('Compra parcelada'));
    expect(find.text('Número de parcelas'), findsOneWidget);
    await tocar(t, find.text('Repetir'));
    await assentar(t, 600);
    expect(find.text('Número de parcelas'), findsNothing, reason: 'parcelar e repetir não se misturam');
    expect(find.text('A primeira já foi paga'), findsOneWidget);
    expect(find.textContaining('Todo dia ${Relogio.hoje.day}'), findsOneWidget);
    await t.ensureVisible(find.text('Salvar despesa'));
    await _capturar(t, 'UI-REP-01a-formulario');
    await tocar(t, find.text('Salvar despesa'));
    await esperar(t, find.text('Despesa salva · Todo mês'));

    expect(await _servidor(), ['Aluguel 1200 1', for (var i = 0; i < 3; i++) 'Aluguel 1200 0']);
    expect(Previsao.atual().proximos.map((m) => m.aPagar), [1200, 1200, 1200]);
    await _confereComServidor();
    await assentar(t, 800);
    await tocar(t, find.text('Desfazer').last);
    await assentar(t, 1500);
    expect(await _servidor(), isEmpty);
    expect(await RepeticaoService.listar(), isEmpty);
    await _confereComServidor();
  });

  testWidgets('UI-REP-02 editar: só esta, esta e as próximas; pagar não pergunta', (t) async {
    await _novo('Luz', 100, _mes(0), pago: false, repetir: Frequencia.mes);
    LancamentoModel item(int i) =>
        LancamentoService.getAll().firstWhere((l) => l.recorrenciaOrdem == i);

    Future<void> editar(int i, String valor, String? escolha) async {
      await _abrir(t, MaterialApp(
        theme: AppTheme.light,
        home: Builder(builder: (ctx) => Center(
          child: ElevatedButton(
            onPressed: () => LancamentoFormScreen.abrirEdicao(ctx, item(i)), child: const Text('abrir'))))));
      await tocar(t, find.text('abrir'));
      await assentar(t, 900);
      expect(find.text('Repete todo mês'), findsOneWidget);
      if (escolha == null) {
        await tocar(t, find.text('Já foi paga'));
      } else {
        await digitar(t, find.byType(TextField).first, valor);
      }
      await tocar(t, find.text('Salvar alterações').last);
      if (escolha != null) {
        await esperar(t, find.text('Só esta'));
        if (escolha == 'Esta e as próximas') await _capturar(t, 'UI-REP-02-pergunta');
        await tocar(t, find.text(escolha));
      }
      if (escolha != 'Cancelar') await esperar(t, find.text('abrir')); // a tela fechou
      await assentar(t, 900);
    }

    await editar(1, '110,00', 'Só esta');
    expect(await _servidor(), ['Luz 100 0', 'Luz 110 0', 'Luz 100 0', 'Luz 100 0']);
    await _confereComServidor();
    await editar(2, '130,00', 'Esta e as próximas');
    expect(await _servidor(), ['Luz 100 0', 'Luz 110 0', 'Luz 130 0', 'Luz 130 0']);
    await _confereComServidor();
    await editar(0, '', null);
    expect(await _servidor(), ['Luz 100 1', 'Luz 110 0', 'Luz 130 0', 'Luz 130 0']);
    await _confereComServidor();
    await editar(3, '999,00', 'Cancelar');
    expect((await _servidor()).last, 'Luz 130 0');
  });

  testWidgets('UI-REP-03 na lista: excluir só esta e depois esta e as próximas', (t) async {
    await _novo('Internet', 90, _mes(0), pago: false, repetir: Frequencia.mes);
    await _abrir(t, const FinanceiroApp(logado: true));
    await tocar(t, find.text('Despesas').last);
    await assentar(t, 1000);
    expect(find.textContaining('Mensal'), findsWidgets);
    await _capturar(t, 'UI-REP-03a-lista');

    await LancamentoService.remover(LancamentoService.getAll().firstWhere((l) => l.recorrenciaOrdem == 2));
    expect((await _servidor()).length, 3);
    await assentar(t, 800);
    await t.longPress(find.text('Internet').first);
    await assentar(t, 800);
    expect(find.text('Pausar ou encerrar repetição'), findsOneWidget);
    await _capturar(t, 'UI-REP-03b-menu');
    await tocar(t, find.text('Excluir lançamento'));
    await esperar(t, find.text('Esta e as próximas'));
    await tocar(t, find.text('Esta e as próximas'));
    await esperar(t, find.text('Excluída, e não se repete mais'));
    expect(await _servidor(), isEmpty);
    expect(await RepeticaoService.listar(), isEmpty);
    await _confereComServidor();
  });

  testWidgets('UI-REP-04 Perfil: ver, pausar, retomar e encerrar', (t) async {
    await _novo('Salário', 3000, _mes(0), receita: true, repetir: Frequencia.mes);
    await _novo('Feira', 80, Relogio.hoje, repetir: Frequencia.semana);
    await _novo('Seguro do carro', 2400, _mes(5), repetir: Frequencia.ano);
    await _abrir(t, const FinanceiroApp(logado: true));
    Navigator.of(t.element(find.byType(Scaffold).first)).pushNamed('/perfil');
    await esperar(t, find.text('Contas que se repetem'));
    await _capturar(t, 'UI-REP-04a-perfil');
    await tocar(t, find.text('Contas que se repetem'));
    await esperar(t, find.text('Seguro do carro'));
    expect(find.text('Próxima em ${Fmt.dataCurta(_mes(5))}'), findsOneWidget);
    await _capturar(t, 'UI-REP-04b-repeticoes');

    final semanas = (await _servidor()).where((l) => l.startsWith('Feira')).length;
    await tocar(t, find.text('Feira'));
    await tocar(t, find.text('Pausar'));
    await esperar(t, find.text('Pausar repetição'));
    await _capturar(t, 'UI-REP-04c-pausar');
    await tocar(t, find.widgetWithText(FinButton, 'Pausar'));
    await esperar(t, find.text('Pausada'));
    expect((await _servidor()).where((l) => l.startsWith('Feira')).length, 1);
    await _confereComServidor();
    await assentar(t, 800);
    await tocar(t, find.text('Feira'));
    await tocar(t, find.text('Retomar'));
    await esperar(t, find.text('Repetição retomada'));
    await assentar(t, 800);
    expect((await _servidor()).where((l) => l.startsWith('Feira')).length, semanas);
    await _confereComServidor();

    await tocar(t, find.text('Salário'));
    await tocar(t, find.text('Encerrar'));
    await esperar(t, find.text('Encerrar repetição'));
    await tocar(t, find.widgetWithText(FinButton, 'Encerrar'));
    await esperar(t, find.text('Repetição encerrada'));
    await assentar(t, 800);
    expect(find.text('Salário'), findsNothing);
    expect((await _servidor()).where((l) => l.startsWith('Salário')), ['Salário 3000 1']);
    await _confereComServidor();
    ThemeController.mode.value = ThemeMode.dark;
    await _capturar(t, 'UI-REP-04d-escuro');
  });

  testWidgets('UI-REP-05 lista vazia, e fonte grande em tela estreita sem estourar', (t) async {
    await _abrir(t, MaterialApp(theme: AppTheme.light, home: const RepeticoesScreen()));
    await esperar(t, find.textContaining('Nada se repete ainda'));
    await _novo('Plano de saúde da família toda', 12345.67, _mes(0), repetir: Frequencia.semana);
    await t.binding.setSurfaceSize(const Size(320, 640));
    Widget grande(Widget w) => comTela(MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.light,
          builder: (ctx, f) =>
              MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(2)), child: f!),
          home: w,
        ));
    await t.pumpWidget(grande(const RepeticoesScreen()));
    await esperar(t, find.textContaining('Plano de saúde'));
    await _capturar(t, 'UI-REP-05a-fonte-grande');
    await t.pumpWidget(grande(const LancamentoFormScreen(tipo: TipoLancamento.despesa)));
    await assentar(t, 800);
    await tocar(t, find.text('Repetir'));
    await assentar(t, 600);
    await t.ensureVisible(find.text('Todo ano'));
    await _capturar(t, 'UI-REP-05b-formulario');
    expect(t.takeException(), isNull);
  });
}
