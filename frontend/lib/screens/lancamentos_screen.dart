import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';
import '../core/relogio.dart';
import '../models/lancamento_model.dart';
import '../services/consulta_lancamentos.dart';
import '../services/lancamento_service.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/carpa.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_movimento.dart';
import '../widgets/fin_surface.dart';
import '../widgets/lancamento_acoes.dart';

/// Entradas OU Despesas, conforme [tipo], filtradas por mês.
class LancamentosScreen extends StatefulWidget {
  final TipoLancamento tipo;

  const LancamentosScreen({super.key, required this.tipo});

  @override
  State<LancamentosScreen> createState() => _LancamentosScreenState();
}

class _LancamentosScreenState extends State<LancamentosScreen> {
  /// Mês exibido; `null` = todos os meses.
  DateTime? _mes = Relogio.inicioDoMes;

  /// Mês atual na última vez que a tela conferiu (ver [_acompanharMes]).
  DateTime _mesAtual = Relogio.inicioDoMes;

  bool get _isReceita => widget.tipo == TipoLancamento.receita;
  FinTone get _tone => _isReceita ? FinTone.primary : FinTone.coral;

  /// Meses anteriores ao atual e "Tudo" não estão no cache: são buscados
  /// página por página, com os totais calculados pela API.
  ConsultaLancamentos? _consulta;

  /// Linhas montadas por vez quando o mês está no cache. O mês corrente de
  /// quem lança muito pode ter milhares de itens; montar todos de uma vez
  /// atrasava a abertura do app, já que esta aba fica viva desde o início.
  static const _lote = 30;
  int _visiveis = _lote;

  void _definirMes(DateTime? mes) {
    _consulta?.dispose();
    _consulta = (mes != null && LancamentoService.cobre(mes))
        ? null
        : ConsultaLancamentos(
            tipo: widget.tipo,
            de: mes,
            // "Tudo" para no mês atual: as parcelas dos próximos meses ainda não
            // foram gastas e ficam no seu mês.
            ate: mes == null ? Relogio.fimDoMes : DateTime(mes.year, mes.month + 1, 0),
          );
    _mes = mes;
    _visiveis = _lote;
  }

