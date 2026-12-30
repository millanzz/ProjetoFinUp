import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/relogio.dart';
import '../services/api_client.dart';
import '../services/busca.dart';
import '../services/consulta_lancamentos.dart';
import '../services/exportacao.dart';
import '../services/relatorio.dart';
import 'aviso_falha.dart';
import 'campos_datas.dart';
import 'fin_controls.dart';
import 'fin_feedback.dart';
import 'fin_layout.dart';
import 'fin_movimento.dart';
import 'fin_surface.dart';

/// Folha "Exportar lançamentos": período, formato, prévia e o arquivo pronto.
class ExportarLancamentos extends StatefulWidget {
  /// Exporta só o que esta busca achou (até a pessoa trocar por um período).
  final Busca? busca;

  /// Contexto da tela, para o aviso depois que a folha fecha.
  final BuildContext tela;

  const ExportarLancamentos._({required this.tela, this.busca});

  static Future<void> abrir(BuildContext context, {Busca? busca}) => showFinSheet<void>(
        context: context,
        builder: (_, __) => ExportarLancamentos._(tela: context, busca: busca),
      );

  @override
  State<ExportarLancamentos> createState() => _ExportarLancamentosState();
}

class _ExportarLancamentosState extends State<ExportarLancamentos> {
  late Busca? _busca = widget.busca;
  Intervalo _intervalo = Intervalo.mes;
  DateTime _de = Relogio.inicioDoMes;
  DateTime _ate = Relogio.hoje;
  FormatoArquivo _formato = FormatoArquivo.planilha;

  /// Consulta do período escolhido (na busca, vale a lista dela).
  ConsultaLancamentos? _periodo;
  bool _gerando = false;
  bool _salvando = false;
  String? _erro;
  ArquivoExportado? _pronto;

  @override
  void initState() {
    super.initState();
    if (_busca == null) _consultar();
  }

  @override
  void dispose() {
    _periodo?.dispose();
    super.dispose();
  }

  ConsultaLancamentos? get _consulta => _busca == null ? _periodo : _busca!.lista;

  void _consultar() {
    final livre = _intervalo == Intervalo.datas;
    _periodo?.dispose();
    _periodo = ConsultaLancamentos(
      de: livre ? _de : _intervalo.inicio,
      ate: livre ? _ate : Relogio.fimDoMes,
    );
  }

  void _mudar(VoidCallback mudanca) => setState(() {
        mudanca();
        _erro = null;
        _consultar();
      });

  String get _titulo {
    if (_busca != null) return _busca!.filtroNaTela.titulo;
    if (_intervalo == Intervalo.datas) return PeriodoRelatorio.rotular(_de, _ate);
    final de = _intervalo.inicio;
    return de == null ? 'todo o período' : PeriodoRelatorio.rotular(de, Relogio.fimDoMes);
  }

  Future<void> _gerar() async {
    setState(() {
      _gerando = true;
      _erro = null;
    });
    try {
      final titulo = _titulo;
      final todos = await _consulta!.baixarTodos();
      final arquivo = await Exportacao.gerar(todos, _formato, titulo);
      if (!mounted) return;
      setState(() => _pronto = arquivo);
      // A folha pode estar rolada até o botão, com o título fora da tela.
      Scrollable.maybeOf(context)?.position.jumpTo(0);
    } catch (e) {
      if (mounted) {
        setState(() => _erro = e is ApiException ? e.message : 'Não foi possível gerar o arquivo.');
      }
    } finally {
      if (mounted) setState(() => _gerando = false);
    }
  }

  Future<void> _enviar(BuildContext botao) async {
    final caixa = botao.findRenderObject() as RenderBox?;
    final origem = caixa == null ? null : caixa.localToGlobal(Offset.zero) & caixa.size;
    setState(() => _erro = null);
    try {
      await SaidaArquivo.atual.enviar(_pronto!, origem);
    } catch (_) {
      if (mounted) setState(() => _erro = 'Não foi possível abrir a tela de compartilhar.');
    }
  }

  Future<void> _salvar() async {
    if (_salvando) return;
    _salvando = true;
    setState(() => _erro = null);
    try {
      final salvou = await SaidaArquivo.atual.salvar(_pronto!);
      if (!salvou || !mounted) return;
      Navigator.pop(context);
      if (widget.tela.mounted) showFinSnack(widget.tela, 'Arquivo salvo');
    } catch (_) {
      if (mounted) setState(() => _erro = 'Não foi possível salvar o arquivo.');
    } finally {
      _salvando = false;
    }
  }

  @override
  Widget build(BuildContext context) => _pronto != null
      ? _arquivoPronto(context, _pronto!)
      : ListenableBuilder(
          listenable: Listenable.merge([_consulta, _busca]),
          builder: (context, _) => _opcoes(context),
        );

