// Parcelas (B2) nas telas reais do app, contra a API real (banco de teste):
// editar esta, as próximas ou todas, e antecipar com desfazer.
// Usa a data de hoje: o servidor antecipa para o dia dele.
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/parcelas_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/app_theme.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/core/theme_controller.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/api_client.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/widgets/fin_controls.dart';
import 'package:FinUp/widgets/lancamento_acoes.dart';
import '../02-funcionais/app/suporte.dart';

/// Compra parcelada a partir de hoje, com a 1ª paga.
Future<LancamentoModel> _comprar(double total, int parcelas, {String titulo = 'Sofá'}) =>
    LancamentoService.adicionar(
      LancamentoModel(
        id: '', titulo: titulo, valor: total, data: Relogio.hoje,
        tipo: TipoLancamento.despesa, categoria: 'Moradia',
      ),
      parcelas: parcelas,
    );

LancamentoModel _parcela(int numero) =>
    LancamentoService.getAll().firstWhere((l) => l.parcelaNumero == numero);

Future<void> _capturar(WidgetTester t, String nome) async {
  await assentar(t, 1200);
  await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/$nome.png'));
}

/// Tela com um botão por parcela, que abre o menu dela, como nas listas.
Future<void> _abrir(WidgetTester t, {double fonte = 1, Size tela = const Size(412, 915)}) async {
  await t.binding.setSurfaceSize(tela);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(comTela(ValueListenableBuilder(
    valueListenable: ThemeController.mode,
    builder: (_, modo, __) => MaterialApp(
      theme: AppTheme.light, darkTheme: AppTheme.dark, themeMode: modo, debugShowCheckedModeBanner: false,
      builder: (ctx, f) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(fonte)), child: f!),
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: LancamentoService.revisao,
          builder: (ctx, _, __) => ListView(children: [
            for (final l in LancamentoService.getAll().reversed)
              TextButton(
                onPressed: () => LancamentoAcoes.menu(ctx, l),
                child: Text('p${l.parcelaNumero}'),
              ),
          ]),
        ),
      ),
    ),
  )));
  await assentar(t, 600);
}

/// Parcelas no servidor, pela ordem: "título valor pago", com * na antecipada.
Future<List<String>> _servidor() async {
  final itens = [...(await ApiClient.get('/expenses') as List)]
    ..sort((a, b) => (a['parcela_numero'] as int).compareTo(b['parcela_numero'] as int));
  return [
    for (final l in itens)
      '${l['description']} ${l['amount']} ${l['pago']}${l['antecipada_de'] == null ? '' : '*'}',
  ];
}

