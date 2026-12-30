import 'package:flutter/material.dart';

import '../core/app_routes.dart';
import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/lancamento_model.dart';
import '../services/consulta_lancamentos.dart';
import '../services/lancamento_service.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/carpa.dart';
import '../widgets/exportar_lancamentos.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_movimento.dart';
import '../widgets/fin_surface.dart';
import '../widgets/lancamento_acoes.dart';

class HistoricoScreen extends StatefulWidget {
  const HistoricoScreen({super.key});

  @override
  State<HistoricoScreen> createState() => _HistoricoScreenState();
}

class _HistoricoScreenState extends State<HistoricoScreen> {
  int _filtro = 0;

  static const _filtros = ['Este mês', '3 meses', '6 meses', 'Tudo'];

  /// Filtros além de "Este mês" não estão no cache: são buscados página por
  /// página, com os totais do período inteiro calculados pela API.
  ConsultaLancamentos? _consulta;

  DateTime? _inicioDoFiltro(int filtro) {
    final agora = Relogio.agora();
    switch (filtro) {
      case 1:
        return DateTime(agora.year, agora.month - 2, 1);
      case 2:
        return DateTime(agora.year, agora.month - 5, 1);
      default:
        return null;
    }
  }

  void _escolherFiltro(int i) {
    if (i == _filtro) return;
    setState(() => _aplicarFiltro(i));
  }

  /// Os períodos vão até o fim do mês atual, como "Este mês": as parcelas dos
  /// próximos meses ainda não foram gastas e inflavam os totais.
  void _aplicarFiltro(int i) {
    _consulta?.dispose();
    _consulta =
        i == 0 ? null : ConsultaLancamentos(de: _inicioDoFiltro(i), ate: Relogio.fimDoMes);
    _filtro = i;
  }

  /// O mês virou com o app aberto: refaz o período do filtro.
  void _acompanharMes() {
    if (_consulta != null && _consulta!.ate != Relogio.fimDoMes) {
      setState(() => _aplicarFiltro(_filtro));
    }
  }

  @override
  void initState() {
    super.initState();
    LancamentoService.revisao.addListener(_acompanharMes);
  }

  @override
  void dispose() {
    LancamentoService.revisao.removeListener(_acompanharMes);
    _consulta?.dispose();
    super.dispose();
  }

