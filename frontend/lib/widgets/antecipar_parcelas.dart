import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/lancamento_model.dart';
import '../services/api_client.dart';
import '../services/cartao_service.dart';
import '../services/lancamento_service.dart';
import 'fin_controls.dart';
import 'fin_feedback.dart';
import 'fin_movimento.dart';

/// Folha para pagar hoje parcelas que ainda vão vencer, com ou sem desconto.
/// [l] é qualquer parcela da compra.
Future<void> anteciparParcelas(BuildContext context, LancamentoModel l) async {
  final parcelas = LancamentoService.parcelasAVencer(l);
  if (parcelas.isEmpty) return;

  final feitas = await showFinSheet<List<LancamentoModel>>(
    context: context,
    builder: (ctx, _) => _Antecipar(parcelas: parcelas),
  );
  if (!context.mounted) return;
  if (feitas == null) {
    // Se uma tentativa ficou sem resposta, busca o que o servidor gravou.
    LancamentoService.carregarSeDesatualizado().catchError((_) {});
    return;
  }

  showFinSnack(
    context,
    feitas.length == 1 ? 'Parcela antecipada' : '${feitas.length} parcelas antecipadas',
    acao: 'Desfazer',
    onAcao: () async {
      try {
        await LancamentoService.desfazerAntecipacao(feitas);
      } catch (_) {
        if (context.mounted) showFinSnack(context, 'Não foi possível desfazer.', erro: true);
      }
    },
  );
}

class _Antecipar extends StatefulWidget {
  /// As que ainda vão vencer, da próxima para a última.
  final List<LancamentoModel> parcelas;

  const _Antecipar({required this.parcelas});

  @override
  State<_Antecipar> createState() => _AnteciparState();
}

class _AnteciparState extends State<_Antecipar> {
  final _valor = TextEditingController();
  final _erroValor = FinErro();
  int _quantas = 1;

  /// As últimas costumam ter o desconto maior.
  bool _ultimas = true;
  bool _salvando = false;

  List<LancamentoModel> get _escolhidas => _ultimas
      ? widget.parcelas.sublist(widget.parcelas.length - _quantas)
      : widget.parcelas.sublist(0, _quantas);

  double get _soma => Fmt.centavos(_escolhidas.fold(0.0, (s, p) => s + p.valor));

  @override
  void initState() {
    super.initState();
    _valor.text = Fmt.valorCampo(_soma);
    _valor.addListener(() {
      _erroValor.limpar();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _valor.dispose();
    super.dispose();
  }

  /// Outra escolha tem outra soma: o valor digitado antes deixa de valer.
  void _escolher(VoidCallback mudar) {
    setState(mudar);
    _valor.text = Fmt.valorCampo(_soma);
  }

  Future<void> _confirmar() async {
    final valor = Fmt.parseValor(_valor.text);
    if (valor == null || valor <= 0) {
      _erroValor.mostrar('Informe um valor válido maior que zero.');
      return;
    }
    if (valor > _soma) {
      _erroValor.mostrar('Não pode passar de ${Fmt.brl(_soma)}.');
      return;
    }
    final escolhidas = _escolhidas;
    setState(() => _salvando = true);
    try {
      await LancamentoService.antecipar(escolhidas, valor);
      if (mounted) Navigator.pop(context, escolhidas);
    } catch (e) {
      if (e is ApiException && e.podeTerGravado) LancamentoService.marcarDesatualizado();
      if (!mounted) return;
      setState(() => _salvando = false);
      _erroValor.mostrar(e is ApiException ? e.message : 'Não foi possível antecipar. Tente novamente.');
    }
  }

  /// "Parcela 9 de 10" ou "Parcelas 9 e 10 de 10" ou "Parcelas 7 a 10 de 10".
  String get _quais {
    final p = _escolhidas;
    final total = p.first.parcelaTotal;
    final (a, b) = (p.first.parcelaNumero, p.last.parcelaNumero);
    if (p.length == 1) return 'Parcela $a de $total';
    return 'Parcelas $a ${p.length == 2 ? 'e' : 'a'} $b de $total';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final receita = widget.parcelas.first.isReceita;
    final max = widget.parcelas.length;
    // No cartão, a parcela muda de fatura em vez de ser paga hoje.
    final fatura = CartaoService.porId(widget.parcelas.first.cartaoId)?.faturaDe(Relogio.hoje);
    final valor = Fmt.parseValor(_valor.text);
    final desconto = valor == null ? 0.0 : Fmt.centavos(_soma - valor);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Antecipar parcelas', style: FinType.titleL.copyWith(color: c.text)),
        const SizedBox(height: 4),
        Text(
          '${widget.parcelas.first.titulo} · '
          '${max == 1 ? 'falta 1 parcela' : 'faltam $max parcelas'}',
          style: FinType.bodyM.copyWith(color: c.textVar),
        ),
        const SizedBox(height: 18),
        if (max > 1) ...[
          Row(
            children: [
              Expanded(
                child: Text('Quantas', style: FinType.bodyL.copyWith(color: c.text)),
              ),
              _botao(Icons.remove, 'Menos parcelas', _quantas > 1, () => _quantas--),
              SizedBox(
                width: 56,
                child: TrocaTexto(
                  '$_quantas',
                  alinhamento: Alignment.center,
                  style: FinType.titleL.copyWith(color: c.text, fontWeight: FontWeight.w700),
                ),
              ),
              _botao(Icons.add, 'Mais parcelas', _quantas < max, () => _quantas++),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final ultimas in [true, false])
                FinChip(
                  label: ultimas ? 'As últimas' : 'As próximas',
                  selected: _ultimas == ultimas,
                  onTap: _salvando ? null : () => _escolher(() => _ultimas = ultimas),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        Text(
          '$_quais · ${Fmt.brl(_soma)}',
          style: FinType.bodyM.copyWith(color: c.textVar),
        ),
        const SizedBox(height: 14),
        FinField(
          label: receita ? 'Valor recebido' : (fatura == null ? 'Valor pago' : 'Valor cobrado'),
          controller: _valor,
          erro: _erroValor,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 8),
        Text(
          desconto > 0
              ? 'Desconto de ${Fmt.brl(desconto)}'
              : 'Se teve desconto, mude para o valor '
                  '${fatura != null ? 'cobrado' : receita ? 'que recebeu' : 'que pagou'}',
          style: FinType.bodyM.copyWith(
            color: desconto > 0 ? c.income : c.textVar,
            fontWeight: desconto > 0 ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          fatura != null
              ? 'Vai para a fatura atual, de ${Fmt.meses[fatura.month - 1]}, e é pago junto com ela.'
              : 'Entra como ${receita ? 'recebido' : 'pago'} hoje, no total deste mês.',
          style: FinType.bodyM.copyWith(color: c.textVar),
        ),
        const SizedBox(height: 18),
        FinButton(
          label: _quantas == 1 ? 'Antecipar parcela' : 'Antecipar $_quantas parcelas',
          height: 52,
          expand: true,
          loading: _salvando,
          onPressed: _confirmar,
        ),
      ],
    );
  }

  Widget _botao(IconData icon, String tooltip, bool pode, VoidCallback mudar) => Opacity(
        opacity: pode ? 1 : 0.4,
        child: FinIconButton(
          icon: icon,
          tooltip: tooltip,
          onTap: pode && !_salvando ? () => _escolher(mudar) : null,
        ),
      );
}
