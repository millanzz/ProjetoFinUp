// Confiança no saldo: rede ruim, valor digitado, parcelas futuras e virada do mês.
// Telas reais do app contra a API real, com um proxy no meio que simula a rede.
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/confianca_saldo_test.dart --dart-define=API_URL=http://127.0.0.1:3998
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/api_config.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/api_client.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/services/meta_service.dart';
import '../02-funcionais/app/suporte.dart'
    show assentar, campo, comTela, digitar, esperar, prepararAmbiente, telaDeCelular, tocar;

const _portaApi = int.fromEnvironment('PORTA_API', defaultValue: 3999);

enum Rede { normal, fora, perdeRespostaDoPost, soGrava, sessaoRecusada }

var rede = Rede.normal;

Future<HttpServer> _abrirProxy() async {
  final s = await HttpServer.bind('127.0.0.1', Uri.parse(ApiConfig.baseUrl).port);
  s.listen((req) async {
    final modo = rede;
    final corpo = await req.fold<List<int>>([], (a, b) => a..addAll(b));
    Future<void> cortar() async =>
        (await req.response.detachSocket(writeHeaders: false)).destroy();
    if (modo == Rede.fora) return cortar();
    if (modo == Rede.sessaoRecusada) {
      req.response.statusCode = 401;
      req.response.write('{"error":"Token inválido ou expirado"}'.replaceAll('á', 'a'));
      return req.response.close();
    }
    // O envio funciona, mas a consulta feita logo depois falha.
    if (modo == Rede.soGrava && req.method == 'GET') return cortar();
    final cli = HttpClient();
    final r = await cli.openUrl(req.method, Uri.parse('http://127.0.0.1:$_portaApi${req.uri}'));
    r.headers.contentType = ContentType.json;
    final auth = req.headers.value('authorization');
    if (auth != null) r.headers.set('authorization', auth);
    r.contentLength = corpo.length;
    r.add(corpo);
    final resp = await r.close();
    final dados = await resp.fold<List<int>>([], (a, b) => a..addAll(b));
    cli.close();
    // A API gravou, mas a resposta não chega ao celular.
    if (modo == Rede.perdeRespostaDoPost && req.method == 'POST') return cortar();
    req.response.statusCode = resp.statusCode;
    req.response.headers.contentType = ContentType.json;
    req.response.add(dados);
    await req.response.close();
  });
  return s;
}

LancamentoModel _despesa(String titulo, double valor, DateTime data) => LancamentoModel(
      id: '', titulo: titulo, valor: valor, data: data,
      tipo: TipoLancamento.despesa, categoria: 'Compras');

Future<void> _abrirApp(WidgetTester t) async {
  await telaDeCelular(t);
  await t.pumpWidget(comTela(const FinanceiroApp(logado: true)));
  await assentar(t, 1500);
}

Future<void> _aba(WidgetTester t, String nome) async {
  await t.tap(find.text(nome).last, warnIfMissed: false);
  await assentar(t, 1200);
}