  Future<void> _recarregar() {
    final consulta = _consulta;
    return recarregarComAviso(
      context,
      consulta?.recarregarOuFalhar ?? () => LancamentoService.carregar(force: true),
      temDados: () => consulta?.itens.isNotEmpty ?? LancamentoService.carregado,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([LancamentoService.revisao, LancamentoService.falha, _consulta]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final c = context.fin;
    final consulta = _consulta;
    final List<LancamentoModel> lista;
    final double entradas, saidas, aReceber, aPagar;
    final int quantidade;
    if (consulta == null) {
      final agora = Relogio.agora();
      lista = LancamentoService.getAll().where((l) => Fmt.mesmoMes(l.data, agora)).toList();
      entradas = lista.where((l) => l.isReceita).fold<double>(0, (s, l) => s + l.valor);
      saidas = lista.where((l) => !l.isReceita).fold<double>(0, (s, l) => s + l.valor);
      final abertos = lista.where((l) => !l.pago);
      aReceber = abertos.where((l) => l.isReceita).fold<double>(0, (s, l) => s + l.valor);
      aPagar = abertos.where((l) => !l.isReceita).fold<double>(0, (s, l) => s + l.valor);
      quantidade = lista.length;
    } else {
      lista = consulta.itens;
      entradas = consulta.receitas;
      saidas = consulta.despesas;
      aReceber = consulta.receitasAbertas;
      aPagar = consulta.despesasAbertas;
      quantidade = consulta.total;
    }
    final erro = consulta != null
        ? (lista.isEmpty ? consulta.erro : null)
        : (LancamentoService.carregado ? null : LancamentoService.falha.value);
    final aguardando = erro == null &&
        (consulta != null ? !consulta.pronta : !LancamentoService.carregado);
    // Sem os dados, um traço: R$ 0,00 pareceria o total de verdade.
    final semTotais = aguardando || erro != null;
    final temMais = consulta != null && consulta.temMais;
    final inclui =
        semTotais ? null : Fmt.incluiEmAberto(aPagar: aPagar, aReceber: aReceber);

    // Agrupa por dia (a lista já vem do mais recente para o mais antigo).
    final grupos = <DateTime, List<LancamentoModel>>{};
    for (final l in lista) {
      grupos.putIfAbsent(DateTime(l.data.year, l.data.month, l.data.day), () => []).add(l);
    }

    final dias = grupos.entries.toList();
    final cabecalho = <Widget>[
      FinTopBar(
        title: 'Histórico',
        actions: [
          FinIconButton(
            icon: Icons.search,
            tooltip: 'Buscar',
            onTap: () => Navigator.pushNamed(context, AppRoutes.busca),
          ),
          FinIconButton(
            icon: Icons.bar_chart,
            tooltip: 'Relatórios',
            onTap: () => Navigator.pushNamed(context, AppRoutes.relatorios),
          ),
          FinIconButton(
            icon: Icons.file_download_outlined,
            tooltip: 'Exportar',
            onTap: () => ExportarLancamentos.abrir(context),
          ),
        ],
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
        clipBehavior: Clip.none,
        child: Row(
          children: [
            for (var i = 0; i < _filtros.length; i++) ...[
              FinChip(
                label: _filtros[i],
                selected: _filtro == i,
                onTap: () => _escolherFiltro(i),
              ),
              if (i < _filtros.length - 1) const SizedBox(width: 8),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FinSurface.convex(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  Expanded(
                    child: _Resumo(
                      label: 'Entradas',
                      valor: semTotais ? null : entradas,
                      sinal: '+',
                      cor: c.income,
                      icon: Icons.arrow_downward,
                      tone: FinTone.primary,
                    ),
                  ),
                  Row(
                    children: [
                      Container(width: 1, height: 40, color: c.outlineVar),
                      Container(
                        width: 1,
                        height: 40,
                        color: c
                            .corEntre(Colors.white, const Color(0xff2B3B5E))
                            .withValues(alpha: 0.9),
                      ),
                    ],
                  ),
                  Expanded(
                    child: _Resumo(
                      label: 'Saídas',
                      valor: semTotais ? null : saidas,
                      sinal: '−',
                      cor: c.expense,
                      icon: Icons.arrow_upward,
                      tone: FinTone.coral,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (inclui != null)
              Text(inclui, style: FinType.bodyS.copyWith(color: c.textVar)),
            if (consulta != null && LancamentoService.temFuturos) const AvisoFuturos(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                semTotais
                    ? (aguardando ? 'Carregando…' : 'Lançamentos')
                    : Fmt.lancamentos(quantidade),
                style: FinType.titleM.copyWith(color: c.text, shadows: FinFx.emboss(c)),
              ),
            ),
          ],
        ),
      ),
    ];

    return FinScaffold(
      safeBottom: false,
      body: CarpaRefresh(
        onRefresh: _recarregar,
        // Lista sob demanda (ListView.builder): só monta os grupos de dias que
        // aparecem na tela. Antes, com o filtro "Tudo", todos os lançamentos eram
        // montados de uma vez e a tela travava com milhares de itens (DEF-08).
        // Nos períodos longos, a próxima página só é buscada quando o fim da
        // lista aparece (CarregandoMais).
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 28),
          itemCount: cabecalho.length +
              (lista.isEmpty ? 1 : dias.length + (temMais ? 1 : 0)),
          itemBuilder: (context, i) {
            // Fica vivo ao rolar, para os totais não recontarem na volta.
            if (i < cabecalho.length) return _ManterVivo(child: cabecalho[i]);
            if (aguardando) return const CarregandoMais();
            if (erro != null) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                child: AvisoFalha(falha: erro, tentarDeNovo: _recarregar),
              );
            }
            if (lista.isNotEmpty && i == cabecalho.length + dias.length) {
              return CarregandoMais(
                key: ValueKey(lista.length),
                aoAparecer: consulta?.carregarMais,
              );
            }
            if (lista.isEmpty) {
              return const Padding(
                padding: EdgeInsets.fromLTRB(18, 10, 18, 0),
                child: EmptyCard(
                  icon: Icons.history,
                  texto: 'Nenhum lançamento neste período.',
                ),
              );
            }
            final e = dias[i - cabecalho.length];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  Text(
                    Fmt.diaPorExtenso(e.key),
                    style: FinType.labelL.copyWith(color: c.textVar),
                  ),
                  const SizedBox(height: 8),
                  ListCard(
                    rows: [
                      for (final l in e.value)
                        LancRow(
                          lancamento: l,
                          subtitulo: l.categoria ?? 'Sem categoria',
                          onTap: (linha) => LancamentoAcoes.menu(context, l, origem: linha),
                          onLongPress: (linha) =>
                              LancamentoAcoes.menu(context, l, origem: linha),
                          onPagar: () => LancamentoAcoes.marcarPago(context, l, true),
                        ),
                    ],
                    chaves: [for (final l in e.value) l.chave],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Resumo extends StatelessWidget {
  final String label;

  /// `null` enquanto não há dados: mostra um traço.
  final double? valor;
  final String sinal;
  final Color cor;
  final IconData icon;
  final FinTone tone;

  const _Resumo({
    required this.label,
    required this.valor,
    required this.sinal,
    required this.cor,
    required this.icon,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 14),
      child: Row(
        children: [
          FinSurface.colored(
            tone: tone,
            width: 34,
            height: 34,
            depth: 3,
            borderRadius: BorderRadius.circular(17),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: FinType.bodyS.copyWith(color: c.textVar)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: ContaValor(
                    valor: valor ?? 0,
                    formato: (v) => valor == null ? '—' : '$sinal ${Fmt.brl(v)}',
                    style: FinType.titleS.copyWith(color: cor, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ManterVivo extends StatefulWidget {
  final Widget child;

  const _ManterVivo({required this.child});

  @override
  State<_ManterVivo> createState() => _ManterVivoState();
}

class _ManterVivoState extends State<_ManterVivo> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
