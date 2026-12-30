import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/lancamento_model.dart';
import '../services/api_client.dart';
import '../services/cartao_service.dart';
import '../services/lancamento_service.dart';
import '../services/relatorio.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/carpa.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_surface.dart';
import '../widgets/grafico_meses.dart';

/// Relatórios: quanto entrou, saiu e sobrou num período, a comparação com o
/// anterior e a evolução de cada categoria.
class RelatoriosScreen extends StatefulWidget {
  const RelatoriosScreen({super.key});

  @override
  State<RelatoriosScreen> createState() => _RelatoriosScreenState();
}

class _RelatoriosScreenState extends State<RelatoriosScreen> {
  static final _primeiroDia = DateTime(2020);

  PeriodoRelatorio _periodo = PeriodoRelatorio.de(TipoPeriodo.mes, Relogio.hoje);
  TipoLancamento _tipo = TipoLancamento.despesa;
  Relatorio? _relatorio;
  ApiException? _falha;
  int _busca = 0;

  @override
  void initState() {
    super.initState();
    LancamentoService.revisao.addListener(_recarregar);
    _carregar().catchError((_) {});
  }

  @override
  void dispose() {
    LancamentoService.revisao.removeListener(_recarregar);
    super.dispose();
  }

  Future<void> _carregar() async {
    final busca = ++_busca;
    try {
      final r = await Relatorio.buscar(_periodo);
      if (!mounted || busca != _busca) return;
      setState(() {
        _relatorio = r;
        _falha = null;
      });
    } catch (e) {
      if (!mounted || busca != _busca) return;
      setState(() => _falha =
          e is ApiException ? e : ApiException('Não foi possível carregar o relatório.'));
      rethrow;
    }
  }

  /// Um lançamento mudou: atualiza sem tirar da tela o que já está nela.
  void _recarregar() {
    _periodo = _periodo.atualizado();
    _carregar().catchError((_) {});
  }

  Future<void> _puxar() => recarregarComAviso(context, _carregar, temDados: () => _relatorio != null);

  void _mudar(PeriodoRelatorio p) {
    setState(() {
      _periodo = p;
      _relatorio = null;
      _falha = null;
    });
    _carregar().catchError((_) {});
  }

  /// Mantém a data que a pessoa via: de "Mês" em março para "Trimestre", mostra
  /// janeiro a março.
  void _mudarTipo(TipoPeriodo t) {
    if (t == _periodo.tipo) return;
    final hoje = Relogio.hoje;
    if (t == TipoPeriodo.livre) {
      return _mudar(PeriodoRelatorio.livre(
          _periodo.de, _periodo.ate.isAfter(hoje) ? hoje : _periodo.ate));
    }
    _mudar(PeriodoRelatorio.de(t, _periodo.ate));
  }

  Future<void> _escolherData({required bool inicio}) async {
    final d = await showDatePicker(
      context: context,
      initialDate: inicio ? _periodo.de : _periodo.ate,
      firstDate: _primeiroDia,
      lastDate: Relogio.fimDoMes,
    );
    if (d == null || !mounted) return;
    var de = inicio ? d : _periodo.de, ate = inicio ? _periodo.ate : d;
    // A outra ponta acompanha, em vez de um erro.
    if (de.isAfter(ate)) inicio ? ate = de : de = ate;
    const maximo = PeriodoRelatorio.maximoLivre;
    if (PeriodoRelatorio.livre(de, ate).quantosMeses > maximo) {
      inicio
          ? ate = DateTime(de.year, de.month + maximo, 0)
          : de = DateTime(ate.year, ate.month - maximo + 1);
      showFinSnack(context, 'O período vai até $maximo meses. Ajustamos a outra data.');
    }
    _mudar(PeriodoRelatorio.livre(de, ate));
  }