/// O que está no aparelho tem de ser o que uma recarga traria.
Future<void> _confereComServidor() async {
  String foto() => [
        for (final l in LancamentoService.getAll())
          '${l.chave} ${l.titulo} ${l.dataApi} ${l.valor} ${l.pago} ${l.antecipadaDe}',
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
        nome: 'Bia', email: 'parc${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    ThemeController.mode.value = ThemeMode.light;
    await AuthService.logout();
  });

  testWidgets('UI-PAR-01 editar: só esta, próximas ou todas; pagar não pergunta', (t) async {
    await _comprar(100, 3); // 33,34 + 33,33 + 33,33
    await _abrir(t);

    Future<void> editar(int p, {String? valor, String? titulo, bool pagar = false, String? escolha}) async {
      await tocar(t, find.text('p$p'));
      await tocar(t, find.text('Editar lançamento'));
      await esperar(t, find.text('Parcela $p de 3'));
      await assentar(t, 600);
      expect(t.getCenter(find.byType(FittedBox).first).dx, closeTo(206, 1), reason: 'valor no centro');
      expect(t.getCenter(find.text('Valor desta parcela')).dx, closeTo(206, 1));
      if (valor != null) await digitar(t, find.byType(TextField).first, valor);
      if (titulo != null) await digitar(t, campo('Descrição'), titulo);
      if (pagar) await tocar(t, find.text('Já foi paga'));
      await tocar(t, find.text('Salvar alterações').last);
      if (escolha != null) {
        await esperar(t, find.text('Só esta'));
        expect(find.text('Todas as 3'), findsOneWidget);
        expect(find.text('Esta e as próximas'), p < 3 ? findsOneWidget : findsNothing);
        if (escolha == 'Todas as 3') await _capturar(t, 'UI-PAR-01-pergunta');
        await tocar(t, find.text(escolha));
      }
      await esperar(t, find.text('Lançamento atualizado'));
      await assentar(t, 900);
      await _confereComServidor();
      // O aviso some antes da próxima edição: em cima do botão, ele receberia o toque.
      for (var i = 0; i < 50 && find.text('Lançamento atualizado').evaluate().isNotEmpty; i++) {
        await assentar(t, 200);
      }
    }

    await editar(1, titulo: 'Mesa', escolha: 'Todas as 3');
    expect(await _servidor(), ['Mesa 33.34 1', 'Mesa 33.33 0', 'Mesa 33.33 0'], reason: 'o valor não muda');
    await editar(2, valor: '40,00', escolha: 'Esta e as próximas');
    expect(await _servidor(), ['Mesa 33.34 1', 'Mesa 40 0', 'Mesa 40 0']);
    await editar(3, valor: '41,00', escolha: 'Só esta');
    expect(await _servidor(), ['Mesa 33.34 1', 'Mesa 40 0', 'Mesa 41 0']);
    await editar(2, pagar: true);
    expect(await _servidor(), ['Mesa 33.34 1', 'Mesa 40 1', 'Mesa 41 0']);
  });

  testWidgets('UI-PAR-02 antecipar as últimas com desconto, desfazer e voltar uma para em aberto', (t) async {
    await _comprar(1000, 10);
    await _abrir(t);
    await tocar(t, find.text('p1'));
    await assentar(t, 600);
    await _capturar(t, 'UI-PAR-02a-menu');
    await tocar(t, find.text('Antecipar parcelas'));
    await esperar(t, find.text('Sofá · faltam 9 parcelas'));
    expect(find.text('Parcela 10 de 10 · R\$ 100,00'), findsOneWidget);
    await tocar(t, find.byTooltip('Mais parcelas'));
    await tocar(t, find.byTooltip('Mais parcelas'));
    expect(find.text('Parcelas 8 a 10 de 10 · R\$ 300,00'), findsOneWidget);
    await tocar(t, find.text('As próximas'));
    expect(find.text('Parcelas 2 a 4 de 10 · R\$ 300,00'), findsOneWidget);
    await tocar(t, find.text('As últimas'));

    await digitar(t, campo('Valor pago'), '300,01');
    await tocar(t, find.widgetWithText(FinButton, 'Antecipar 3 parcelas'));
    await esperar(t, find.text('Não pode passar de R\$ 300,00.'));
    await digitar(t, campo('Valor pago'), '270,00');
    await assentar(t, 300);
    expect(find.text('Desconto de R\$ 30,00'), findsOneWidget);
    await _capturar(t, 'UI-PAR-02b-antecipar');
    await tocar(t, find.widgetWithText(FinButton, 'Antecipar 3 parcelas'));
    await esperar(t, find.text('3 parcelas antecipadas'));

    final abertas = List.filled(6, 'Sofá 100 0');
    expect(await _servidor(), ['Sofá 100 1', ...abertas, ...List.filled(3, 'Sofá 90 1*')]);
    expect(LancamentoService.saldoHoje, -370);
    await _confereComServidor();
    await assentar(t, 600);
    await tocar(t, find.text('Desfazer'));
    await assentar(t, 1500);
    expect(await _servidor(), ['Sofá 100 1', ...List.filled(9, 'Sofá 100 0')]);
    await _confereComServidor();

    await LancamentoService.antecipar([_parcela(9), _parcela(10)], 150);
    await assentar(t, 600);
    final original = _parcela(10).antecipadaDe!;
    expect(_parcela(10).data, Relogio.hoje);
    await tocar(t, find.text('p10'));
    await assentar(t, 600);
    expect(find.textContaining('Parcela 10/10 antecipada, vencia em'), findsOneWidget);
    await _capturar(t, 'UI-PAR-02c-antecipada');
    await tocar(t, find.text('Voltar para em aberto'));
    await esperar(t, find.textContaining('Voltou para o vencimento em'));
    expect([_parcela(10).data, _parcela(10).valor, _parcela(10).pago], [original, 100.0, false]);
    expect(find.text('Desfazer'), findsNothing);
    await _confereComServidor();
  });

  testWidgets('UI-PAR-03 sem parcelas a vencer não oferece; com uma só, mostra direto', (t) async {
    await _comprar(50, 2);
    await _abrir(t);
    await tocar(t, find.text('p2'));
    await tocar(t, find.text('Antecipar parcelas'));
    await esperar(t, find.text('Sofá · falta 1 parcela'));
    expect(find.text('Quantas'), findsNothing);
    await tocar(t, find.widgetWithText(FinButton, 'Antecipar parcela'));
    await esperar(t, find.text('Parcela antecipada'));
    expect(await _servidor(), ['Sofá 25 1', 'Sofá 25 1*']);
    await assentar(t, 800);
    await tocar(t, find.text('p1'));
    await assentar(t, 600);
    expect(find.text('Antecipar parcelas'), findsNothing);
  });

  testWidgets('UI-PAR-04 fonte grande em tela estreita, no tema escuro, sem estourar', (t) async {
    await _comprar(98765.43, 12, titulo: 'Reforma da cozinha e da área de serviço');
    ThemeController.mode.value = ThemeMode.dark;
    await _abrir(t, fonte: 2, tela: const Size(320, 640));
    await tocar(t, find.text('p1'));
    await assentar(t, 600);
    await tocar(t, find.text('Antecipar parcelas'));
    await esperar(t, find.text('Quantas'));
    await tocar(t, find.byTooltip('Mais parcelas'));
    await _capturar(t, 'UI-PAR-04a-fonte-grande');
    await t.ensureVisible(find.text('Antecipar 2 parcelas'));
    await _capturar(t, 'UI-PAR-04b-fonte-grande');
    expect(t.takeException(), isNull);
  });
}
