import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../services/atalho_service.dart';
import '../services/cartao_service.dart';
import '../services/lancamento_service.dart';
import '../services/lembrete_service.dart';
import '../services/meta_service.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_movimento.dart';
import '../widgets/lancamento_acoes.dart';
import 'historico_screen.dart';
import 'home_screen.dart';
import 'lancamento_form_screen.dart';
import 'lancamentos_screen.dart';
import 'metas_screen.dart';
import '../models/lancamento_model.dart';

/// Índices das abas da barra inferior.
/// O Perfil não é aba: abre pelo avatar da Início.
class Abas {
  Abas._();

  static const int home = 0;
  static const int entradas = 1;
  static const int despesas = 2;
  static const int metas = 3;
  static const int historico = 4;
}

/// Dá às telas filhas acesso à troca de abas:
///
///     NavegacaoPrincipal.of(context)?.irParaAba(Abas.metas);
class NavegacaoPrincipal extends InheritedWidget {
  final void Function(int index) irParaAba;

  const NavegacaoPrincipal({
    super.key,
    required this.irParaAba,
    required super.child,
  });

  static NavegacaoPrincipal? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NavegacaoPrincipal>();

  @override
  bool updateShouldNotify(NavegacaoPrincipal oldWidget) => false;
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> with WidgetsBindingObserver {
  int _selectedIndex = Abas.home;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AtalhoService.pendente.addListener(_abrirAtalho);
    WidgetsBinding.instance.addPostFrameCallback((_) => _abrirAtalho());
  }

  /// Atalho do ícone ou widget: abre o formulário por cima do que estiver aberto.
  void _abrirAtalho() {
    if (!mounted) return;
    final tipo = AtalhoService.pegar();
    // Um cadastro igual já aberto continua como está, com o que foi digitado.
    if (tipo == null || LancamentoFormScreen.criando(tipo)) return;
    LancamentoAcoes.novo(context, tipo);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AtalhoService.pendente.removeListener(_abrirAtalho);
    super.dispose();
  }

  /// De volta ao app: o mês pode ter virado ou a internet ter voltado.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    LancamentoService.carregarSeDesatualizado().catchError((_) {});
    // A permissão de notificação pode ter mudado nas configurações.
    LembreteService.sincronizar();
    if (!CartaoService.carregado) CartaoService.carregar().catchError((_) {});
    if (!MetaService.carregado) MetaService.carregar().then<void>((_) {}, onError: (_) {});
  }

  static const _itens = [
    FinNavItem('Início', Icons.home_rounded),
    FinNavItem('Entradas', Icons.arrow_downward),
    FinNavItem('Despesas', Icons.arrow_upward),
    FinNavItem('Metas', Icons.flag),
    FinNavItem('Histórico', Icons.history),
  ];

  static const List<Widget> _screens = [
    HomeScreen(),
    LancamentosScreen(tipo: TipoLancamento.receita),
    LancamentosScreen(tipo: TipoLancamento.despesa),
    MetasScreen(),
    HistoricoScreen(),
  ];

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    // Sincroniza em segundo plano só se o cache estiver velho (DEF-09);
    // as abas escutam LancamentoService.revisao e puxar para baixo força a recarga.
    LancamentoService.carregarSeDesatualizado().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return NavegacaoPrincipal(
      irParaAba: _onItemTapped,
      // Fora da Início, o "voltar" do sistema retorna para a Início.
      child: PopScope(
        canPop: _selectedIndex == Abas.home,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          _onItemTapped(Abas.home);
        },
        child: Scaffold(
          backgroundColor: context.fin.bg,
          body: AbasAnimadas(index: _selectedIndex, children: _screens),
          bottomNavigationBar: FinNavBar(
            index: _selectedIndex,
            onTap: _onItemTapped,
            items: _itens,
          ),
        ),
      ),
    );
  }
}