  @override
  Widget build(BuildContext context) {
    final r = _relatorio;
    return FinScaffold(
      body: CarpaRefresh(
        onRefresh: _puxar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const FinTopBar(title: 'Relatórios', lead: Icons.arrow_back),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  for (final t in TipoPeriodo.values) ...[
                    if (t != TipoPeriodo.values.first) const SizedBox(width: 8),
                    FinChip(
                      label: t.rotulo,
                      selected: _periodo.tipo == t,
                      onTap: () => _mudarTipo(t),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_periodo.tipo == TipoPeriodo.livre) _datas() else _navegacao(context),
                  const SizedBox(height: 14),
                  if (r == null && _falha != null)
                    AvisoFalha(falha: _falha!, tentarDeNovo: _puxar)
                  else if (r == null)
                    const CarregandoMais()
                  else
                    ..._conteudo(context, r),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _datas() {
    final de = FinPickerField(
      label: 'De',
      value: Fmt.dataCurta(_periodo.de),
      icon: Icons.calendar_today,
      onTap: () => _escolherData(inicio: true),
    );
    final ate = FinPickerField(
      label: 'Até',
      value: Fmt.dataCurta(_periodo.ate),
      icon: Icons.event,
      onTap: () => _escolherData(inicio: false),
    );
    return LayoutBuilder(
      builder: (context, box) {
        // Lado a lado só se a data couber numa linha; senão, uma embaixo da outra.
        if (box.maxWidth < 200 + 140 * MediaQuery.textScalerOf(context).scale(1)) {
          return Column(children: [de, const SizedBox(height: 12), ate]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Expanded(child: de), const SizedBox(width: 12), Expanded(child: ate)],
        );
      },
    );
  }

  Widget _navegacao(BuildContext context) {
    final c = context.fin;
    Widget seta(IconData icon, String tooltip, bool pode, int passo) => Opacity(
          opacity: pode ? 1 : 0.4,
          child: FinIconButton(
            icon: icon,
            tooltip: tooltip,
            onTap: pode ? () => _mudar(_periodo.mover(passo)) : null,
          ),
        );
    return Row(
      children: [
        seta(Icons.chevron_left, 'Período anterior', _periodo.de.isAfter(_primeiroDia), -1),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            children: [
              Text(
                _maiuscula(_periodo.rotulo),
                textAlign: TextAlign.center,
                style: FinType.titleS.copyWith(color: c.text),
              ),
              if (_periodo.fim != _periodo.ate)
                Text(
                  'até ${Fmt.meses[_periodo.ate.month - 1]}',
                  style: FinType.bodyS.copyWith(color: c.textVar),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        seta(Icons.chevron_right, 'Próximo período', _periodo.temProximo, 1),
      ],
    );
  }

  static String _maiuscula(String s) => s[0].toUpperCase() + s.substring(1);

  List<Widget> _conteudo(BuildContext context, Relatorio r) {
    final c = context.fin;
    final nota = FinType.bodyS.copyWith(color: c.textVar);
    final receitas = SerieMeses('Entradas', FinTone.primary, r.serie(TipoLancamento.receita));
    final despesas = SerieMeses('Saídas', FinTone.coral, r.serie(TipoLancamento.despesa));
    final temGrafico = r.meses.length > 1 &&
        [...receitas.valores, ...despesas.valores].any((v) => v > 0);
    final inclui = Fmt.incluiEmAberto(
      aPagar: r.aberto(TipoLancamento.despesa),
      aReceber: r.aberto(TipoLancamento.receita),
    );
    final receita = _tipo == TipoLancamento.receita;
    final categorias = r.categorias(_tipo);
    final total = r.total(_tipo);
    final pct = Fmt.percentuais([for (final x in categorias) x.valor]);

    return [
      if (r.vazio)
        const EmptyCard(icon: Icons.bar_chart, texto: 'Nenhum lançamento neste período.')
      else
        _Resumo(relatorio: r),
      const SizedBox(height: 10),
      if (inclui != null) Text('$inclui.', style: nota),
      if (_periodo.emAndamento && r.temAnterior && !r.vazio)
        Text(
          '${Fmt.nomeMes(_periodo.ate)} ainda não terminou, então a comparação pode mudar.',
          style: nota,
        ),
      if (CartaoService.cartoes.isNotEmpty)
        Text('Compras no cartão contam no mês em que a fatura vence.', style: nota),
      if (temGrafico) ...[
        const SizedBox(height: 22),
        SectionHead(
          title: 'Evolução',
          action: 'Mês a mês',
          onAction: () => _mesAMes(context, r),
        ),
        const SizedBox(height: 10),
        FinSurface.convex(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: GraficoMeses(
            key: ValueKey(r),
            meses: r.meses,
            series: [receitas, despesas],
            destaque: _periodo.contem,
          ),
        ),
      ],
      if (!r.vazio) ...[
        const SizedBox(height: 26),
        const SectionHead(title: 'Por categoria'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final (t, rotulo) in [
              (TipoLancamento.despesa, 'Despesas'),
              (TipoLancamento.receita, 'Receitas'),
            ])
              FinChip(label: rotulo, selected: _tipo == t, onTap: () => setState(() => _tipo = t)),
          ],
        ),
        const SizedBox(height: 14),
        if (categorias.isEmpty)
          EmptyCard(
            icon: receita ? Icons.savings : Icons.receipt_long,
            texto: 'Nenhuma ${receita ? 'receita' : 'despesa'} neste período.',
          )
        else
          ListCard(
            inset: 66,
            rows: [
              for (var i = 0; i < categorias.length; i++)
                InkWell(
                  onTap: () => _detalhe(context, r, categorias[i], _tipo),
                  child: CatRow(
                    categoria: categorias[i].nome,
                    valor: categorias[i].valor,
                    total: total,
                    tone: receita ? FinTone.primary : FinTone.coral,
                    percentual: pct[i],
                    detalhe: r.temAnterior
                        ? _Variacao(
                            valor: categorias[i].valor,
                            antes: categorias[i].antes,
                            maisEBom: receita,
                          )
                        : null,
                  ),
                ),
            ],
          ),
        const SizedBox(height: 10),
        if (categorias.isNotEmpty)
          Text('Toque em uma categoria para ver como ela muda a cada mês.', style: nota),
      ],
    ];
  }

  /// A evolução de uma categoria.
  static Future<void> _detalhe(
    BuildContext context,
    Relatorio r,
    CategoriaNoPeriodo x,
    TipoLancamento tipo,
  ) {
    final receita = tipo == TipoLancamento.receita;
    final serie = SerieMeses(x.nome, receita ? FinTone.primary : FinTone.coral,
        r.serie(tipo, categoria: x.nome));
    final meses = r.periodo.mesesInteiros;
    return showFinSheet<void>(
      context: context,
      builder: (ctx, _) {
        final c = ctx.fin;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Emblem.categoria(x.nome, size: 42),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(x.nome, style: FinType.titleL.copyWith(color: c.text)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _Linha(_maiuscula(r.periodo.rotulo), Fmt.brl(x.valor), forte: true),
            if (r.temAnterior) ...[
              _Linha(_maiuscula(r.periodo.rotuloAnterior), Fmt.brl(x.antes)),
              _Variacao(valor: x.valor, antes: x.antes, maisEBom: receita),
            ],
            if (meses != null && meses > 1) ...[
              const SizedBox(height: 6),
              _Linha('Média por mês', Fmt.brl(x.valor / meses)),
            ],
            if (r.meses.length > 1) ...[
              const SizedBox(height: 18),
              GraficoMeses(meses: r.meses, series: [serie], destaque: r.periodo.contem),
              const SizedBox(height: 14),
              const Groove(inset: 0),
              const SizedBox(height: 8),
              for (var i = r.meses.length - 1; i >= 0; i--)
                _Linha(_maiuscula(PeriodoRelatorio.rotular(
                    r.meses[i], DateTime(r.meses[i].year, r.meses[i].month + 1, 0))),
                    Fmt.brl(serie.valores[i])),
            ],
          ],
        );
      },
    );
  }

  /// Os números do gráfico em lista.
  static Future<void> _mesAMes(BuildContext context, Relatorio r) {
    final entradas = r.serie(TipoLancamento.receita), saidas = r.serie(TipoLancamento.despesa);
    return showFinSheet<void>(
      context: context,
      builder: (ctx, _) {
        final c = ctx.fin;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Mês a mês', style: FinType.titleL.copyWith(color: c.text)),
            for (var i = r.meses.length - 1; i >= 0; i--) ...[
              const SizedBox(height: 14),
              Text(
                '${Fmt.nomeMes(r.meses[i])} de ${r.meses[i].year}',
                style: FinType.titleS.copyWith(color: c.text),
              ),
              _Linha('Entradas', Fmt.brl(entradas[i])),
              _Linha('Saídas', Fmt.brl(saidas[i])),
              _Linha(entradas[i] >= saidas[i] ? 'Sobrou' : 'Faltou',
                  Fmt.brl((entradas[i] - saidas[i]).abs()), forte: true),
            ],
          ],
        );
      },
    );
  }
}

/// Entradas, saídas e o que sobrou, cada um com a comparação.
class _Resumo extends StatelessWidget {
  final Relatorio relatorio;

