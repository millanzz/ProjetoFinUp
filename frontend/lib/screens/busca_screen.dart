import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/categorias.dart';
import '../core/formatters.dart';
import '../models/lancamento_model.dart';
import '../services/busca.dart';
import '../services/categoria_service.dart';
import '../services/consulta_lancamentos.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/campos_datas.dart';
import '../widgets/exportar_lancamentos.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_surface.dart';
import '../widgets/lancamento_acoes.dart';

/// Busca de lançamentos por descrição, categoria, cartão, valor e data.
class BuscaScreen extends StatefulWidget {
  const BuscaScreen({super.key});

  @override
  State<BuscaScreen> createState() => _BuscaScreenState();
}

class _BuscaScreenState extends State<BuscaScreen> {
  final _busca = Busca();
  final _texto = TextEditingController();
  final _foco = FocusNode();
  final _rolagem = ScrollController();

  @override
  void initState() {
    super.initState();
    BuscasRecentes.carregar();
    CategoriaService.carregar().catchError((_) {});
    _texto.addListener(_aoDigitar);
  }

  @override
  void dispose() {
    _busca.dispose();
    _texto.dispose();
    _foco.dispose();
    _rolagem.dispose();
    super.dispose();
  }

  void _aoDigitar() {
    // O campo também avisa quando só o cursor muda de lugar.
    if (_texto.text == _busca.filtro.texto) return;
    _aoTopo();
    _busca.mudar(_busca.filtro.copiar(texto: _texto.text), digitando: true);
  }

  void _aoTopo() {
    if (_rolagem.hasClients) _rolagem.jumpTo(0);
  }

  void _filtrar(FiltroBusca f) {
    _aoTopo();
    _busca.mudar(f);
  }

  void _usarRecente(String t) {
    _foco.unfocus();
    _texto.text = t;
  }

  void _exportar() {
    _foco.unfocus();
    _busca.lembrar();
    ExportarLancamentos.abrir(context, busca: _busca);
  }

