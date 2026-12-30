// Cartões e faturas (A4) nas telas reais do app, contra a API real (banco de teste).
// Usa a data de hoje: é o servidor que decide a fatura.
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/cartoes_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/app_routes.dart';
import 'package:FinUp/core/app_theme.dart';
import 'package:FinUp/core/formatters.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/core/theme_controller.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/models/cartao_model.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/api_client.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/cartao_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/widgets/fin_controls.dart';
import 'package:FinUp/widgets/lancamento_acoes.dart';
import '../02-funcionais/app/suporte.dart';

DateTime _em(int dias) => DateTime(Relogio.hoje.year, Relogio.hoje.month, Relogio.hoje.day + dias);
String _mes(DateTime d) => Fmt.meses[d.month - 1];

/// Fecha daqui a 5 dias e vence uma semana depois.
final _fecha = _em(5).day, _vence = _em(12).day;
Future<CartaoModel> _cartao({String nome = 'Roxo', double? limite = 1000}) =>
    CartaoService.criar(nome: nome, fechamento: _fecha, vencimento: _vence, limite: limite);

/// Compra na fatura de uma compra de hoje, mais [meses].
Future<LancamentoModel> _comprar(CartaoModel c, double valor,
        {String titulo = 'Tênis', int meses = 0, int? parcelas}) {
  final f = c.faturaDe(Relogio.hoje);
  final mes = DateTime(f.year, f.month + meses);
  return LancamentoService.adicionar(
    LancamentoModel(
      id: '', titulo: titulo, valor: valor, data: c.venceEm(mes), pago: false,
      tipo: TipoLancamento.despesa, categoria: 'Compras',
      cartaoId: c.id, cartaoNome: c.nome, compraEm: Relogio.hoje,
    ),
    parcelas: parcelas,
  );
}

Future<void> _capturar(WidgetTester t, String nome) async {
  await assentar(t, 1200);
  await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/$nome.png'));
}

/// Tela com um botão por lançamento, que abre o menu dele, e o de nova despesa.
Future<void> _abrir(WidgetTester t, {double fonte = 1, Size tela = const Size(412, 915), Widget? inicio}) async {
  await t.binding.setSurfaceSize(tela);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(comTela(ValueListenableBuilder(
    valueListenable: ThemeController.mode,
    builder: (_, modo, __) => MaterialApp(
      theme: AppTheme.light, darkTheme: AppTheme.dark, themeMode: modo, debugShowCheckedModeBanner: false,
      routes: AppRoutes.routes,
      builder: (ctx, f) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(fonte)), child: f!),
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: LancamentoService.revisao,
          builder: (ctx, _, __) => SingleChildScrollView(child: Column(children: [
            TextButton(
                onPressed: () => LancamentoAcoes.novo(ctx, TipoLancamento.despesa), child: const Text('nova')),
            TextButton(
                onPressed: () => Navigator.pushNamed(ctx, AppRoutes.cartoes), child: const Text('cartões')),
            for (final l in LancamentoService.getAll().reversed)
              TextButton(
                onPressed: () => LancamentoAcoes.menu(ctx, l),
                child: Text('${l.titulo}${l.parcelaNumero ?? ''}'),
              ),
          ])),
        ),
      ),
    ),
  )));
  await assentar(t, 600);
}

Future<void> _ver(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await assentar(t, 400);
}

