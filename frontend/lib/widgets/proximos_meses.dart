import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/lancamento_model.dart';
import '../services/previsao.dart';
import 'fin_feedback.dart';
import 'fin_layout.dart';

/// "Próximos meses" da Início: quanto deve sobrar no fim de cada um. Tocar em
/// um mês mostra de onde vem a conta.
class ProximosMeses extends StatelessWidget {
  final List<MesPrevisto> meses;

  const ProximosMeses({super.key, required this.meses});

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHead(title: 'Próximos meses'),
        const SizedBox(height: 10),
        ListCard(
          inset: 16,
          rows: [
            for (final m in meses)
              InkWell(
                onTap: () => _detalhe(context, m),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: _Linha(
                          rotulo: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                Fmt.nomeMes(m.mes),
                                style: FinType.bodyL.copyWith(
                                  color: c.text,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                m.itens.isEmpty
                                    ? 'Nada lançado'
                                    : [
                                        if (m.aReceber > 0) '+ ${Fmt.brl(m.aReceber)}',
                                        if (m.aPagar > 0) '− ${Fmt.brl(m.aPagar)}',
                                      ].join('  '),
                                style: FinType.bodyM.copyWith(color: c.textVar),
                              ),
                            ],
                          ),
                          valor: Text(
                            Fmt.comSinal(m.termina),
                            style: FinType.titleM.copyWith(
                              color: m.termina < 0 ? c.expense : c.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 22, color: c.textVar),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'Conta só o que já está no app. Para incluir o salário e as contas fixas, ligue "Repetir" ao lançar.',
          style: FinType.bodyS.copyWith(color: c.textVar),
        ),
      ],
    );
  }

  static Future<void> _detalhe(BuildContext context, MesPrevisto m) => showFinSheet<void>(
        context: context,
        builder: (ctx, _) {
          final c = ctx.fin;
          Widget linha(String rotulo, String valor, {bool total = false, bool negativo = false}) =>
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: _Linha(
                  rotulo: Text(
                    rotulo,
                    style: FinType.bodyL.copyWith(
                      color: total ? c.text : c.textVar,
                      fontWeight: total ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  valor: Text(
                    valor,
                    style: FinType.bodyL.copyWith(
                      color: negativo ? c.expense : c.text,
                      fontWeight: total ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Previsão de ${Fmt.meses[m.mes.month - 1]}',
                style: FinType.titleL.copyWith(color: c.text),
              ),
              const SizedBox(height: 10),
              linha('Começa com', Fmt.comSinal(m.comeca), negativo: m.comeca < 0),
              linha('A receber', '+ ${Fmt.brl(m.aReceber)}'),
              linha('A pagar', '− ${Fmt.brl(m.aPagar)}'),
              const SizedBox(height: 6),
              const Groove(inset: 0),
              const SizedBox(height: 6),
              linha('Deve terminar com', Fmt.comSinal(m.termina),
                  total: true, negativo: m.termina < 0),
              if (m.itens.isNotEmpty) ...[
                const SizedBox(height: 16),
                ListCard(rows: [
                  for (final l in LancamentoModel.juntarFaturas(m.itens)) LancRow(lancamento: l),
                ]),
              ],
            ],
          );
        },
      );
}

/// Rótulo à esquerda e valor à direita. Com fonte grande o valor desce em vez
/// de estourar.
class _Linha extends StatelessWidget {
  final Widget rotulo;
  final Widget valor;

  const _Linha({required this.rotulo, required this.valor});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [rotulo, valor],
        ),
      );
}
