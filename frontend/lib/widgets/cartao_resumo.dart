import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/cartao_model.dart';
import '../services/cartao_service.dart';
import 'fin_layout.dart';
import 'fin_surface.dart';

/// "Fecha em 03/02", "Vence em 10/02", "Atrasada desde 10/01"…
String situacaoDaFatura(Fatura f) {
  String dia(DateTime d) => Fmt.dataCurta(d).substring(0, 5);
  if (f.paga) return 'Paga';
  if (f.atrasada) return 'Atrasada desde ${dia(f.vence)}';
  if (!f.fechada) return 'Fecha em ${dia(f.fecha)}, vence em ${dia(f.vence)}';
  return Fmt.mesmoDia(f.vence, Relogio.hoje) ? 'Fechada, vence hoje' : 'Fechada, vence em ${dia(f.vence)}';
}

/// A fatura que pede atenção: a mais antiga com algo a pagar ou, sem nenhuma, a
/// que está recebendo as compras de hoje.
Fatura faturaEmDestaque(CartaoModel c) {
  final atual = CartaoService.atual(c);
  final meses = CartaoService.mesesComDivida(c).where((m) => m.isBefore(atual.mes));
  return meses.isEmpty ? atual : CartaoService.doAparelho(c, meses.first);
}

/// Linha de um cartão: a fatura em destaque e quanto resta do limite.
class CartaoRow extends StatelessWidget {
  final CartaoModel cartao;
  final VoidCallback onTap;

  const CartaoRow({super.key, required this.cartao, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final f = faturaEmDestaque(cartao);
    final limite = cartao.limite;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Emblem.categoria('Cartão', size: 42),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Wrap: com nome longo ou fonte grande, o valor desce.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cartao.nome,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: FinType.bodyL.copyWith(color: c.text, fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 2),
                          Text('Fatura de ${Fmt.meses[f.mes.month - 1]}',
                              style: FinType.bodyM.copyWith(color: c.textVar)),
                        ],
                      ),
                      Text(
                        Fmt.brl(f.aPagar + f.previsto),
                        style: FinType.titleS.copyWith(
                          color: f.aPagar + f.previsto > 0 ? c.expense : c.textVar,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    situacaoDaFatura(f),
                    style: FinType.bodyM.copyWith(
                      color: f.atrasada ? c.expense : c.textVar,
                      fontWeight: f.atrasada ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                  if (limite != null) ...[
                    const SizedBox(height: 10),
                    LimiteDoCartao(usado: CartaoService.usado(cartao), limite: limite),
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

/// Barra com o limite usado e quanto ainda resta.
class LimiteDoCartao extends StatelessWidget {
  final double usado;
  final double limite;

  const LimiteDoCartao({super.key, required this.usado, required this.limite});

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final resta = Fmt.centavos(limite - usado);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinProgress(
          value: (usado / limite).clamp(0.0, 1.0),
          tone: resta < 0 ? FinTone.coral : FinTone.primary,
          height: 8,
        ),
        const SizedBox(height: 6),
        Text(
          resta < 0
              ? 'Passou ${Fmt.brl(-resta)} do limite de ${Fmt.brl(limite)}'
              : 'Limite: restam ${Fmt.brl(resta)} de ${Fmt.brl(limite)}',
          style: FinType.bodyS.copyWith(color: resta < 0 ? c.expense : c.textVar),
        ),
      ],
    );
  }
}

/// Cartões ativos, na Início.
class CartoesDaInicio extends StatelessWidget {
  final void Function(CartaoModel) aoAbrir;

  const CartoesDaInicio({super.key, required this.aoAbrir});

  @override
  Widget build(BuildContext context) => ListCard(
        rows: [
          for (final c in CartaoService.ativos) CartaoRow(cartao: c, onTap: () => aoAbrir(c)),
        ],
      );
}