  /// Os botões têm uma linha só: com fonte grande, o texto precisa ser curto.
  static bool _fonteGrande(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.4;

  Widget _avisoErro(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Semantics(
          liveRegion: true,
          child: Text(_erro!, style: FinType.bodyM.copyWith(color: context.fin.expense)),
        ),
      );

  Widget _opcoes(BuildContext context) {
    final c = context.fin;
    final consulta = _consulta;
    final pronta = consulta != null && consulta.pronta && !(_busca?.buscando ?? false);
    final falhou = pronta && consulta.erro != null && consulta.itens.isEmpty;
    final n = consulta?.total ?? 0;
    final secao = FinType.titleM.copyWith(color: c.text);
    final grande = _fonteGrande(context);
    final trocar =
        FinButton.text(label: 'Trocar', onPressed: () => _mudar(() => _busca = null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Exportar lançamentos', style: FinType.titleL.copyWith(color: c.text)),
        const SizedBox(height: 14),
        if (_busca != null)
          FinSurface.convex(
            depth: 5,
            padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
            child: Row(
              children: [
                if (!grande) ...[
                  Icon(Icons.search, size: 22, color: c.primary),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('B${_titulo.substring(1)}', style: secao),
                      Text('Só o que a busca achou',
                          style: FinType.bodyM.copyWith(color: c.textVar)),
                      if (grande) trocar,
                    ],
                  ),
                ),
                if (!grande) trocar,
              ],
            ),
          )
        else ...[
          Text('Período', style: secao),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final i in const [
                Intervalo.mes, Intervalo.tresMeses, Intervalo.ano, Intervalo.tudo, Intervalo.datas,
              ])
                FinChip(
                  label: i.rotulo,
                  selected: _intervalo == i,
                  onTap: _gerando || i == _intervalo ? null : () => _mudar(() => _intervalo = i),
                ),
            ],
          ),
          if (_intervalo == Intervalo.datas) ...[
            const SizedBox(height: 14),
            CamposDatas(
              de: _de,
              ate: _ate,
              aoMudar: (de, ate) => _mudar(() {
                _de = de!;
                _ate = ate!;
              }),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              '${_titulo[0].toUpperCase()}${_titulo.substring(1)}, até o fim deste mês.',
              style: FinType.bodyS.copyWith(color: c.textVar),
            ),
          ],
        ],
        const SizedBox(height: 20),
        Text('Formato', style: secao),
        const SizedBox(height: 10),
        LadoALado(
          minimo: 130,
          children: [
            for (final (f, icone, nome, uso) in const [
              (FormatoArquivo.planilha, Icons.grid_on, 'Planilha', 'Excel ou Google Planilhas'),
              (FormatoArquivo.pdf, Icons.picture_as_pdf, 'PDF', 'Para ler, imprimir ou enviar'),
            ])
              _Opcao(
                icone: icone,
                nome: nome,
                uso: uso,
                escolhido: _formato == f,
                onTap: _gerando ? null : () => setState(() => _formato = f),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text('Prévia', style: secao),
        const SizedBox(height: 10),
        if (falhou)
          AvisoFalha(falha: consulta.erro!, tentarDeNovo: consulta.recarregar)
        else
          _Previa(consulta: pronta ? consulta : null, formato: _formato, titulo: _titulo),
        if (_erro != null) _avisoErro(context),
        const SizedBox(height: 20),
        FinButton(
          expand: true,
          icon: Icons.file_download_outlined,
          label: !pronta || falhou
              ? 'Exportar'
              : 'Exportar ${grande ? n : Fmt.lancamentos(n)}',
          loading: _gerando,
          onPressed: pronta && !falhou && n > 0 ? _gerar : null,
        ),
      ],
    );
  }

  Widget _arquivoPronto(BuildContext context, ArquivoExportado a) {
    final c = context.fin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(Icons.check_circle, size: 48, color: c.income),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            'Arquivo pronto',
            textAlign: TextAlign.center,
            style: FinType.titleL.copyWith(color: c.text),
          ),
        ),
        const SizedBox(height: 4),
        Text(a.nome,
            textAlign: TextAlign.center, style: FinType.titleS.copyWith(color: c.primary)),
        const SizedBox(height: 8),
        Text(
          '${Fmt.lancamentos(a.quantidade)}. O arquivo não tem senha, então envie só para '
          'quem você confia.',
          textAlign: TextAlign.center,
          style: FinType.bodyM.copyWith(color: c.textVar),
        ),
        if (_erro != null) _avisoErro(context),
        const SizedBox(height: 20),
        Builder(
          builder: (botao) => FinButton(
            expand: true,
            icon: Icons.share,
            label: 'Enviar',
            onPressed: () => _enviar(botao),
          ),
        ),
        const SizedBox(height: 12),
        FinButton(
          expand: true,
          kind: FinButtonKind.soft,
          icon: Icons.save_alt,
          label: _fonteGrande(context) ? 'Salvar' : 'Salvar no aparelho',
          onPressed: _salvar,
        ),
        const SizedBox(height: 6),
        Center(
          child: FinButton.text(label: 'Voltar', onPressed: () => setState(() => _pronto = null)),
        ),
      ],
    );
  }
}

class _Opcao extends StatelessWidget {
  final IconData icone;
  final String nome;
  final String uso;
  final bool escolhido;
  final VoidCallback? onTap;