  /// O mês virou com o app aberto: quem estava no mês atual passa para o novo,
  /// e um mês que saiu do cache passa a ser buscado na API. Antes a tela
  /// continuava no mês antigo e mostrava R$ 0,00.
  void _acompanharMes() {
    final inicio = Relogio.inicioDoMes;
    final virou = inicio != _mesAtual;
    final estavaNoAtual = _mes == _mesAtual;
    _mesAtual = inicio;
    if (virou && estavaNoAtual) {
      setState(() => _definirMes(inicio));
    } else if ((virou && _mes == null) ||
        (_consulta == null && !LancamentoService.cobre(_mes!))) {
      setState(() => _definirMes(_mes));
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

  Future<void> _escolherMes() async {
    final agora = Relogio.agora();
    final opcoes = <DateTime>{
      for (var i = 0; i < 12; i++) DateTime(agora.year, agora.month - i),
      ...LancamentoService.meses,
      for (final l in LancamentoService.getAll()) DateTime(l.data.year, l.data.month),
    }.toList()
      ..sort((a, b) => b.compareTo(a));

    Object marcado = _mes ?? 'tudo';
    var fechando = false;
    final escolhido = await showFinSheet<Object>(
      context: context,
      builder: (ctx, setSheet) {
        final c = ctx.fin;

        // Mostra o chip marcado por um instante antes de fechar.
        Future<void> escolher(Object opcao) async {
          if (fechando) return;
          fechando = true;
          setSheet(() => marcado = opcao);
          await Future<void>.delayed(Movimento.de(ctx, Movimento.verEscolha));
          if (ctx.mounted) Navigator.pop(ctx, opcao);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Escolha o mês',
              style: FinType.titleL.copyWith(color: c.text, shadows: FinFx.emboss(c)),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 12,
              children: [
                EmSequencia(
                  indice: 0,
                  child: FinChip(
                    label: 'Tudo',
                    selected: marcado == 'tudo',
                    onTap: () => escolher('tudo'),
                  ),
                ),
                for (final (i, m) in opcoes.indexed)
                  EmSequencia(
                    indice: i + 1,
                    child: FinChip(
                      label: Fmt.mesAno(m),
                      selected: marcado == m,
                      onTap: () => escolher(m),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
    if (escolhido == null || !mounted) return;
    setState(() => _definirMes(escolhido is DateTime ? escolhido : null));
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
    final double total;
    final double emAberto;
    final int quantidade;
    if (consulta == null) {
      final todos = _isReceita ? LancamentoService.getReceitas() : LancamentoService.getDespesas();
      lista = todos.where((l) => Fmt.mesmoMes(l.data, _mes!)).toList();
      total = lista.fold<double>(0, (s, l) => s + l.valor);
      emAberto = lista.where((l) => !l.pago).fold<double>(0, (s, l) => s + l.valor);
      quantidade = lista.length;
    } else {
      lista = consulta.itens;
      total = _isReceita ? consulta.receitas : consulta.despesas;
      emAberto = _isReceita ? consulta.receitasAbertas : consulta.despesasAbertas;
      quantidade = consulta.total;
    }
    final erro = consulta != null
        ? (lista.isEmpty ? consulta.erro : null)
        : (LancamentoService.carregado ? null : LancamentoService.falha.value);
    final aguardando = erro == null &&
        (consulta != null ? !consulta.pronta : !LancamentoService.carregado);
    // Sem os dados, um traço: R$ 0,00 pareceria o total de verdade.
    final semTotais = aguardando || erro != null;
    final temMais = consulta != null ? consulta.temMais : lista.length > _visiveis;
    final linhas = consulta != null ? lista : lista.take(_visiveis);
    final inclui = semTotais
        ? null
        : Fmt.incluiEmAberto(
            aPagar: _isReceita ? 0 : emAberto,
            aReceber: _isReceita ? emAberto : 0,
          );
    final periodo = _mes == null ? 'no total' : 'em ${Fmt.meses[_mes!.month - 1]}';

    return FinScaffold(
      safeBottom: false,
      floatingActionButton: FinFab(
        label: _isReceita ? 'Nova receita' : 'Nova despesa',
        tone: _tone,
        onTap: (botao) => LancamentoAcoes.novo(
          context,
          widget.tipo,
          acimaDoFab: true,
          origem: botao,
        ),
      ),
      body: CarpaRefresh(
        onRefresh: _recarregar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 110),
          children: [
            FinTopBar(
              title: _isReceita ? 'Entradas' : 'Despesas',
              actions: [MonthChip(mes: _mes, onTap: _escolherMes)],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FinGradCard(
                    tone: _tone,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _isReceita ? 'Total recebido $periodo' : 'Total gasto $periodo',
                          style: FinType.bodyM.copyWith(
                            color: const Color(0xffEEF4FF),
                            shadows: FinFx.textOnColor(0.45),
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: ContaValor(
                            valor: total,
                            formato: (v) => semTotais ? '—' : Fmt.brl(v),
                            style: FinType.displayS.copyWith(
                              color: Colors.white,
                              shadows: FinFx.textOnColor(0.3),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          semTotais
                              ? (aguardando ? 'Carregando…' : 'Não foi possível carregar')
                              : '$quantidade ${quantidade == 1 ? 'lançamento' : 'lançamentos'}',
                          style: FinType.bodyS.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                        if (inclui != null)
                          Text(
                            inclui,
                            style: FinType.bodyS.copyWith(
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_mes == null && LancamentoService.temFuturos) ...[
                    const SizedBox(height: 10),
                    const AvisoFuturos(),
                  ],
                  const SizedBox(height: 24),
                  if (aguardando)
                    const CarregandoMais()
                  else if (erro != null)
                    AvisoFalha(falha: erro, tentarDeNovo: _recarregar)
                  else if (lista.isEmpty)
                    EmptyCard(
                      icon: _isReceita ? Icons.savings : Icons.receipt_long,
                      texto: _isReceita
                          ? 'Nenhuma receita neste período.\nToque em “Nova receita” para adicionar.'
                          : 'Nenhuma despesa neste período.\nToque em “Nova despesa” para adicionar.',
                    )
                  else ...[
                    const SectionHead(title: 'Por categoria'),
                    const SizedBox(height: 10),
                    if (consulta == null)
                      CategoriasCard(lancamentos: lista, tone: _tone)
                    else
                      CategoriasCard.totais(
                        totais: _isReceita ? consulta.categoriasReceita : consulta.categoriasDespesa,
                        tone: _tone,
                      ),
                    const SizedBox(height: 24),
                    SectionHead(
                      title: 'Lançamentos',
                      trailing: Text(
                        'Toque e segure para editar',
                        style: FinType.bodyS.copyWith(color: c.textVar),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ListCard(
                      rows: [
                        for (final l in linhas)
                          LancRow(
                            lancamento: l,
                            onTap: (linha) => LancamentoAcoes.menu(context, l, origem: linha),
                            onLongPress: (linha) =>
                                LancamentoAcoes.menu(context, l, origem: linha),
                            onPagar: () =>
                                LancamentoAcoes.marcarPago(context, l, true, acimaDoFab: true),
                          ),
                      ],
                      chaves: [for (final l in linhas) l.chave],
                    ),
                    // Próxima página quando o fim da lista aparece
                    if (temMais)
                      CarregandoMais(
                        key: ValueKey(consulta?.itens.length ?? _visiveis),
                        aoAparecer: consulta != null
                            ? consulta.carregarMais
                            : () => setState(() => _visiveis += _lote),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