  @override
  Widget build(BuildContext context) {
    return FinScaffold(
      safeBottom: false,
      body: ListenableBuilder(
        listenable: Listenable.merge([_busca, BuscasRecentes.lista]),
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 18, 12),
              child: Row(
                children: [
                  FinIconButton(
                    icon: Icons.arrow_back,
                    tooltip: 'Voltar',
                    onTap: () => Navigator.maybePop(context),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _campo(context)),
                ],
              ),
            ),
            _filtros(context),
            Expanded(child: _conteudo(context)),
          ],
        ),
      ),
    );
  }

  Widget _campo(BuildContext context) {
    final c = context.fin;
    return FinSurface.pressed(
      borderRadius: BorderRadius.circular(16),
      padding: const EdgeInsets.only(left: 14),
      onTap: _foco.requestFocus,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Icon(Icons.search, size: 22, color: c.textVar),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _texto,
                focusNode: _foco,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _busca.lembrar(),
                inputFormatters: [LengthLimitingTextInputFormatter(80)],
                style: FinType.bodyL.copyWith(color: c.text),
                cursorColor: c.primary,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  border: InputBorder.none,
                  hintText: 'Descrição, categoria ou valor',
                  hintMaxLines: 1,
                  hintStyle: FinType.bodyL.copyWith(color: c.textVar),
                ),
              ),
            ),
            if (_busca.filtro.texto.isNotEmpty)
              IconButton(
                icon: Icon(Icons.close, size: 20, color: c.textVar),
                tooltip: 'Apagar busca',
                onPressed: () {
                  _texto.clear();
                  _foco.requestFocus();
                },
              ),
          ],
        ),
      ),
    );
  }

  // ── Filtros ───────────────────────────────────────────────────

  static String _rotuloValor(FiltroBusca f) => switch ((f.min, f.max)) {
        (null, null) => 'Valor',
        (final a?, null) => 'Desde ${Fmt.brl(a)}',
        (null, final b?) => 'Até ${Fmt.brl(b)}',
        (final a?, final b?) => '${Fmt.brl(a)} a ${Fmt.brl(b)}',
      };

  static String _rotuloData(FiltroBusca f) => switch (f.intervalo) {
        Intervalo.tudo => 'Data',
        Intervalo.datas => rotuloDatas(f.de, f.ate) ?? 'Data',
        final i => i.rotulo,
      };

  Widget _filtros(BuildContext context) {
    final f = _busca.filtro;
    final chips = [
      (
        switch (f.tipo) {
          null => 'Tipo',
          TipoLancamento.receita => 'Receitas',
          TipoLancamento.despesa => 'Despesas',
        },
        f.tipo != null,
        _escolherTipo,
      ),
      (
        switch (f.categorias.length) {
          0 => 'Categoria',
          1 => f.categorias.first,
          final n => '$n categorias',
        },
        f.categorias.isNotEmpty,
        _escolherCategorias,
      ),
      (_rotuloValor(f), f.min != null || f.max != null, _escolherValor),
      (_rotuloData(f), _rotuloData(f) != 'Data', _escolherData),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final (i, (rotulo, ligado, abrir)) in chips.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            FinChip(
              label: rotulo,
              selected: ligado,
              abreOpcoes: true,
              onTap: () {
                _foco.unfocus();
                abrir();
              },
            ),
          ],
        ],
      ),
    );
  }

  /// Folha de um filtro: cada escolha já vale, e o botão diz quantos achou.
  Future<void> _folha({
    required String titulo,
    String? dica,
    required FiltroBusca Function(FiltroBusca) limpar,
    required Widget Function(BuildContext ctx) conteudo,
  }) =>
      showFinSheet<void>(
        context: context,
        builder: (ctx, _) => ListenableBuilder(
          listenable: _busca,
          builder: (ctx, _) {
            final c = ctx.fin;
            final n = _busca.lista?.total ?? 0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(titulo, style: FinType.titleL.copyWith(color: c.text)),
                if (dica != null) ...[
                  const SizedBox(height: 4),
                  Text(dica, style: FinType.bodyM.copyWith(color: c.textVar)),
                ],
                const SizedBox(height: 16),
                conteudo(ctx),
                const SizedBox(height: 22),
                LadoALado(
                  minimo: 110,
                  children: [
                    FinButton(
                      expand: true,
                      label: 'Limpar',
                      kind: FinButtonKind.soft,
                      onPressed: () {
                        _filtrar(limpar(_busca.filtro));
                        Navigator.pop(ctx);
                      },
                    ),
                    FinButton(
                      expand: true,
                      label: _busca.filtro.vazio
                          ? 'Fechar'
                          : _busca.pronta
                              ? 'Ver $n'
                              : 'Ver',
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );

  Future<void> _escolherTipo() => _folha(
        titulo: 'Tipo',
        limpar: (f) => f.copiar(tipo: () => null),
        conteudo: (_) => Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final (tipo, rotulo) in const [
              (null, 'Todos'),
              (TipoLancamento.despesa, 'Despesas'),
              (TipoLancamento.receita, 'Receitas'),
            ])
              FinChip(
                label: rotulo,
                selected: _busca.filtro.tipo == tipo,
                onTap: () => _filtrar(_busca.filtro.copiar(tipo: () => tipo)),
              ),
          ],
        ),
      );

  /// As do app primeiro, depois as criadas pela pessoa, sem repetir "Outros".
  static List<String> _categorias(TipoLancamento? tipo) => {
        for (final (t, fixas) in const [
          (TipoLancamento.despesa, Categorias.despesa),
          (TipoLancamento.receita, Categorias.receita),
        ])
          if (tipo == null || tipo == t) ...[
            ...fixas.where((n) => n != 'Outros'),
            ...CategoriaService.nomes(t).where((n) => n != 'Outros'),
          ],
        'Outros',
      }.toList();

  Future<void> _escolherCategorias() => _folha(
        titulo: 'Categoria',
        dica: 'Escolha uma ou mais.',
        limpar: (f) => f.copiar(categorias: const {}),
        conteudo: (ctx) {
          final escolhidas = _busca.filtro.categorias;
          return Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final n in {..._categorias(_busca.filtro.tipo), ...escolhidas})
                FinChip(
                  label: n,
                  selected: escolhidas.contains(n),
                  onTap: () => _filtrar(_busca.filtro.copiar(
                    categorias: escolhidas.contains(n)
                        ? ({...escolhidas}..remove(n))
                        : {...escolhidas, n},
                  )),
                ),
            ],
          );
        },
      );

  Future<void> _escolherValor() async {
    String campo(double? v) => v == null ? '' : Fmt.valorCampo(v);
    final f = _busca.filtro;
    final de = TextEditingController(text: campo(f.min));
    final ate = TextEditingController(text: campo(f.max));
    void aplicar() {
      final min = Fmt.parseValor(de.text), max = Fmt.parseValor(ate.text);
      if (min == _busca.filtro.min && max == _busca.filtro.max) return;
      _aoTopo();
      _busca.mudar(_busca.filtro.copiar(min: () => min, max: () => max), digitando: true);
    }

    de.addListener(aplicar);
    ate.addListener(aplicar);
    await _folha(
      titulo: 'Valor',
      dica: 'Preencha um dos dois ou os dois.',
      limpar: (f) => f.copiar(min: () => null, max: () => null),
      conteudo: (ctx) => LadoALado(
        minimo: 130,
        children: [
          for (final (rotulo, controle) in [('De (R\$)', de), ('Até (R\$)', ate)])
            FinField(
              label: rotulo,
              controller: controle,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
            ),
        ],
      ),
    );
    // A folha ainda está descendo quando o Navigator responde.
    Future.delayed(const Duration(seconds: 1), () {
      de.dispose();
      ate.dispose();
    });
  }

  Future<void> _escolherData() => _folha(
        titulo: 'Data',
        limpar: (f) =>
            f.copiar(intervalo: Intervalo.tudo, de: () => null, ate: () => null),
        conteudo: (ctx) {
          final f = _busca.filtro;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 10,
                children: [
                  for (final i in Intervalo.values)
                    FinChip(
                      label: i == Intervalo.tudo ? 'Qualquer data' : i.rotulo,
                      selected: f.intervalo == i,
                      onTap: () => _filtrar(f.copiar(intervalo: i)),
                    ),
                ],
              ),
              if (f.intervalo == Intervalo.datas) ...[
                const SizedBox(height: 16),
                CamposDatas(
                  de: f.de,
                  ate: f.ate,
                  aoMudar: (de, ate) => _filtrar(f.copiar(de: () => de, ate: () => ate)),
                ),
              ],
            ],
          );
        },
      );

  // ── Resultado ─────────────────────────────────────────────────

  Widget _conteudo(BuildContext context) {
    final lista = _busca.lista;
    if (_busca.filtro.vazio) return _inicio(context);
    if (lista == null || !lista.pronta) return const Center(child: CarregandoMais());
    if (lista.erro != null && lista.itens.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
        children: [AvisoFalha(falha: lista.erro!, tentarDeNovo: _busca.tentarDeNovo)],
      );
    }

    final meses = <DateTime, List<LancamentoModel>>{};
    for (final l in lista.itens) {
      meses.putIfAbsent(DateTime(l.data.year, l.data.month), () => []).add(l);
    }
    final grupos = meses.entries.toList();
    final topo = [
      if (lista.itens.isEmpty) _nadaAchado(context) else _totais(context, lista),
      if (_busca.futuros != null || _busca.verFuturos) _futuros(context),
    ];
    return ListView.builder(
      controller: _rolagem,
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: topo.length + grupos.length + (lista.temMais ? 1 : 0),
      itemBuilder: (context, i) {
        if (i < topo.length) return topo[i];
        if (i == topo.length + grupos.length) {
          return CarregandoMais(key: ValueKey(lista.itens.length), aoAparecer: lista.carregarMais);
        }
        final MapEntry(key: mes, value: linhas) = grupos[i - topo.length];
        return _mes(context, mes, linhas, lista);
      },
    );
  }

  Widget _inicio(BuildContext context) {
    final c = context.fin;
    final recentes = BuscasRecentes.lista.value;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (recentes.isNotEmpty) ...[
          const SectionHead(title: 'Buscas recentes'),
          const SizedBox(height: 6),
          ListCard(
            inset: 52,
            rows: [
              for (final r in recentes)
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => _usarRecente(r),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
                          child: Row(
                            children: [
                              Icon(Icons.history, size: 22, color: c.textVar),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  r,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: FinType.bodyL.copyWith(color: c.text),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close, size: 20, color: c.textVar),
                      tooltip: 'Remover $r',
                      onPressed: () => BuscasRecentes.remover(r),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        const EmptyCard(
          icon: Icons.search,
          titulo: 'O que você procura?',
          texto: 'Digite parte do nome, uma categoria ou um valor, como 189,90. '
              'Os filtros também funcionam sozinhos.',
        ),
      ],
    );
  }

  Widget _nadaAchado(BuildContext context) {
    final comFiltros = _busca.filtroNaTela.temFiltros;
    return EmptyCard(
      icon: Icons.search_off,
      titulo: 'Nenhum lançamento encontrado',
      texto: comFiltros
          ? 'Os filtros podem estar escondendo o resultado.'
          : 'Confira se o nome está certo ou tente só uma parte dele.',
      acao: !comFiltros
          ? null
          : FinButton.text(
              label: 'Limpar filtros',
              onPressed: () => _filtrar(FiltroBusca(texto: _busca.filtro.texto)),
            ),
    );
  }

  static String _somas(ConsultaLancamentos l) => [
        if (l.despesas > 0) 'Saídas ${Fmt.brl(l.despesas)}',
        if (l.receitas > 0) 'Entradas ${Fmt.brl(l.receitas)}',
      ].join(' · ');

  Widget _totais(BuildContext context, ConsultaLancamentos lista) {
    final c = context.fin;
    return FinSurface.convex(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      // Wrap: com fonte grande o botão desce em vez de estourar.
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              container: true,
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Fmt.lancamentos(lista.total),
                    style: FinType.titleM.copyWith(color: c.text),
                  ),
                  Text(_somas(lista), style: FinType.bodyM.copyWith(color: c.textVar)),
                ],
              ),
            ),
            FinButton.text(
              label: 'Exportar',
              icon: Icons.file_download_outlined,
              onPressed: _busca.pronta ? _exportar : null,
            ),
          ],
        ),
      ),
    );
  }

  /// O que ainda vai vencer fica de fora da soma até a pessoa pedir.
  Widget _futuros(BuildContext context) {
    final c = context.fin;
    final f = _busca.futuros;
    final abertos = _busca.verFuturos;
    final n = f?.total ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: FinSurface.convex(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        onTap: _busca.alternarFuturos,
        child: Row(
          children: [
            Icon(abertos ? Icons.expand_less : Icons.event, size: 22, color: c.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${abertos ? 'Esconder' : 'Ver'} $n que ainda ${n == 1 ? 'vai' : 'vão'} vencer',
                    style: FinType.titleM.copyWith(color: c.text),
                  ),
                  Text(
                    abertos
                        ? 'Estão na soma acima'
                        : '${f == null ? '' : _somas(f)} depois deste mês',
                    style: FinType.bodyM.copyWith(color: c.textVar),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mes(
    BuildContext context,
    DateTime mes,
    List<LancamentoModel> linhas,
    ConsultaLancamentos lista,
  ) {
    final c = context.fin;
    final estilo = FinType.labelL.copyWith(color: c.textVar);
    final saldo = lista.saldoPorMes['${mes.year}-${'${mes.month}'.padLeft(2, '0')}'];
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text('${Fmt.nomeMes(mes)} de ${mes.year}', style: estilo),
              if (saldo != null)
                Text('${saldo < 0 ? '−' : '+'} ${Fmt.brl(saldo.abs())}', style: estilo),
            ],
          ),
          const SizedBox(height: 8),
          ListCard(
            rows: [
              for (final l in linhas)
                LancRow(
                  lancamento: l,
                  destacar: _busca.filtroNaTela.palavras,
                  onTap: (linha) {
                    _foco.unfocus();
                    _busca.lembrar();
                    LancamentoAcoes.menu(context, l, origem: linha);
                  },
                  onLongPress: (linha) => LancamentoAcoes.menu(context, l, origem: linha),
                  onPagar: () => LancamentoAcoes.marcarPago(context, l, true),
                ),
            ],
            chaves: [for (final l in linhas) l.chave],
          ),
        ],
      ),
    );
  }
}