  const _Resumo({required this.relatorio});

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final r = relatorio;
    Widget item(String rotulo, double valor, double antes,
            {required bool maisEBom, required Color cor, bool percentual = true}) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Linha(rotulo, Fmt.brl(valor.abs()), forte: true, cor: cor),
            if (r.temAnterior)
              _Variacao(valor: valor, antes: antes, maisEBom: maisEBom, percentual: percentual),
          ],
        );
    return FinSurface.convex(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          item('Entradas', r.total(TipoLancamento.receita), r.totalAntes(TipoLancamento.receita),
              maisEBom: true, cor: c.income),
          const SizedBox(height: 10),
          item('Saídas', r.total(TipoLancamento.despesa), r.totalAntes(TipoLancamento.despesa),
              maisEBom: false, cor: c.expense),
          const SizedBox(height: 10),
          const Groove(inset: 0),
          const SizedBox(height: 10),
          // Com valores negativos, uma porcentagem não diz nada.
          item(r.sobrou < 0 ? 'Faltou' : 'Sobrou', r.sobrou, r.sobrouAntes,
              maisEBom: true, cor: r.sobrou < 0 ? c.expense : c.text, percentual: false),
          const SizedBox(height: 12),
          Text(
            r.temAnterior
                ? 'Comparado com ${r.periodo.rotuloAnterior}'
                : 'Sem lançamentos em ${r.periodo.rotuloAnterior} para comparar.',
            style: FinType.bodyS.copyWith(color: c.textVar),
          ),
        ],
      ),
    );
  }
}