Future<void> _abrirAporte(WidgetTester t, String valor) async {
  await tocar(t, find.text('Adicionar aporte'));
  await esperar(t, find.text('Valor do aporte'));
  await digitar(t, campo('Valor do aporte'), valor);
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer proxy;
  var n = 0;

  setUpAll(() async {
    await prepararAmbiente();
    proxy = await _abrirProxy();
  });
  tearDownAll(() => proxy.close(force: true));

  // Cada teste começa com uma conta nova, já com os dados carregados.
  setUp(() async {
    rede = Rede.normal;
    Relogio.agora = DateTime.now;
    await AuthService.register(
        nome: 'Rita', email: 'conf${n++}-${DateTime.now().millisecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    rede = Rede.normal;
    Relogio.agora = DateTime.now;
    await AuthService.logout();
  });

  testWidgets('UI-CONF-01 formulário: "1.000" grava mil reais, e salvar de novo após resposta perdida não duplica', (t) async {
    await _abrirApp(t);
    await tocar(t, find.text('Despesa'));
    await esperar(t, find.text('Salvar despesa'));
    await t.enterText(find.byType(TextField).first, '1.000');
    await digitar(t, campo('Descrição'), 'Mercado');
    await tocar(t, find.text('Compras'));

    rede = Rede.perdeRespostaDoPost;
    await tocar(t, find.text('Salvar despesa'));
    await esperar(t, find.textContaining('Sem conexão com o servidor'));
    // O formulário continua aberto e o botão volta a aceitar o toque.
    await esperar(t, find.text('Salvar despesa'));

    rede = Rede.normal;
    await tocar(t, find.text('Salvar despesa'));
    await esperar(t, find.text('Despesa salva'));
    await assentar(t, 1500);

    final r = await ApiClient.get('/lancamentos') as Map;
    expect(r['total'], 1);
    expect(r['despesas'], 1000);
    expect(LancamentoService.getAll(), hasLength(1), reason: 'nem repetido na tela');
  });

  testWidgets('UI-CONF-02 desistir depois da resposta perdida: o gasto gravado aparece na lista', (t) async {
    await _abrirApp(t);
    await tocar(t, find.text('Despesa'));
    await esperar(t, find.text('Salvar despesa'));
    await t.enterText(find.byType(TextField).first, '25,90');
    await digitar(t, campo('Descrição'), 'Padaria');
    await tocar(t, find.text('Compras'));
    rede = Rede.perdeRespostaDoPost;
    await tocar(t, find.text('Salvar despesa'));
    await esperar(t, find.textContaining('Sem conexão com o servidor'));
    rede = Rede.normal;
    await tocar(t, find.byIcon(Icons.close));
    await assentar(t, 2000);
    expect(LancamentoService.getAll().map((l) => l.titulo), ['Padaria']);
  });

  testWidgets('UI-CONF-03 sem conexão ao abrir: entra no app e nenhuma tela mostra R\$ 0,00 ou lista vazia', (t) async {
    await LancamentoService.adicionar(_despesa('Luz', 120, DateTime.now()));
    LancamentoService.limpar();
    MetaService.limpar();
    rede = Rede.fora;
    expect(await AuthService.restaurarSessao(), isTrue, reason: 'a sessão não acabou');
    expect(AuthService.sessaoConfirmada, isFalse);
    LancamentoService.carregar(force: true).catchError((_) {});

    await _abrirApp(t);
    for (final aba in ['Início', 'Entradas', 'Despesas', 'Metas', 'Histórico']) {
      await _aba(t, aba);
      expect(find.textContaining('0,00'), findsNothing, reason: aba);
      expect(find.textContaining('Nenhum'), findsNothing, reason: aba);
      expect(find.textContaining('ainda não tem'), findsNothing, reason: aba);
      expect(find.textContaining('Sem conexão com o servidor'), findsWidgets, reason: aba);
    }

    rede = Rede.normal;
    await tocar(t, find.text('Tentar de novo'));
    await esperar(t, find.text('Luz'));
    await _aba(t, 'Início');
    expect(find.text('−R\$ 120,00'), findsOneWidget);
  });

  testWidgets('UI-CONF-04 período do Histórico sem conexão: aviso, sem totais zerados', (t) async {
    await _abrirApp(t);
    await _aba(t, 'Histórico');
    rede = Rede.fora;
    await tocar(t, find.text('3 meses'));
    await esperar(t, find.textContaining('Sem conexão com o servidor'));
    await assentar(t, 1000);
    expect(find.textContaining('0,00'), findsNothing);
  });

  testWidgets('UI-CONF-05 sessão recusada pelo servidor: pede para entrar de novo', (t) async {
    LancamentoService.limpar();
    rede = Rede.sessaoRecusada;
    await LancamentoService.carregar(force: true).catchError((_) {});
    await _abrirApp(t);
    expect(find.textContaining('Sua sessão terminou'), findsOneWidget);
    await tocar(t, find.text('Entrar'));
    await esperar(t, find.text('Entrar na sua conta'));
    expect(await AuthService.restaurarSessao(), isFalse);
  });

  testWidgets('UI-CONF-06 parcelas futuras não entram em "3 meses", "6 meses" e "Tudo"', (t) async {
    await LancamentoService.adicionar(_despesa('TV', 1200, DateTime.now()), parcelas: 12);
    await _abrirApp(t);
    await _aba(t, 'Histórico');
    for (final filtro in ['Este mês', '3 meses', '6 meses', 'Tudo']) {
      await tocar(t, find.text(filtro));
      await assentar(t, 1300);
      expect(find.text('− R\$ 100,00'), findsWidgets, reason: filtro);
      expect(find.textContaining('1.200,00'), findsNothing, reason: filtro);
      expect(find.text('1 lançamento'), findsOneWidget, reason: filtro);
      expect(find.textContaining('próximos meses não entram'),
          filtro == 'Este mês' ? findsNothing : findsOneWidget, reason: filtro);
    }
  });

  testWidgets('UI-CONF-07 virada do mês com o app aberto: Despesas passa para o mês novo', (t) async {
    final hoje = DateTime.now();
    await LancamentoService.adicionar(_despesa('TV', 300, hoje), parcelas: 3);
    await LancamentoService.adicionar(_despesa('Extra', 50, hoje));
    await _abrirApp(t);
    await _aba(t, 'Despesas');
    expect(find.text('R\$ 150,00'), findsWidgets, reason: 'total do mês e do dia');

    Relogio.agora = () => DateTime(hoje.year, hoje.month + 1, 2);
    await LancamentoService.carregar(force: true);
    await assentar(t, 1300);
    expect(find.text('2 lançamentos'), findsNothing);
    expect(find.text('1 lançamento'), findsOneWidget);
    expect(find.text('R\$ 100,00'), findsWidgets, reason: 'a 2ª parcela, do mês novo');
  });

  testWidgets('UI-CONF-08 recarga que falha mantém os valores e avisa', (t) async {
    await LancamentoService.adicionar(_despesa('Luz', 120, DateTime.now()));
    await _abrirApp(t);
    rede = Rede.fora;
    await t.fling(find.byType(Scrollable).first, const Offset(0, 500), 1500);
    await esperar(t, find.textContaining('podem estar desatualizados'));
    expect(find.text('−R\$ 120,00'), findsOneWidget);
  });

  testWidgets('UI-CONF-12 marcar como paga sem conexão: avisa e a conta continua em aberto', (t) async {
    await LancamentoService.adicionar(LancamentoModel(
        id: '', titulo: 'Luz', valor: 120, data: DateTime.now(),
        tipo: TipoLancamento.despesa, categoria: 'Compras', pago: false));
    await _abrirApp(t);
    rede = Rede.fora;
    await tocar(t, find.text('Paguei').first);
    await esperar(t, find.textContaining('Sem conexão com o servidor'));
    await assentar(t, 800);
    expect(find.text('Vence hoje'), findsOneWidget);
    expect(LancamentoService.emAberto, hasLength(1));
  });

  testWidgets('UI-CONF-13 gravou, mas os totais não vieram: o saldo muda na hora e se acerta na próxima aba', (t) async {
    await LancamentoService.adicionar(_despesa('Luz', 120, DateTime.now()));
    rede = Rede.soGrava;
    await LancamentoService.adicionar(_despesa('Gás', 30, DateTime.now()));
    expect(LancamentoService.saldoHoje, -150);
    final antes = LancamentoService.totalDespesas;
    expect(antes, 120, reason: 'o total geral ainda não veio');
    rede = Rede.normal;
    await LancamentoService.carregarSeDesatualizado();
    expect(LancamentoService.totalDespesas, 150);
    expect(LancamentoService.saldoHoje, -150);
  });

  testWidgets('UI-CONF-14 relatório sem conexão: avisa em vez de mostrar zero, e volta com "Tentar de novo"', (t) async {
    await LancamentoService.adicionar(_despesa('Mercado', 80, Relogio.hoje));
    await _abrirApp(t);
    await _aba(t, 'Histórico');
    rede = Rede.fora;
    await tocar(t, find.byTooltip('Relatórios'));
    await esperar(t, find.text('Tentar de novo'));
    expect(find.text('Saídas').hitTestable(), findsNothing);
    expect(find.text('Nenhum lançamento neste período.').hitTestable(), findsNothing);
    rede = Rede.normal;
    await tocar(t, find.text('Tentar de novo'));
    await esperar(t, find.text('Por categoria'));
    expect(find.text('R\$ 80,00').hitTestable(), findsWidgets);

    // Com os dados na tela, uma recarga que falha não os apaga.
    rede = Rede.fora;
    LancamentoService.revisao.value++;
    await assentar(t, 1500);
    expect(find.text('R\$ 80,00').hitTestable(), findsWidgets);
  });

  testWidgets('UI-CONF-15 busca e exportação sem conexão: avisam, não gravam arquivo pela metade e voltam', (t) async {
    await LancamentoService.adicionar(_despesa('Mercado', 80, Relogio.hoje));
    await _abrirApp(t);
    await _aba(t, 'Histórico');
    await tocar(t, find.byTooltip('Buscar'));
    await assentar(t, 600);
    rede = Rede.fora;
    await t.enterText(find.byType(TextField).hitTestable(), 'mercado');
    await esperar(t, find.text('Tentar de novo'));
    expect(find.text('Nenhum lançamento encontrado'), findsNothing);
    rede = Rede.normal;
    await tocar(t, find.text('Tentar de novo'));
    await esperar(t, find.text('1 lançamento').hitTestable());

    await tocar(t, find.text('Exportar').hitTestable());
    await esperar(t, find.text('Exportar 1 lançamento'));
    rede = Rede.fora;
    await tocar(t, find.text('Exportar 1 lançamento'));
    await esperar(t, find.textContaining('Sem conexão com o servidor'));
    expect(find.text('Arquivo pronto'), findsNothing);
    rede = Rede.normal;
    await tocar(t, find.text('Exportar 1 lançamento'));
    await esperar(t, find.text('Arquivo pronto'));
  });

  testWidgets('UI-CONF-09 meta: criar de novo após resposta perdida não duplica', (t) async {
    await _abrirApp(t);
    await _aba(t, 'Metas');
    await tocar(t, find.text('Nova meta').last);
    await esperar(t, find.text('Criar meta'));
    await digitar(t, campo('Título'), 'Viagem');
    await digitar(t, campo('Valor da meta'), '5.000');

    rede = Rede.perdeRespostaDoPost;
    await tocar(t, find.text('Criar meta'));
    await esperar(t, find.textContaining('Sem conexão com o servidor'));
    await esperar(t, find.text('Criar meta'));

    rede = Rede.normal;
    await tocar(t, find.text('Criar meta'));
    await esperar(t, find.text('Meta criada'));
    expect(await ApiClient.get('/goals'), hasLength(1));
    expect(MetaService.metas.map((m) => m.valorMeta), [5000]);
  });

  testWidgets('UI-CONF-10 aporte: confirmar de novo após resposta perdida soma uma vez só', (t) async {
    await MetaService.criar(titulo: 'Viagem', valorMeta: 5000, valorInicial: 100);
    await _abrirApp(t);
    await _aba(t, 'Metas');
    await _abrirAporte(t, '50');

    rede = Rede.perdeRespostaDoPost;
    await tocar(t, find.text('Confirmar'));
    await esperar(t, find.textContaining('Sem conexão com o servidor'));

    rede = Rede.normal;
    await tocar(t, find.text('Confirmar'));
    await esperar(t, find.text('Aporte registrado'));
    expect((await ApiClient.get('/goals') as List).single['current_amount'], 150);
    expect(MetaService.metas.single.valorAtual, 150);
  });

  testWidgets('UI-CONF-11 aporte: desistir após resposta perdida mostra o valor gravado; consulta que falha depois não vira erro', (t) async {
    await MetaService.criar(titulo: 'Viagem', valorMeta: 5000, valorInicial: 100);
    await _abrirApp(t);
    await _aba(t, 'Metas');
    await _abrirAporte(t, '50');
    rede = Rede.perdeRespostaDoPost;
    await tocar(t, find.text('Confirmar'));
    await esperar(t, find.textContaining('Sem conexão com o servidor'));
    rede = Rede.normal;
    await tocar(t, find.text('Cancelar'));
    await assentar(t, 1500);
    expect(MetaService.metas.single.valorAtual, 150);

    await _abrirAporte(t, '25');
    rede = Rede.soGrava;
    await tocar(t, find.text('Confirmar'));
    await esperar(t, find.text('Aporte registrado'));
    expect(MetaService.metas.single.valorAtual, 175);
  });
}
