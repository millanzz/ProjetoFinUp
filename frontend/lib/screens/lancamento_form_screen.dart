import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/categorias.dart';
import '../core/chave_envio.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';
import '../core/relogio.dart';
import '../core/transicoes.dart';
import '../models/lancamento_model.dart';
import '../services/api_client.dart';
import '../services/lancamento_service.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_movimento.dart';
import '../widgets/fin_surface.dart';

/// Formulário de lançamento (receita ou despesa).
///
/// - **Criação** (`lancamento == null`): `LancamentoService.adicionar`;
///   devolve o [LancamentoModel] criado no `Navigator.pop`.
/// - **Edição**: `LancamentoService.editar`; devolve `true`.
class LancamentoFormScreen extends StatefulWidget {
  final TipoLancamento tipo;
  final LancamentoModel? lancamento;

  const LancamentoFormScreen({super.key, required this.tipo, this.lancamento});

  /// A tela nasce de [origem] (a linha tocada), quando informada.
  static Future<bool?> abrirEdicao(
    BuildContext context,
    LancamentoModel lancamento, {
    BuildContext? origem,
  }) {
    return Navigator.push<bool>(
      context,
      RotaExpandir(
        origem: origem,
        builder: (_) => LancamentoFormScreen(tipo: lancamento.tipo, lancamento: lancamento),
      ),
    );
  }

  @override
  State<LancamentoFormScreen> createState() => _LancamentoFormScreenState();
}

class _LancamentoFormScreenState extends State<LancamentoFormScreen> {
  final _descricaoController = TextEditingController();
  final _valorController = TextEditingController();

  String? _categoria;
  DateTime _data = Relogio.hoje;
  bool _parcelado = false;
  int _parcelas = 2;

  /// O que a pessoa escolheu; enquanto não escolher, segue a data: até hoje já
  /// foi pago, depois de hoje ainda vai vencer.
  bool? _pagoEscolhido;
  bool get _pago => _pagoEscolhido ?? !_data.isAfter(Relogio.hoje);

  static const _minParcelas = 2;
  static const _maxParcelas = 48;

  /// A mesma em todas as tentativas de salvar este formulário.
  final _chaveEnvio = novaChaveEnvio();
  bool _carregando = false;
  bool _concluido = false;

  final _erroValor = FinErro();
  final _erroDescricao = FinErro();
  final _erroCategoria = FinErro();

  bool get _isReceita => widget.tipo == TipoLancamento.receita;
  bool get _isEdicao => widget.lancamento != null;

  String get _titulo {
    if (_isEdicao) return _isReceita ? 'Editar receita' : 'Editar despesa';
    return _isReceita ? 'Nova receita' : 'Nova despesa';
  }

  String get _textoBotao {
    if (_isEdicao) return 'Salvar alterações';
    return _isReceita ? 'Salvar receita' : 'Salvar despesa';
  }

  /// Lista fixa + a categoria atual (se foi criada fora da lista).
  List<String> get _categorias {
    final base = _isReceita ? Categorias.receita : Categorias.despesa;
    final atual = widget.lancamento?.categoria;
    if (atual != null && atual.isNotEmpty && !base.contains(atual)) {
      return [atual, ...base];
    }
    return base;
  }

  @override
  void initState() {
    super.initState();
    final l = widget.lancamento;
    if (l != null) {
      _descricaoController.text = l.titulo;
      _valorController.text = Fmt.valorCampo(l.valor);
      _categoria = l.categoria;
      _data = l.data;
      _parcelado = l.parcelado;
      _pagoEscolhido = l.pago;
    }
    // Atualiza a prévia "12x de R$ ..." enquanto o valor é digitado.
    _valorController.addListener(() {
      _erroValor.limpar();
      if (_parcelado && mounted) setState(() {});
    });
  }

  /// Editando uma parcela de um parcelamento.
  bool get _editandoParcela => widget.lancamento?.isParcela ?? false;

  @override
  void dispose() {
    _descricaoController.dispose();
    _valorController.dispose();
    super.dispose();
  }

  Future<void> _selecionarData() async {
    final selecionada = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (selecionada != null) setState(() => _data = selecionada);
  }

