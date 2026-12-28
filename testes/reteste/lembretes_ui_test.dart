// Lembretes de vencimento (B3): Perfil e agendamento contra a API real, com as
// notificações do aparelho trocadas por uma versão falsa.
//
// Rodar (na pasta frontend, com a API de teste na 3999):
//   flutter test ../testes/reteste/lembretes_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/main.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/auth_service.dart';
import 'package:FinUp/services/lancamento_service.dart';
import 'package:FinUp/services/lembrete_service.dart';
import 'package:FinUp/services/notificador.dart';
import 'package:FinUp/widgets/fin_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../02-funcionais/app/suporte.dart';

class _Falso extends Notificador {
  bool permite = true;
  int pedidos = 0, configuracoes = 0, trocas = 0;
  List<Lembrete> agendados = [];

  @override
  bool get suportado => true;
  @override
  Future<bool> permitido() async => permite;
  @override
  Future<bool> pedirPermissao() async {
    pedidos++;
    return permite;
  }

  @override
  Future<void> abrirConfiguracoes() async => configuracoes++;
  @override
  Future<void> reagendar(List<Lembrete> lembretes) async {
    trocas++;
    agendados = lembretes;
  }
}

final _hoje = DateTime(DateTime.now().year, DateTime.now().month, 15);
DateTime _em(int dias) => DateTime(_hoje.year, _hoje.month, _hoje.day + dias);

Future<LancamentoModel> _conta(String titulo, double valor, int dias, {int? parcelas}) =>
    LancamentoService.adicionar(
      LancamentoModel(
        id: '', titulo: titulo, valor: valor, data: _em(dias), categoria: 'Moradia',
        tipo: TipoLancamento.despesa, pago: false,
      ),
      parcelas: parcelas,
    );