/// O que está no aparelho tem de ser o que uma recarga traria.
Future<void> _confereComServidor() async {
  String foto() => ([
        for (final l in LancamentoService.getAll())
          '${l.chave} ${l.titulo} ${l.dataApi} ${l.valor} ${l.pago} ${l.cartaoNome} ${l.compraEm}',
      ]..sort())
          .join('\n');
  final antes = foto(), saldo = LancamentoService.saldoHoje;
  await LancamentoService.carregar(force: true);
  expect(antes, foto());
  expect(saldo, LancamentoService.saldoHoje);
  for (final m in await ApiClient.get('/cartoes') as List) {
    expect(CartaoService.usado(CartaoService.porId('${m['id']}')!), (m['usado'] as num).toDouble(),
        reason: 'limite usado: aparelho e servidor');
  }
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  var n = 0;
  setUpAll(prepararAmbiente);
  setUp(() async {
    await AuthService.register(
        nome: 'Bia', email: 'cart${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
    await CartaoService.carregar();
  });
  tearDown(() async {
    ThemeController.mode.value = ThemeMode.light;
    await AuthService.logout();
  });

  testWidgets('UI-CAR-01 cadastrar o cartão na própria despesa, ver a fatura, trocar e salvar em 3x', (t) async {
    await _abrir(t);
    await tocar(t, find.text('nova'));
    await esperar(t, find.text('Pagar com'));
    await digitar(t, find.byType(TextField).first, '100,00');
    await digitar(t, campo('Descrição'), 'Tênis');
    await _ver(t, find.text('Compras'));
    await tocar(t, find.text('Compras'));
    await _ver(t, find.text('+ Cartão'));
    await tocar(t, find.text('+ Cartão'));
    await esperar(t, find.text('Novo cartão'));
    await tocar(t, find.text('Salvar cartão'));
    await esperar(t, find.text('Dê um nome ao cartão.'));
    await digitar(t, campo('Nome'), 'Roxo');
    await digitar(t, campo('Fecha no dia'), '32');
    await tocar(t, find.text('Salvar cartão'));
    await esperar(t, find.text('Informe um dia de 1 a 31.'));
    await digitar(t, campo('Fecha no dia'), '$_fecha');
    await digitar(t, campo('Vence no dia'), '$_vence');
    await digitar(t, campo('Limite (opcional)'), '1.000');
    await assentar(t, 300);
    expect(find.textContaining('vence em ${Fmt.dataCurta(_em(12))}'), findsOneWidget);
    await _capturar(t, 'UI-CAR-01a-novo-cartao');
    await tocar(t, find.text('Salvar cartão'));

    final c = await () async {
      await esperar(t, find.text('Roxo'));
      return CartaoService.ativos.single;
    }();
    final mes = c.faturaDe(Relogio.hoje);
    await esperar(t, find.text('Fatura de ${_mes(mes)}'));
    expect(find.text('Data da compra'), findsOneWidget);
    expect(find.text('Já foi paga'), findsNothing);
    await _ver(t, find.byTooltip('Próxima fatura'));
    await tocar(t, find.byTooltip('Próxima fatura'));
    expect(find.text('Fatura de ${_mes(DateTime(mes.year, mes.month + 1))}'), findsOneWidget);
    await tocar(t, find.byTooltip('Fatura anterior'));
    await _ver(t, find.text('Compra parcelada'));
    await tocar(t, find.text('Compra parcelada'));
    await assentar(t, 500);
    await _ver(t, find.byTooltip('Mais parcelas'));
    await tocar(t, find.byTooltip('Mais parcelas'));
    expect(find.text('1ª na fatura de ${_mes(mes)}'), findsOneWidget);
    await _capturar(t, 'UI-CAR-01b-despesa');
    await _ver(t, find.text('Salvar despesa'));
    await tocar(t, find.text('Salvar despesa'));
    await esperar(t, find.text('Salva na fatura de ${_mes(mes)} em 3x'));

    final salvas = [...LancamentoService.getAll()]..sort((a, b) => a.parcelaNumero!.compareTo(b.parcelaNumero!));
    expect(salvas.map((l) => l.data),
        [for (var i = 0; i < 3; i++) c.venceEm(DateTime(mes.year, mes.month + i))]);
    expect(LancamentoService.saldoHoje, 0);
    expect(CartaoService.usado(c), 100);
    await _confereComServidor();
  });

  testWidgets('UI-CAR-02 Início: cartão, fatura atrasada numa linha só, pagar e desfazer', (t) async {
    final c = await _cartao();
    await _comprar(c, 100);
    await _comprar(c, 50, titulo: 'Livro');
    // A de dois meses atrás já venceu e entra como paga; reaberta, fica atrasada.
    await _comprar(c, 30, titulo: 'Antiga', meses: -2);
    await _comprar(c, 12.5, titulo: 'Antiga 2', meses: -2);
    final atual = c.faturaDe(Relogio.hoje);
    final antiga = DateTime(atual.year, atual.month - 2);
    expect(LancamentoService.saldoHoje, -42.5);
    await CartaoService.pagarFatura(c.id, antiga, false);
    expect(LancamentoService.saldoHoje, 0);

    await telaDeCelular(t);
    await t.pumpWidget(comTela(const FinanceiroApp(logado: true)));
    await esperar(t, find.text('Fatura Roxo'));
    expect(find.text('Antiga'), findsNothing, reason: 'a fatura aparece como uma conta só');
    expect(find.text('Atrasada'), findsOneWidget);
    await _ver(t, find.text('Cartões'));
    expect(find.text('Fatura de ${_mes(antiga)}'), findsOneWidget, reason: 'a atrasada pede atenção antes');
    await _capturar(t, 'UI-CAR-02a-inicio');

    await tocar(t, find.widgetWithText(FinButton, 'Paguei').first);
    await esperar(t, find.text('Fatura marcada como paga'));
    await assentar(t, 900);
    expect(LancamentoService.saldoHoje, -42.5);
    expect(LancamentoService.emAberto.where((l) => l.titulo.startsWith('Antiga')), isEmpty);
    await _confereComServidor();
    await tocar(t, find.text('Desfazer'));
    await esperar(t, find.text('Atrasada'));
    expect(LancamentoService.saldoHoje, 0);

    await tocar(t, find.text('Fatura Roxo'));
    await esperar(t, find.text('Fatura de ${_mes(antiga)} de ${antiga.year}'));
    await esperar(t, find.widgetWithText(FinButton, 'Paguei'));
    await tocar(t, find.byTooltip('Próxima fatura'));
    await tocar(t, find.byTooltip('Próxima fatura'));
    await esperar(t, find.widgetWithText(FinButton, 'Paguei'));
    expect(find.text('Livro'), findsOneWidget);
    await _capturar(t, 'UI-CAR-02b-fatura');
    await tocar(t, find.widgetWithText(FinButton, 'Paguei'));
    await esperar(t, find.text('Pagar antes de fechar'));
    await tocar(t, find.text('Marcar como paga'));
    await esperar(t, find.text('Fatura marcada como paga'));
    await assentar(t, 600);
    expect(find.text('Paga'), findsOneWidget);
    expect(LancamentoService.saldoHoje, -150);
    await _confereComServidor();
    await tocar(t, find.text('Voltar para em aberto'));
    await esperar(t, find.widgetWithText(FinButton, 'Paguei'));
    expect(LancamentoService.saldoHoje, 0);
    await _confereComServidor();
  });

  testWidgets('UI-CAR-03 parcelas: mudar de fatura juntas, antecipar com desconto e desfazer', (t) async {
    final c = await _cartao();
    await _comprar(c, 400, parcelas: 4);
    final mes = c.faturaDe(Relogio.hoje);
    DateTime vence(int i) => c.venceEm(DateTime(mes.year, mes.month + i));
    List<DateTime> datas() => ([...LancamentoService.getAll()]..sort((a, b) => a.parcelaNumero!.compareTo(b.parcelaNumero!)))
        .map((l) => l.data)
        .toList();
    await _abrir(t);

    await tocar(t, find.text('Tênis1'));
    await assentar(t, 600);
    expect(find.text('Marcar como paga'), findsNothing);
    expect(find.text('Ver fatura'), findsOneWidget);
    await _capturar(t, 'UI-CAR-03a-menu');
    await tocar(t, find.text('Antecipar parcelas'));
    await esperar(t, find.text('Tênis · faltam 3 parcelas'));
    await tocar(t, find.byTooltip('Mais parcelas'));
    await digitar(t, campo('Valor cobrado'), '180,00');
    await assentar(t, 300);
    expect(find.textContaining('Vai para a fatura atual, de ${_mes(mes)}'), findsOneWidget);
    await _capturar(t, 'UI-CAR-03b-antecipar');
    await tocar(t, find.widgetWithText(FinButton, 'Antecipar 2 parcelas'));
    await esperar(t, find.text('2 parcelas antecipadas'));
    expect(datas(), [vence(0), vence(1), vence(0), vence(0)]);
    expect([CartaoService.atual(c).total, LancamentoService.saldoHoje], [280, 0]);
    await assentar(t, 600);
    await tocar(t, find.text('Tênis4'));
    await tocar(t, find.text('Desfazer antecipação'));
    await esperar(t, find.textContaining('Voltou para a fatura de'));
    expect(datas(), [vence(0), vence(1), vence(0), vence(3)]);
    await LancamentoService.desfazerAntecipacao(
        [LancamentoService.getAll().firstWhere((l) => l.parcelaNumero == 3)]);
    await assentar(t, 600);

    await tocar(t, find.text('Tênis2'));
    await tocar(t, find.text('Editar lançamento'));
    await esperar(t, find.text('Parcela 2 de 4'));
    expect(find.text('Pagar com'), findsNothing);
    expect(find.text('Data da compra'), findsNothing);
    await _ver(t, find.byTooltip('Próxima fatura'));
    await tocar(t, find.byTooltip('Próxima fatura'));
    await _ver(t, find.text('Salvar alterações'));
    await tocar(t, find.text('Salvar alterações').last);
    await esperar(t, find.text('Todas as 4'));
    await tocar(t, find.text('Esta e as próximas'));
    await esperar(t, find.text('Lançamento atualizado'));
    await assentar(t, 900);
    expect(datas(), [vence(0), vence(2), vence(3), vence(4)]);
    await _confereComServidor();
  });

  testWidgets('UI-CAR-04 pôr no cartão, trocar a data e tirar do cartão', (t) async {
    final c = await _cartao();
    await LancamentoService.adicionar(LancamentoModel(
        id: '', titulo: 'Jantar', valor: 80, data: Relogio.hoje, tipo: TipoLancamento.despesa, categoria: 'Lazer'));
    expect(LancamentoService.saldoHoje, -80);
    await _abrir(t);
    Future<void> trocarPara(String chip) async {
      await tocar(t, find.text('Jantar'));
      await tocar(t, find.text('Editar lançamento'));
      await esperar(t, find.text('Pagar com'));
      await _ver(t, find.text(chip));
      await tocar(t, find.text(chip));
      await _ver(t, find.text('Salvar alterações'));
      await tocar(t, find.text('Salvar alterações').last);
      await esperar(t, find.text('Lançamento atualizado'));
      await assentar(t, 900);
      await _confereComServidor();
    }

    await trocarPara('Roxo');
    var l = LancamentoService.getAll().single;
    expect([l.cartaoId, l.compraEm, l.data, l.pago],
        [c.id, Relogio.hoje, c.venceEm(c.faturaDe(Relogio.hoje)), false]);
    expect(LancamentoService.saldoHoje, 0);
    await trocarPara('Conta ou dinheiro');
    l = LancamentoService.getAll().single;
    expect([l.cartaoId, l.compraEm, l.data, l.pago], [null, null, Relogio.hoje, true]);
    expect(LancamentoService.saldoHoje, -80);
  });

  testWidgets('UI-CAR-05 lista: vazia, editar, arquivar com compras, usar de novo e excluir sem compras', (t) async {
    await _abrir(t);
    await tocar(t, find.text('cartões'));
    await esperar(t, find.textContaining('Nenhum cartão ainda'));
    final c = await _cartao();
    await _cartao(nome: 'Vazio', limite: null);
    await _comprar(c, 1200);
    await assentar(t, 600);
    expect(find.text('Passou R\$ 200,00 do limite de R\$ 1.000,00'), findsOneWidget);
    await _capturar(t, 'UI-CAR-05-cartoes');

    await tocar(t, find.text('Vazio'));
    await tocar(t, find.byTooltip('Excluir cartão'));
    await tocar(t, find.text('Excluir'));
    await esperar(t, find.text('Cartão excluído'));
    await assentar(t, 900);
    expect(find.text('Vazio'), findsNothing);

    await tocar(t, find.text('Roxo'));
    await tocar(t, find.byTooltip('Editar cartão'));
    await digitar(t, campo('Limite (opcional)'), '2.000,00');
    await tocar(t, find.text('Salvar alterações'));
    await esperar(t, find.text('Limite: restam R\$ 800,00 de R\$ 2.000,00'));
    await assentar(t, 600);
    await tocar(t, find.byTooltip('Excluir cartão'));
    await tocar(t, find.text('Excluir'));
    await esperar(t, find.text('Cartão arquivado'));
    expect(CartaoService.ativos, isEmpty);
    await tocar(t, find.byIcon(Icons.arrow_back).last);
    await esperar(t, find.text('Arquivados'));
    await tocar(t, find.text('Usar de novo'));
    await esperar(t, find.textContaining('voltou para as novas compras'));
    expect(CartaoService.ativos, hasLength(1));
  });

  testWidgets('UI-CAR-07 assinatura no cartão: cada cobrança na sua fatura; editar as próximas', (t) async {
    final c = await _cartao();
    await _abrir(t);
    await tocar(t, find.text('nova'));
    await esperar(t, find.text('Pagar com'));
    await digitar(t, find.byType(TextField).first, '40,00');
    await digitar(t, campo('Descrição'), 'Streaming');
    await tocar(t, find.text('Assinaturas'));
    await tocar(t, find.text('Roxo'));
    await tocar(t, find.text('Repetir'));
    await assentar(t, 500);
    expect(find.text('1ª na fatura de ${_mes(c.faturaDe(Relogio.hoje))}'), findsOneWidget);
    expect(find.byTooltip('Próxima fatura'), findsNothing);
    await tocar(t, find.text('Salvar despesa'));
    await esperar(t, find.textContaining('Salva na fatura de'));
    await assentar(t, 900);
    List<LancamentoModel> todas() =>
        [...LancamentoService.getAll()]..sort((a, b) => a.compraEm!.compareTo(b.compraEm!));
    expect(todas().length, greaterThan(2));
    for (final l in todas()) {
      expect(l.data, c.venceEm(c.faturaDe(l.compraEm!)), reason: 'cobrança de ${l.compraEm}');
    }
    expect(CartaoService.usado(c), 40, reason: 'as próximas ainda não ocupam o limite');
    await _confereComServidor();

    await assentar(t, 5000); // o aviso com "Desfazer" some e libera o botão de salvar
    await tocar(t, find.text('Streaming').first);
    await tocar(t, find.text('Editar lançamento'));
    await esperar(t, find.text('Pagar com'));
    await digitar(t, find.byType(TextField).first, '55,00');
    await assentar(t, 900); // a tela rola até o campo
    await tocar(t, find.text('Salvar alterações').last);
    await esperar(t, find.text('Esta e as próximas'));
    await tocar(t, find.text('Esta e as próximas'));
    await esperar(t, find.text('Lançamento atualizado'));
    await assentar(t, 900);
    expect(todas().where((l) => l.valor == 55), isNotEmpty);
    await _confereComServidor();
  });

  testWidgets('UI-CAR-06 fonte grande em tela estreita, no tema escuro, sem estourar', (t) async {
    final c = await _cartao(nome: 'Cartão da família para viagens', limite: 98765.43);
    await _comprar(c, 87654.32, titulo: 'Reforma da cozinha e da área de serviço', parcelas: 12);
    ThemeController.mode.value = ThemeMode.dark;
    await _abrir(t, fonte: 2, tela: const Size(320, 640));
    await tocar(t, find.text('cartões'));
    await esperar(t, find.text('Cartão da família para viagens'));
    await _capturar(t, 'UI-CAR-06a-fonte-grande');
    await tocar(t, find.text('Cartão da família para viagens'));
    await esperar(t, find.byTooltip('Próxima fatura'));
    await _capturar(t, 'UI-CAR-06b-fonte-grande');
    await tocar(t, find.byTooltip('Editar cartão'));
    await _capturar(t, 'UI-CAR-06c-fonte-grande');
    Navigator.pop(t.element(find.text('Editar cartão').last));
    await assentar(t, 600);
    Navigator.pop(t.element(find.byTooltip('Editar cartão')));
    await assentar(t, 600);
    Navigator.pop(t.element(find.text('Novo cartão')));
    await assentar(t, 600);
    await tocar(t, find.text('nova'));
    await esperar(t, find.text('Pagar com'));
    await _ver(t, find.text('Cartão da família para viagens'));
    await tocar(t, find.text('Cartão da família para viagens'));
    await _ver(t, find.byTooltip('Próxima fatura'));
    await _capturar(t, 'UI-CAR-06d-fonte-grande');
    expect(t.takeException(), isNull);
  });
}
