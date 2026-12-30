import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_routes.dart';
import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/relogio.dart';
import '../core/transicoes.dart';
import '../models/lancamento_model.dart';
import '../models/meta_model.dart';
import '../services/auth_service.dart';
import '../services/cartao_service.dart';
import '../services/lancamento_service.dart';
import '../services/meta_service.dart';
import '../services/previsao.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/carpa.dart';
import '../widgets/cartao_resumo.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_surface.dart';
import '../widgets/lancamento_acoes.dart';
import '../widgets/meta_card.dart';
import '../widgets/proximos_meses.dart';
import '../widgets/saldo_card.dart';
import 'fatura_screen.dart';
import 'main_navigation_screen.dart';
import 'perfil_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Timer? _timerSaudacao;

  /// Quantos em aberto aparecem antes de "Ver todos".
  static const _abertosVisiveis = 4;
  bool _todosAbertos = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _agendarViradaDaSaudacao();
    MetaService.carregar().catchError((_) => <MetaModel>[]);
    CartaoService.carregar().catchError((_) {});
  }

  @override
  void dispose() {
    _timerSaudacao?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted) setState(() {});
      _agendarViradaDaSaudacao();
      AuthService.recarregarPerfil();
    }
  }

  // ── Saudação ─────────────────────────────────────────────────

  /// 5h–11h59 bom dia, 12h–17h59 boa tarde, 18h–4h59 boa noite.
  String get _saudacao {
    final hora = DateTime.now().hour;
    if (hora >= 5 && hora < 12) return 'Bom dia';
    if (hora >= 12 && hora < 18) return 'Boa tarde';
    return 'Boa noite';
  }

  DateTime _proximaVirada() {
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    for (final hora in [5, 12, 18]) {
      final marco = hoje.add(Duration(hours: hora));
      if (marco.isAfter(agora)) return marco;
    }
    return hoje.add(const Duration(days: 1, hours: 5));
  }

  void _agendarViradaDaSaudacao() {
    _timerSaudacao?.cancel();
    final espera = _proximaVirada().difference(DateTime.now());
    _timerSaudacao = Timer(espera + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
      _agendarViradaDaSaudacao();
    });
  }

  // ── Navegação ────────────────────────────────────────────────

  Future<void> _recarregar() {
    // Aberto sem conexão, o app ainda não sabe o nome da pessoa.
    if (AuthService.nome.isEmpty) AuthService.recarregarPerfil();
    return recarregarComAviso(
      context,
      () => Future.wait([
        LancamentoService.carregar(force: true),
        MetaService.carregar(),
        CartaoService.carregar(),
      ]),
      temDados: () => LancamentoService.carregado,
    );
  }

  void _abrirPerfil() => Navigator.push<void>(
        context,
        RotaAvatar(
          settings: const RouteSettings(name: AppRoutes.perfil),
          builder: (_) => const PerfilScreen(),
        ),
      );

  void _irParaAba(int aba) => NavegacaoPrincipal.of(context)?.irParaAba(aba);

  /// Contas a pagar e valores a receber até o fim do mês, com os atrasados
  /// primeiro. A chave é só desta lista: ao marcar como pago, a linha sai daqui
  /// e continua em Entradas ou Despesas.
  Widget _listaAbertos(List<LancamentoModel> abertos) {
    String chave(LancamentoModel l) => 'aberto-${l.chave}';
    return ListCard(
      rows: [
        for (final l in abertos)
          if (l.isFatura) _linhaFatura(l, chave(l)) else LancRow(
            lancamento: l,
            onTap: (linha) => LancamentoAcoes.menu(context, l, origem: linha),
            onLongPress: (linha) => LancamentoAcoes.menu(context, l, origem: linha),
            onPagar: () => LancamentoAcoes.marcarPago(context, l, true, linha: chave(l)),
          ),
      ],
      chaves: [for (final l in abertos) chave(l)],
    );
  }

  /// A fatura inteira numa linha: tocar abre as compras.
  Widget _linhaFatura(LancamentoModel l, String chave) {
    final cartao = CartaoService.porId(l.cartaoId);
    final mes = DateTime(l.data.year, l.data.month);
    final fatura = cartao == null ? null : Fatura(cartao, mes, l.comprasDaFatura!);
    return LancRow(
      lancamento: l,
      onTap: (_) => LancamentoAcoes.verFatura(context, l),
      onPagar: fatura == null || fatura.aPagar == 0
          ? null
          : () => LancamentoAcoes.pagarFatura(context, fatura, linha: chave),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        LancamentoService.revisao,
        LancamentoService.falha,
        CartaoService.revisao,
        MetaService.revisao,
        MetaService.falha,
        AuthService.usuarioRevisao,
      ]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final c = context.fin;
    final mes = Relogio.inicioDoMes;
    final carregado = LancamentoService.carregado;
    final falha = LancamentoService.falha.value;
    final falhaMetas = MetaService.falha.value;
    final doMes = LancamentoService.getAll()
        .where((l) => Fmt.mesmoMes(l.data, mes))
        .toList();
    final despesas = doMes.where((l) => !l.isReceita).toList();
    final receitas = doMes.where((l) => l.isReceita).toList();

    final previsao = Previsao.atual();
    final abertos = LancamentoModel.juntarFaturas(LancamentoService.emAberto);
    final metas = MetaService.metas;
    final metaDestaque = metas.isEmpty
        ? null
        : metas.firstWhere((m) => !m.concluida, orElse: () => metas.first);

    final primeiroNome = AuthService.primeiroNome;

    return FinScaffold(
      safeBottom: false,
      body: CarpaRefresh(
        onRefresh: _recarregar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            // Barra superior: koi + FinUp + avatar (abre o Perfil)
            SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.only(left: 18, right: 16),
                child: Row(
                  children: [
                    const ImagemDoTema(
                      claro: 'assets/images/koi_light.png',
                      escuro: 'assets/images/koi_dark.png',
                      width: 54,
                      height: 25,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'FinUp',
                        style: FinType.titleL.copyWith(
                          color: c.text,
                          fontWeight: FontWeight.w700,
                          shadows: FinFx.emboss(c),
                        ),
                      ),
                    ),
                    Hero(
                      tag: FinAvatar.heroi,
                      child: FinAvatar(
                        iniciais: AuthService.iniciais,
                        onTap: _abrirPerfil,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    primeiroNome.isEmpty ? _saudacao : '$_saudacao, $primeiroNome',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FinType.headlineS.copyWith(color: c.text, shadows: FinFx.emboss(c)),
                  ),
                  const SizedBox(height: 18),
                  if (carregado)
                    SaldoCard(previsao: previsao, hoje: Relogio.hoje)
                  else if (falha != null)
                    AvisoFalha(falha: falha, tentarDeNovo: _recarregar)
                  else
                    const CarregandoMais(),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Builder(
                          builder: (botao) => FinButton(
                            label: 'Receita',
                            icon: Icons.add,
                            expand: true,
                            onPressed: () => LancamentoAcoes.novo(
                              context,
                              TipoLancamento.receita,
                              origem: botao,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Builder(
                          builder: (botao) => FinButton(
                            label: 'Despesa',
                            icon: Icons.remove,
                            kind: FinButtonKind.coral,
                            expand: true,
                            onPressed: () => LancamentoAcoes.novo(
                              context,
                              TipoLancamento.despesa,
                              origem: botao,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (carregado && abertos.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    SectionHead(
                      title: 'Em aberto',
                      action: abertos.length <= _abertosVisiveis
                          ? null
                          : (_todosAbertos ? 'Ver menos' : 'Ver todos (${abertos.length})'),
                      onAction: () => setState(() => _todosAbertos = !_todosAbertos),
                    ),
                    const SizedBox(height: 10),
                    _listaAbertos(
                      _todosAbertos ? abertos : abertos.take(_abertosVisiveis).toList(),
                    ),
                  ],
                  if (carregado && CartaoService.ativos.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    SectionHead(
                      title: 'Cartões',
                      action: 'Ver todos',
                      onAction: () => Navigator.pushNamed(context, AppRoutes.cartoes),
                    ),
                    const SizedBox(height: 10),
                    CartoesDaInicio(
                      aoAbrir: (x) => FaturaScreen.abrir(context, x, faturaEmDestaque(x).mes),
                    ),
                  ],
                  if (carregado && previsao.proximos.any((m) => m.itens.isNotEmpty)) ...[
                    const SizedBox(height: 26),
                    ProximosMeses(meses: previsao.proximos),
                  ],
                  if (carregado) ...[
                    const SizedBox(height: 26),
                    SectionHead(
                      title: 'Para onde foi o dinheiro',
                      action: 'Ver despesas',
                      onAction: () => _irParaAba(Abas.despesas),
                    ),
                    const SizedBox(height: 10),
                    if (despesas.isEmpty)
                      const EmptyCard(
                        icon: Icons.receipt_long,
                        texto: 'Nenhuma despesa neste mês.',
                      )
                    else
                      CategoriasCard(lancamentos: despesas, tone: FinTone.coral),
                    const SizedBox(height: 24),
                    SectionHead(
                      title: 'De onde veio',
                      action: 'Ver entradas',
                      onAction: () => _irParaAba(Abas.entradas),
                    ),
                    const SizedBox(height: 10),
                    if (receitas.isEmpty)
                      const EmptyCard(
                        icon: Icons.savings,
                        texto: 'Nenhuma entrada neste mês.',
                      )
                    else
                      CategoriasCard(lancamentos: receitas, tone: FinTone.primary),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FinButton.text(
                        label: 'Comparar períodos',
                        icon: Icons.bar_chart,
                        onPressed: () => Navigator.pushNamed(context, AppRoutes.relatorios),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SectionHead(
                    title: 'Metas',
                    action: 'Ver todas',
                    onAction: () => _irParaAba(Abas.metas),
                  ),
                  const SizedBox(height: 10),
                  if (!MetaService.carregado && falhaMetas == null)
                    const CarregandoMais()
                  // Sem conexão, o aviso do saldo já basta: não repete aqui.
                  else if (!MetaService.carregado)
                    const EmptyCard(
                      icon: Icons.cloud_off,
                      texto: 'Não foi possível carregar suas metas.',
                    )
                  else if (metaDestaque == null)
                    EmptyCard(
                      icon: Icons.flag,
                      texto: 'Você ainda não tem metas.',
                      acao: FinButton.text(
                        label: 'Criar meta',
                        icon: Icons.add,
                        onPressed: () => _irParaAba(Abas.metas),
                      ),
                    )
                  else
                    MetaCard(
                      key: ValueKey(metaDestaque.id),
                      meta: metaDestaque,
                      compact: true,
                      onTap: () => _irParaAba(Abas.metas),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