/// "↑ R$ 200,00 a mais (+12%)". A cor da seta diz se é bom; o texto, para onde foi.
class _Variacao extends StatelessWidget {
  final double valor;
  final double antes;
  final bool maisEBom;
  final bool percentual;

  const _Variacao({
    required this.valor,
    required this.antes,
    required this.maisEBom,
    this.percentual = true,
  });

  static String _porcento(double v) {
    final p = v.abs().round();
    return '${v < 0 ? '−' : '+'}${p == 0 ? '<1' : p}%';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final dif = Fmt.centavos(valor - antes);
    final texto = dif == 0
        ? 'Igual ao período anterior'
        : percentual && antes == 0
            ? 'Nada no período anterior'
            : '${Fmt.brl(dif.abs())} a ${dif > 0 ? 'mais' : 'menos'}'
                '${percentual ? ' (${_porcento(dif / antes * 100)})' : ''}';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dif != 0) ...[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              dif > 0 ? Icons.arrow_upward : Icons.arrow_downward,
              size: 15,
              color: (dif > 0) == maisEBom ? c.done : c.expense,
            ),
          ),
          const SizedBox(width: 4),
        ],
        Expanded(child: Text(texto, style: FinType.bodyS.copyWith(color: c.textVar))),
      ],
    );
  }
}

/// Rótulo e valor; com fonte grande, o valor desce em vez de estourar.
class _Linha extends StatelessWidget {
  final String rotulo;
  final String valor;
  final bool forte;
  final Color? cor;

  const _Linha(this.rotulo, this.valor, {this.forte = false, this.cor});

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(
            rotulo,
            style: FinType.bodyL.copyWith(
              color: forte ? c.text : c.textVar,
              fontWeight: forte ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          Text(
            valor,
            style: FinType.bodyL.copyWith(
              color: cor ?? c.text,
              fontWeight: forte ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