  const _Opcao({
    required this.icone,
    required this.nome,
    required this.uso,
    required this.escolhido,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    return Semantics(
      button: true,
      selected: escolhido,
      child: Ligado(
        ligado: escolhido,
        duracao: const Duration(milliseconds: 200),
        builder: (context, t, child) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.primary.withValues(alpha: t), width: 2),
          ),
          child: child,
        ),
        child: FinSurface.convex(
          depth: 5,
          borderRadius: BorderRadius.circular(18),
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icone, size: 22, color: c.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(nome, style: FinType.titleM.copyWith(color: c.text))),
                ],
              ),
              const SizedBox(height: 4),
              Text(uso, style: FinType.bodyM.copyWith(color: c.textVar)),
            ],
          ),
        ),
      ),
    );
  }
}

/// O começo do arquivo, num "papel" branco nos dois temas.
class _Previa extends StatelessWidget {
  /// `null` enquanto carrega.
  final ConsultaLancamentos? consulta;
  final FormatoArquivo formato;
  final String titulo;

  const _Previa({required this.consulta, required this.formato, required this.titulo});

  static const _linhas = 6;
  static const _preto = Color(0xff1b1b1b);
  static const _cinza = Color(0xff55657d);
  static const _azul = Color(0xff1b45bd);
  static const _fio = Color(0xffd6dae0);
  static final _letra = FinType.labelS.copyWith(
      fontSize: 11, height: 14 / 11, letterSpacing: 0, fontWeight: FontWeight.w400, color: _preto);

  @override
  Widget build(BuildContext context) {
    final itens = consulta == null
        ? const <LinhaExportada>[]
        : [for (final l in consulta!.itens.take(_linhas)) LinhaExportada(l)];
    final altura = 158 * math.min(MediaQuery.textScalerOf(context).scale(1), 1.4).toDouble();
    return Semantics(
      label: 'Prévia do arquivo',
      container: true,
      child: Container(
        height: altura,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _fio),
        ),
        child: consulta == null
            ? const CarregandoMais()
            : itens.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Nenhum lançamento neste período.',
                        textAlign: TextAlign.center,
                        style: FinType.bodyM.copyWith(color: _cinza),
                      ),
                    ),
                  )
                // É uma miniatura: com fonte grande, cresce só um pouco.
                : MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.4,
                    child: Stack(
                      children: [
                        SingleChildScrollView(
                          physics: const NeverScrollableScrollPhysics(),
                          child: formato == FormatoArquivo.pdf
                              ? _papel(itens)
                              : SingleChildScrollView(
                                  key: const ValueKey('previa-planilha'),
                                  scrollDirection: Axis.horizontal,
                                  child: _planilha(itens),
                                ),
                        ),
                        // O fim some aos poucos: o arquivo continua.
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 40,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0x00ffffff), Colors.white],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }

  static String _data(DateTime? d) => d == null ? '' : Fmt.dataCurta(d);

  Widget _planilha(List<LinhaExportada> itens) {
    Widget celula(String s, {bool cabecalho = false, bool direita = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              s,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: direita ? TextAlign.right : null,
              style: cabecalho
                  ? _letra.copyWith(color: Colors.white, fontWeight: FontWeight.w700)
                  : _letra,
            ),
          ),
        );
    return Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      border: const TableBorder(
        horizontalInside: BorderSide(color: _fio),
        verticalInside: BorderSide(color: _fio),
      ),
      children: [
        TableRow(
          decoration: const BoxDecoration(color: _azul),
          children: [for (final t in Exportacao.colunas) celula(t, cabecalho: true)],
        ),
        for (final l in itens)
          TableRow(
            children: [
              celula(_data(l.data)),
              celula(l.descricao),
              celula(l.categoria),
              celula(l.tipo),
              celula(
                '${l.receita ? '' : '-'}${Fmt.brl(l.centavos.abs() / 100).substring(3)}',
                direita: true,
              ),
              celula(l.situacao),
              celula(l.parcela),
              celula(l.cartao),
              celula(_data(l.compra)),
            ],
          ),
      ],
    );
  }

  Widget _papel(List<LinhaExportada> itens) {
    final cinza = _letra.copyWith(color: _cinza);
    final x = consulta!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('FinUp', style: FinType.titleS.copyWith(color: _azul, fontWeight: FontWeight.w700)),
          Text('Lançamentos: $titulo',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: cinza),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final (rotulo, valor) in [
                ('Entradas', Fmt.brl(x.receitas)),
                ('Saídas', Fmt.brl(x.despesas)),
                ('Saldo', Fmt.comSinal(x.receitas - x.despesas)),
              ])
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rotulo, style: cinza),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(valor, style: _letra.copyWith(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (final l in itens)
            DecoratedBox(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: _fio))),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Text(_data(l.data), style: _letra),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(l.descricao,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: _letra),
                    ),
                    const SizedBox(width: 10),
                    Text('${l.receita ? '+' : '−'} ${Fmt.brl(l.centavos.abs() / 100)}',
                        style: _letra),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
