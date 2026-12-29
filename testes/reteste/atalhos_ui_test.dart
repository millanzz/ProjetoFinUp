// Atalhos da tela inicial do celular (B5): o que o app faz quando o Android ou o
// iPhone avisa que a pessoa tocou no atalho do ícone ou no widget.
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/atalhos_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/screens/lancamento_form_screen.dart';
import 'package:FinUp/services/atalho_service.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/widgets/fin_controls.dart';
import '../02-funcionais/app/suporte.dart';

final _mensageiro = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

/// O lado do aparelho: o que foi tocado com o app fechado e o pedido do widget.
String? _tocadoFechado;
bool _aceitaWidget = false;
int _pedidosDeWidget = 0;

Future<void> _tocarNoAparelho(Object? tipo) => _mensageiro.handlePlatformMessage(
      AtalhoService.canal.name,
      AtalhoService.canal.codec.encodeMethodCall(MethodCall('abrir', tipo)),
      (_) {},
    );

Future<void> _abrir(WidgetTester t, {bool logado = true}) async {
  await telaDeCelular(t);
  await AtalhoService.iniciar();
  await t.pumpWidget(comTela(FinanceiroApp(logado: logado)));
  await assentar(t, 1500);
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  var n = 0;
  late String email;
  setUpAll(prepararAmbiente);
  setUp(() async {
    _tocadoFechado = null;
    _aceitaWidget = false;
    _pedidosDeWidget = 0;
    _mensageiro.setMockMethodCallHandler(AtalhoService.canal, (c) async {
      switch (c.method) {
        case 'pendente':
          final t = _tocadoFechado;
          _tocadoFechado = null;
          return t;
        case 'podeFixar':
          return true;
        case 'fixar':
          _pedidosDeWidget++;
          return _aceitaWidget;
      }
      return null;
    });
    email = 'atalho${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local';
    await AuthService.register(nome: 'Bia', email: email, senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    AtalhoService.pendente.value = null;
    AtalhoService.podeFixar.value = false;
    _mensageiro.setMockMethodCallHandler(AtalhoService.canal, null);
    await AuthService.logout();
  });

  testWidgets('UI-ATA-01 app fechado: abre na despesa, salva e volta para a Início; não abre de novo', (t) async {
    _tocadoFechado = 'despesa';
    await _abrir(t);
    await esperar(t, find.text('Nova despesa'));
    await t.enterText(find.byType(TextField).first, '25,90');
    await digitar(t, campo('Descrição'), 'Padaria');
    await tocar(t, find.text('Alimentação'));
    await tocar(t, find.text('Salvar despesa'));
    await esperar(t, find.text('Despesa salva'));
    await assentar(t, 1000);
    expect(find.byType(LancamentoFormScreen), findsNothing);
    expect(LancamentoService.getAll().map((l) => '${l.titulo} ${l.valor}'), ['Padaria 25.9']);
    await AtalhoService.iniciar();
    await assentar(t, 600);
    expect(find.byType(LancamentoFormScreen), findsNothing);
  });

  testWidgets('UI-ATA-02 app aberto: abre por cima; o cadastro pela metade não se perde', (t) async {
    await _abrir(t);
    await tocar(t, find.byType(FinAvatar).first);
    await esperar(t, find.text('Editar perfil'));
    await _tocarNoAparelho('despesa');
    await esperar(t, find.text('Nova despesa'));
    await assentar(t, 800);
    await t.enterText(find.byType(TextField).first, '99,00');

    await _tocarNoAparelho('despesa');
    await assentar(t, 1000);
    expect(find.byType(LancamentoFormScreen, skipOffstage: false), findsOneWidget);
    expect(find.text('99,00'), findsOneWidget);

    await _tocarNoAparelho('receita');
    await esperar(t, find.text('Nova receita'));
    await assentar(t, 800);
    await tocar(t, find.byIcon(Icons.close).last);
    await assentar(t, 800);
    expect(find.text('99,00'), findsOneWidget, reason: 'a despesa continua embaixo');
    await tocar(t, find.byIcon(Icons.close));
    await assentar(t, 800);
    expect(find.text('Editar perfil'), findsOneWidget, reason: 'volta para onde a pessoa estava');

    // Fechado o cadastro, o atalho volta a abrir; e um pedido estranho é ignorado.
    await _tocarNoAparelho('outra-coisa');
    await _tocarNoAparelho(null);
    await assentar(t, 600);
    expect(find.byType(LancamentoFormScreen), findsNothing);
    await _tocarNoAparelho('despesa');
    await esperar(t, find.text('Nova despesa'));
  });

  testWidgets('UI-ATA-03 sem login: pede para entrar e só depois abre o formulário', (t) async {
    await AuthService.logout();
    _tocadoFechado = 'receita';
    await _abrir(t, logado: false);
    expect(find.byType(LancamentoFormScreen), findsNothing);
    await digitar(t, campo('E-mail'), email);
    await digitar(t, campo('Senha'), 'senha123');
    await tocar(t, find.text('Entrar'));
    await esperar(t, find.text('Nova receita'));
  });

  testWidgets('UI-ATA-04 Perfil: pede o widget ao aparelho; se ele recusar, explica como pôr', (t) async {
    await _abrir(t);
    await tocar(t, find.byType(FinAvatar).first);
    await esperar(t, find.text('Widget na tela inicial'));
    await assentar(t, 800);
    await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/UI-ATA-04-perfil.png'));
    _aceitaWidget = true;
    await tocar(t, find.text('Widget na tela inicial'));
    expect(_pedidosDeWidget, 1);
    expect(find.textContaining('escolha Widgets'), findsNothing);
    _aceitaWidget = false;
    await tocar(t, find.text('Widget na tela inicial'));
    await esperar(t, find.textContaining('escolha Widgets'));
  });

  testWidgets('UI-ATA-05 onde não há atalhos (Web, computador), o app abre normal e o Perfil não oferece', (t) async {
    _mensageiro.setMockMethodCallHandler(AtalhoService.canal, null);
    await _abrir(t);
    await tocar(t, find.byType(FinAvatar).first);
    await esperar(t, find.text('Contas que se repetem'));
    expect(find.text('Widget na tela inicial'), findsNothing);
  });
}
