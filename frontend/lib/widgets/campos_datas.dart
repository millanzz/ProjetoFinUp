import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/relogio.dart';
import 'fin_controls.dart';

/// Duas peças lado a lado, ou uma embaixo da outra se não couberem numa linha.
class LadoALado extends StatelessWidget {
  final List<Widget> children;

  /// Largura de que cada peça precisa com a fonte no tamanho normal.
  final double minimo;

  const LadoALado({super.key, required this.children, required this.minimo});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cada = minimo * MediaQuery.textScalerOf(context).scale(1);
        final embaixo = box.maxWidth < cada * children.length + 12;
        return Flex(
          direction: embaixo ? Axis.vertical : Axis.horizontal,
          mainAxisSize: embaixo ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: embaixo ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
          children: [
            for (final (i, w) in children.indexed) ...[
              if (i > 0) const SizedBox(width: 12, height: 12),
              if (embaixo) w else Expanded(child: w),
            ],
          ],
        );
      },
    );
  }
}

/// "De" e "Até", com o calendário. Se uma ponta passa da outra, as duas ficam
/// no mesmo dia, em vez de um erro.
class CamposDatas extends StatelessWidget {
  /// `null` = a pessoa ainda não escolheu.
  final DateTime? de;
  final DateTime? ate;
  final void Function(DateTime? de, DateTime? ate) aoMudar;

  const CamposDatas({super.key, required this.de, required this.ate, required this.aoMudar});

  Future<void> _escolher(BuildContext context, {required bool inicio}) async {
    final hoje = Relogio.hoje;
    final d = await showDatePicker(
      context: context,
      initialDate: (inicio ? de : ate) ?? de ?? ate ?? hoje,
      firstDate: DateTime(2000),
      lastDate: DateTime(hoje.year + 30, 12, 31),
    );
    if (d == null) return;
    if (inicio) {
      aoMudar(d, ate != null && ate!.isBefore(d) ? d : ate);
    } else {
      aoMudar(de != null && de!.isAfter(d) ? d : de, d);
    }
  }

  @override
  Widget build(BuildContext context) => LadoALado(
        minimo: 160,
        children: [
          FinPickerField(
            label: 'De',
            value: de == null ? 'Escolher' : Fmt.dataCurta(de!),
            icon: Icons.calendar_today,
            onTap: () => _escolher(context, inicio: true),
          ),
          FinPickerField(
            label: 'Até',
            value: ate == null ? 'Escolher' : Fmt.dataCurta(ate!),
            icon: Icons.event,
            onTap: () => _escolher(context, inicio: false),
          ),
        ],
      );
}