  Future<void> _salvar() async {
    final descricao = _descricaoController.text.trim();
    final valor = Fmt.parseValor(_valorController.text);

    if (valor == null || valor <= 0) {
      _erroValor.mostrar('Informe um valor válido maior que zero.');
      return;
    }
    if (descricao.isEmpty) {
      _erroDescricao.mostrar('Informe uma descrição.');
      return;
    }
    if (_categoria == null) {
      _erroCategoria.mostrar('Selecione uma categoria.');
      return;
    }

    final parcelar = !_isEdicao && _parcelado;
    if (parcelar && valor < _parcelas * 0.01) {
      _erroValor.mostrar('Valor pequeno demais para $_parcelas parcelas.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _carregando = true);

    try {
      final original = widget.lancamento;
      final dados = LancamentoModel(
        id: widget.lancamento?.id ?? '',
        titulo: descricao,
        valor: valor,
        data: _data,
        tipo: widget.tipo,
        categoria: _categoria,
        parcelado: _parcelado,
        pago: _pago,
        parcelaGrupo: original?.parcelaGrupo,
        parcelaNumero: original?.parcelaNumero,
        parcelaTotal: original?.parcelaTotal,
      );

      if (_isEdicao) {
        await LancamentoService.editar(dados);
        await _confirmar();
        if (mounted) Navigator.pop(context, true);
      } else {
        final criado = await LancamentoService.adicionar(
          dados,
          parcelas: parcelar ? _parcelas : null,
          chaveEnvio: _chaveEnvio,
        );
        await _confirmar();
        if (mounted) Navigator.pop(context, criado);
      }
    } on ApiException catch (e) {
      if (e.podeTerGravado) LancamentoService.marcarDesatualizado();
      // Acima do botão de salvar, para dar para tentar de novo na hora.
      if (mounted) showFinSnack(context, e.message, erro: true, acimaDoFab: true);
    } catch (_) {
      if (mounted) {
        showFinSnack(
          context,
          'Não foi possível salvar. Verifique sua conexão.',
          erro: true,
          acimaDoFab: true,
        );
      }
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  /// O botão mostra o ✓ por um instante antes de a tela fechar.
  Future<void> _confirmar() async {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _concluido = true);
    await Future<void>.delayed(Movimento.de(context, Movimento.verConfirmacao));
  }

  /// Linha com ícone, título, explicação e interruptor. Tocar nela inteira vale.
  Widget _linhaInterruptor(
    BuildContext context, {
    required IconData icon,
    required String titulo,
    required String explicacao,
    required bool valor,
    required ValueChanged<bool> aoMudar,
  }) {
    final c = context.fin;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => aoMudar(!valor),
      child: Row(
        children: [
          Icon(icon, size: 22, color: c.textVar),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: FinType.bodyL.copyWith(color: c.text, fontWeight: FontWeight.w500),
                ),
                Text(explicacao, style: FinType.bodyM.copyWith(color: c.textVar)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FinSwitch(value: valor, onChanged: aoMudar),
        ],
      ),
    );
  }

  /// Card "Já foi paga" / "Já foi recebida".
  Widget _cardSituacao(BuildContext context) {
    final parcelando = _parcelado && !_isEdicao;
    final feita = _isReceita ? 'recebida' : 'paga';
    return FinSurface.convex(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: _linhaInterruptor(
        context,
        icon: Icons.check_circle_outline,
        titulo: parcelando ? '1ª parcela já foi $feita' : 'Já foi $feita',
        explicacao: _pago
            ? (parcelando
                ? 'As que ainda vão vencer ficam em aberto'
                : 'Desligue se ainda está em aberto')
            : (parcelando
                ? 'Todas ficam em aberto até você marcar'
                : 'Fica em aberto até você marcar'),
        valor: _pago,
        aoMudar: (v) => setState(() => _pagoEscolhido = v),
      ),
    );
  }

  /// Card "Compra parcelada": no cadastro tem o interruptor e o número de
  /// parcelas; editando uma parcela, só informa qual é ela.
  Widget _cardParcelamento(BuildContext context) {
    final c = context.fin;
    final l = widget.lancamento;

    if (_editandoParcela) {
      return FinSurface.convex(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.repeat, size: 22, color: c.textVar),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Parcela ${l!.parcelaNumero} de ${l.parcelaTotal}',
                    style: FinType.bodyL.copyWith(color: c.text, fontWeight: FontWeight.w500),
                  ),
                  Text(
                    'As alterações valem só para esta parcela',
                    style: FinType.bodyM.copyWith(color: c.textVar),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    // Lançamento já salvo sem parcelamento: não dá para parcelar depois.
    if (_isEdicao) return const SizedBox.shrink();

    final valor = Fmt.parseValor(_valorController.text) ?? 0;
    final ultimoMes = DateTime(_data.year, _data.month + _parcelas - 1);

    return FinSurface.convex(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _linhaInterruptor(
            context,
            icon: Icons.repeat,
            titulo: _isReceita ? 'Receita parcelada' : 'Compra parcelada',
            explicacao: 'Divide o valor em parcelas mensais',
            valor: _parcelado,
            aoMudar: (v) => setState(() => _parcelado = v),
          ),
          AnimatedSize(
            duration: Movimento.de(context, const Duration(milliseconds: 300)),
            curve: Movimento.suave,
            alignment: Alignment.topCenter,
            child: !_parcelado
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Groove(inset: 0),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Número de parcelas',
                                style: FinType.bodyM.copyWith(color: c.textVar),
                              ),
                            ),
                            Opacity(
                              opacity: _parcelas > _minParcelas ? 1 : 0.4,
                              child: FinIconButton(
                                icon: Icons.remove,
                                tooltip: 'Menos parcelas',
                                onTap: _parcelas > _minParcelas
                                    ? () => setState(() => _parcelas--)
                                    : null,
                              ),
                            ),
                            SizedBox(
                              width: 56,
                              child: TrocaTexto(
                                '${_parcelas}x',
                                alinhamento: Alignment.center,
                                style: FinType.titleL.copyWith(
                                  color: c.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Opacity(
                              opacity: _parcelas < _maxParcelas ? 1 : 0.4,
                              child: FinIconButton(
                                icon: Icons.add,
                                tooltip: 'Mais parcelas',
                                onTap: _parcelas < _maxParcelas
                                    ? () => setState(() => _parcelas++)
                                    : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          valor > 0
                              ? '${Fmt.resumoParcelas(valor, _parcelas)} · '
                                  '${Fmt.mesAno(_data)} a ${Fmt.mesAno(ultimoMes)}'
                              : 'Digite o valor total da compra',
                          style: FinType.bodyM.copyWith(
                            color: valor > 0
                                ? (_isReceita ? c.income : c.expense)
                                : c.textVar,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final corValor = _isReceita ? c.income : c.expense;
    final estiloValor = FinType.displayS.copyWith(
      fontSize: 42,
      height: 50 / 42,
      color: corValor,
    );

    return FinScaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FinTopBar(title: _titulo, lead: Icons.close),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Valor em destaque, numa cuia côncava
                  ComErro(
                    erro: _erroValor,
                    child: FinSurface.pressed(
                      depth: 6,
                      borderRadius: BorderRadius.circular(22),
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                      child: Column(
                        children: [
                          Text(
                            _editandoParcela
                                ? 'Valor desta parcela'
                                : (_parcelado && !_isEdicao ? 'Valor total' : 'Valor'),
                            style: FinType.labelL.copyWith(color: c.textVar),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('R\$ ', style: estiloValor),
                              IntrinsicWidth(
                                child: TextField(
                                  controller: _valorController,
                                  autofocus: !_isEdicao,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  style: estiloValor,
                                  cursorColor: corValor,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                    border: InputBorder.none,
                                    hintText: '0,00',
                                    hintStyle: estiloValor.copyWith(
                                      color: corValor.withValues(alpha: 0.4),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FinField(
                    label: 'Descrição',
                    hint: _isReceita ? 'Ex.: Salário de outubro' : 'Ex.: Mercado',
                    controller: _descricaoController,
                    erro: _erroDescricao,
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 22),
                  Text(
                    'Categoria',
                    style: FinType.titleS.copyWith(color: c.text, shadows: FinFx.emboss(c)),
                  ),
                  const SizedBox(height: 12),
                  ComErro(
                    erro: _erroCategoria,
                    recuo: 4,
                    child: LayoutBuilder(
                      builder: (context, box) {
                        // 4 colunas com 10px de espaço, como no Figma (86px cada).
                        final w = ((box.maxWidth - 30) / 4).floorToDouble();
                        return Wrap(
                          spacing: 10,
                          runSpacing: 12,
                          children: [
                            for (final cat in _categorias)
                              _CategoriaTile(
                                categoria: cat,
                                width: w,
                                selecionada: cat == _categoria,
                                onTap: () {
                                  _erroCategoria.limpar();
                                  setState(() => _categoria = cat);
                                },
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 22),
                  FinPickerField(
                    label: _pago ? 'Data' : 'Vencimento',
                    value: Fmt.dataCurta(_data),
                    icon: Icons.calendar_today,
                    onTap: _selecionarData,
                  ),
                  const SizedBox(height: 18),
                  _cardSituacao(context),
                  const SizedBox(height: 14),
                  _cardParcelamento(context),
                  const SizedBox(height: 26),
                  FinButton(
                    label: _textoBotao,
                    kind: _isReceita ? FinButtonKind.primary : FinButtonKind.coral,
                    height: 56,
                    expand: true,
                    loading: _carregando,
                    concluido: _concluido,
                    onPressed: _salvar,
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

class _CategoriaTile extends StatelessWidget {
  final String categoria;
  final double width;
  final bool selecionada;
  final VoidCallback onTap;

  const _CategoriaTile({
    required this.categoria,
    required this.width,
    required this.selecionada,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    return Semantics(
      button: true,
      selected: selecionada,
      label: categoria,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: SizedBox(
          width: width,
          height: 82,
          child: Ligado(
            ligado: selecionada,
            child: Pulinho(
              ativo: selecionada,
              child: Emblem.categoria(categoria, size: 36),
            ),
            builder: (context, t, emblema) => Stack(
              fit: StackFit.expand,
              children: [
                // A peça afunda e a borda acende.
                if (t > 0)
                  Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: FinSurface.pressed(
                      depth: 3.5,
                      borderRadius: BorderRadius.circular(16),
                      border: c.primary,
                      child: const SizedBox.expand(),
                    ),
                  ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    emblema!,
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        categoria,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: FinType.labelS.copyWith(
                          color: Color.lerp(c.textVar, c.primary, t),
                          fontWeight: selecionada ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
