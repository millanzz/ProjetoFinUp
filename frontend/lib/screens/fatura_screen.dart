import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/cartao_model.dart';
import '../services/api_client.dart';
import '../services/cartao_service.dart';
import '../services/lancamento_service.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/cartao_form.dart';
import '../widgets/cartao_resumo.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_surface.dart';
import '../widgets/lancamento_acoes.dart';

/// Uma fatura do cartão: total, situação, compras e o botão de pagar. As setas
/// passam para a anterior e a próxima.
class FaturaScreen extends StatefulWidget {
  final String cartaoId;
  final DateTime mes;

  const FaturaScreen({super.key, required this.cartaoId, required this.mes});

  static Future<void> abrir(BuildContext context, CartaoModel cartao, DateTime mes) =>
      Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => FaturaScreen(cartaoId: cartao.id, mes: mes)),
      );

  @override
  State<FaturaScreen> createState() => _FaturaScreenState();
}

class _FaturaScreenState extends State<FaturaScreen> {
  late DateTime _mes = widget.mes;

  /// Fatura de mês anterior: não fica no aparelho, vem do servidor.
  Fatura? _antiga;
  ApiException? _falha;
  int _busca = 0;

  /// Guardado para a tela não quebrar enquanto fecha, depois de excluir o cartão.
  CartaoModel? _ultimo;
  CartaoModel? get _cartao => _ultimo = CartaoService.porId(widget.cartaoId) ?? _ultimo;

  bool get _noAparelho => LancamentoService.cobre(_mes);

  @override
  void initState() {
    super.initState();
    LancamentoService.revisao.addListener(_buscarAntiga);
    // A primeira fatura com compras pode ter mudado desde a última carga.
    CartaoService.carregar().catchError((_) {});
    _buscarAntiga();
  }

  @override
  void dispose() {
    LancamentoService.revisao.removeListener(_buscarAntiga);
    super.dispose();
  }

  Future<void> _buscarAntiga() async {
    final cartao = _cartao;
    if (_noAparelho || cartao == null) return;
    final busca = ++_busca;
    try {
      final f = await CartaoService.buscar(cartao, _mes);
      if (!mounted || busca != _busca) return;
      setState(() {
        _antiga = f;
        _falha = null;
      });
    } catch (e) {
      if (!mounted || busca != _busca) return;
      setState(() => _falha =
          e is ApiException ? e : ApiException('Não foi possível carregar a fatura.'));
    }
  }

  void _irPara(int passo) {
    setState(() {
      _mes = DateTime(_mes.year, _mes.month + passo);
      _antiga = null;
      _falha = null;
      _busca++;
    });
    _buscarAntiga();
  }