Future<void> _abrirPerfil(WidgetTester t) async {
  await telaDeCelular(t);
  await t.pumpWidget(comTela(const FinanceiroApp(logado: true)));
  await assentar(t, 1500);
  await tocar(t, find.byType(FinAvatar).first);
  await esperar(t, find.text('Lembrar de contas a pagar'));
  await assentar(t, 800);
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  var n = 0;
  late _Falso aparelho;
  setUpAll(prepararAmbiente);
  setUp(() async {
    Relogio.agora = () => _hoje.add(const Duration(hours: 14));
    LembreteService.notificador = aparelho = _Falso();
    LembreteService.bloqueado.value = false;
    await (await SharedPreferences.getInstance()).clear();
    await LembreteService.iniciar();
    await AuthService.register(
        nome: 'Bia', email: 'lem${n++}-${DateTime.now().microsecondsSinceEpoch}@teste.local', senha: 'senha123');
    await LancamentoService.carregar(force: true);
  });
  tearDown(() async {
    Relogio.agora = DateTime.now;
    await AuthService.logout();
    await LembreteService.desativar();
  });

  testWidgets('UI-LEM-01 começa desligado; ligar agenda; pagar, excluir e parcelar refazem; sair apaga', (t) async {
    final luz = await _conta('Luz', 80, 5);
    final agua = await _conta('Água', 50, 8);
    await _abrirPerfil(t);
    expect(find.text('Desativado'), findsWidgets);
    expect(find.text('Quando avisar'), findsNothing);
    expect(aparelho.pedidos + aparelho.trocas, 0, reason: 'nada é pedido nem agendado sem ligar');

    await tocar(t, find.text('Lembrar de contas a pagar'));
    await esperar(t, find.text('1 dia antes e no dia'));
    await assentar(t, 600);
    await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/UI-LEM-01-perfil.png'));
    expect(aparelho.agendados.map((l) => l.quando.day), [for (final d in [4, 5, 7, 8]) _em(d).day]);

    await t.runAsync(() => LancamentoService.marcarPago(luz, true));
    await assentar(t, 300);
    expect(aparelho.agendados.map((l) => l.texto).toSet(), {'Água · R\$ 50,00'});
    await t.runAsync(() => LancamentoService.remover(agua));
    await assentar(t, 300);
    expect(aparelho.agendados, isEmpty);
    await t.runAsync(() => _conta('Sofá', 300, 2, parcelas: 3));
    await assentar(t, 300);
    expect(aparelho.agendados, hasLength(6), reason: 'as parcelas dos próximos meses também avisam');

    final trocas = aparelho.trocas;
    await t.runAsync(() => LancamentoService.carregar(force: true));
    await assentar(t, 300);
    expect(aparelho.trocas, trocas, reason: 'recarregar sem mudança não refaz os agendamentos');

    await t.runAsync(AuthService.logout);
    await assentar(t, 300);
    expect(aparelho.agendados, isEmpty);
  });

  testWidgets('UI-LEM-02 escolher antecedência e horário vale na hora e continua ao reabrir; desligar apaga', (t) async {
    await t.runAsync(() => _conta('Luz', 80, 5));
    await _abrirPerfil(t);
    await tocar(t, find.text('Lembrar de contas a pagar'));
    await esperar(t, find.text('Quando avisar'));
    await assentar(t, 500);
    await tocar(t, find.text('Quando avisar'));
    await esperar(t, find.text('No dia do vencimento'));
    await assentar(t, 600);
    await expectLater(find.byKey(telaKey), matchesGoldenFile('evidencias/telas/UI-LEM-02-antecedencia.png'));
    await tocar(t, find.text('3 dias antes e no dia'));
    await assentar(t, 600);
    await tocar(t, find.text('Horário'));
    await esperar(t, find.text('18:00'));
    await assentar(t, 600);
    await tocar(t, find.text('18:00'));
    await esperar(t, find.text('Por volta das 18:00'));
    expect(aparelho.agendados.map((l) => l.quando),
        [_em(2).add(const Duration(hours: 18)), _em(5).add(const Duration(hours: 18))]);

    // Como numa nova abertura do app.
    LembreteService.config.value = const LembreteConfig();
    await t.runAsync(LembreteService.iniciar);
    final c = LembreteService.config.value;
    expect((c.ativo, c.antecedencia, c.hora), (true, 3, 18));

    await assentar(t, 400);
    await tocar(t, find.text('Lembrar de contas a pagar'));
    await assentar(t, 600);
    expect(find.text('Horário'), findsNothing);
    expect(aparelho.agendados, isEmpty);
  });

  testWidgets('UI-LEM-03 sem permissão não liga e mostra o caminho; bloqueio posterior aparece no Perfil', (t) async {
    await t.runAsync(() => _conta('Luz', 80, 5));
    aparelho.permite = false;
    await _abrirPerfil(t);
    await tocar(t, find.text('Lembrar de contas a pagar'));
    await esperar(t, find.text('Permitir'));
    expect(LembreteService.config.value.ativo, isFalse);
    await tocar(t, find.text('Permitir'));
    expect(aparelho.configuracoes, 1);

    aparelho.permite = true;
    await assentar(t, 600);
    await tocar(t, find.text('Lembrar de contas a pagar'));
    await esperar(t, find.text('Quando avisar'));
    aparelho.permite = false;
    await t.runAsync(LembreteService.sincronizar);
    await esperar(t, find.text('Bloqueado no aparelho. Toque para permitir.'));
    aparelho.permite = true;
    final trocas = aparelho.trocas;
    await t.runAsync(LembreteService.sincronizar);
    await esperar(t, find.text('Ativado'));
    expect(aparelho.trocas, trocas + 1, reason: 'liberou de novo: agenda outra vez');

    aparelho.permite = false;
    await t.runAsync(AuthService.logout);
    await assentar(t, 300);
    expect(aparelho.agendados, isEmpty, reason: 'sair apaga mesmo com as notificações bloqueadas');
  });

  testWidgets('UI-LEM-04 abrir sem conexão mantém o que já estava agendado', (t) async {
    await t.runAsync(() => _conta('Luz', 80, 5));
    await t.runAsync(LembreteService.ativar);
    expect(aparelho.agendados, hasLength(2));
    final trocas = aparelho.trocas;
    // Logado, mas com os lançamentos ainda não carregados.
    LancamentoService.limpar();
    await t.runAsync(LembreteService.sincronizar);
    expect(aparelho.trocas, trocas);
    expect(aparelho.agendados, hasLength(2));
  });
}