  Future<void> _excluir(CartaoModel c) async {
    final ok = await finConfirm(
      context,
      titulo: 'Excluir cartão',
      mensagem: 'Se "${c.nome}" já tem compras, ele é arquivado: some das novas compras, e as '
          'faturas continuam. As contas que se repetem nele também continuam, até você editar ou encerrar.',
      confirmar: 'Excluir',
    );
    if (!ok || !mounted) return;
    try {
      final arquivou = await CartaoService.remover(c);
      if (!mounted) return;
      showFinSnack(context, arquivou ? 'Cartão arquivado' : 'Cartão excluído');
      if (!arquivou) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) showFinSnack(context, e.message, erro: true);
    }
  }

  Future<void> _editar(CartaoModel c) async {
    final salvo = await abrirCartao(context, cartao: c);
    if (salvo != null && mounted) showFinSnack(context, 'Cartão atualizado');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([CartaoService.revisao, LancamentoService.revisao]),
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final cartao = _cartao;
    if (cartao == null) {
      return const FinScaffold(body: FinTopBar(title: 'Fatura', lead: Icons.arrow_back));
    }
    final f = _noAparelho ? CartaoService.doAparelho(cartao, _mes) : _antiga;
    final primeira = cartao.primeiraFatura;
    final temAnterior = primeira != null && primeira.isBefore(_mes);
    final temProxima = CartaoService.ultimaFatura(cartao).isAfter(_mes);

    return FinScaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FinTopBar(
            title: cartao.nome,
            lead: Icons.arrow_back,
            actions: [
              FinIconButton(
                  icon: Icons.edit, tooltip: 'Editar cartão', onTap: () => _editar(cartao)),
              FinIconButton(
                  icon: Icons.delete_outline,
                  tooltip: 'Excluir cartão',
                  onTap: () => _excluir(cartao)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _navegacao(context, temAnterior, temProxima),
                const SizedBox(height: 14),
                if (f == null && _falha != null)
                  AvisoFalha(falha: _falha!, tentarDeNovo: _buscarAntiga)
                else if (f == null)
                  const CarregandoMais()
                else
                  ..._conteudo(context, cartao, f),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _navegacao(BuildContext context, bool temAnterior, bool temProxima) {
    Widget seta(IconData icon, String tooltip, bool pode, int passo) => Opacity(
          opacity: pode ? 1 : 0.4,
          child: FinIconButton(icon: icon, tooltip: tooltip, onTap: pode ? () => _irPara(passo) : null),
        );
    return Row(
      children: [
        seta(Icons.chevron_left, 'Fatura anterior', temAnterior, -1),
        Expanded(
          child: Text(
            'Fatura de ${Fmt.meses[_mes.month - 1]} de ${_mes.year}',
            textAlign: TextAlign.center,
            style: FinType.titleS.copyWith(color: context.fin.text),
          ),
        ),
        seta(Icons.chevron_right, 'Próxima fatura', temProxima, 1),
      ],
    );
  }

  List<Widget> _conteudo(BuildContext context, CartaoModel cartao, Fatura f) {
    final c = context.fin;
    final pagas = Fmt.centavos(f.total - f.aPagar - f.previsto);
    // Pela data da compra, a mais nova antes: todas têm o mesmo vencimento.
    final compras = [...f.compras]..sort((a, b) => b.compraEm!.compareTo(a.compraEm!));
    final texto = FinType.bodyM.copyWith(color: c.textVar);
    return [
      FinSurface.convex(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Total', style: texto),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(Fmt.brl(f.total), style: FinType.displayS.copyWith(color: c.text)),
            ),
            const SizedBox(height: 4),
            Text(
              situacaoDaFatura(f),
              style: FinType.bodyM.copyWith(
                color: f.atrasada ? c.expense : (f.paga ? c.income : c.textVar),
                fontWeight: FontWeight.w600,
              ),
            ),
            if (pagas > 0 && !f.paga) Text('${Fmt.brl(pagas)} já pagos', style: texto),
            // Fora do botão: com fonte grande, lá o valor ficaria cortado.
            if (f.aPagar > 0 && f.aPagar != f.total)
              Text('Falta pagar ${Fmt.brl(f.aPagar)}',
                  style: texto.copyWith(color: c.text, fontWeight: FontWeight.w600)),
            if (f.previsto > 0)
              Text('${Fmt.brl(f.previsto)} ainda vão ser cobrados', style: texto),
            if (cartao.limite != null) ...[
              const SizedBox(height: 14),
              LimiteDoCartao(usado: CartaoService.usado(cartao), limite: cartao.limite!),
            ],
            if (f.aPagar > 0) ...[
              const SizedBox(height: 16),
              FinButton(
                label: 'Paguei',
                icon: Icons.check_circle_outline,
                expand: true,
                onPressed: () => LancamentoAcoes.pagarFatura(context, f),
              ),
            ] else if (pagas > 0) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: FinButton.text(
                  label: 'Voltar para em aberto',
                  icon: Icons.undo,
                  onPressed: () => LancamentoAcoes.reabrirFatura(context, f),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 22),
      if (compras.isEmpty)
        const EmptyCard(icon: Icons.receipt_long, texto: 'Nenhuma compra nesta fatura.')
      else
        ListCard(
          rows: [
            for (final l in compras)
              LancRow(
                lancamento: l,
                naFatura: true,
                onTap: (linha) => LancamentoAcoes.menu(context, l, origem: linha, naFatura: true),
                onLongPress: (linha) =>
                    LancamentoAcoes.menu(context, l, origem: linha, naFatura: true),
              ),
          ],
          chaves: [for (final l in compras) l.chave],
        ),
    ];
  }
}
