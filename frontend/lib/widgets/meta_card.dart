import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';
import '../models/meta_model.dart';
import 'carpa.dart';
import 'fin_controls.dart';
import 'fin_surface.dart';

/// Card de meta: emblema, título, progresso e ação de aporte.
class MetaCard extends StatefulWidget {
  final MetaModel meta;
  final bool compact;
  final VoidCallback? onAporte;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const MetaCard({
    super.key,
    required this.meta,
    this.compact = false,
    this.onAporte,
    this.onTap,
    this.onLongPress,
  });

  @override
  State<MetaCard> createState() => _MetaCardState();
}

class _MetaCardState extends State<MetaCard> with SingleTickerProviderStateMixin {
  /// Comemoração de meta concluída: a barra enche, o card fica verde e a
  /// carpa atravessa. Toca uma vez, só quando o aporte completa a meta.
  late final _festa = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2100),
  )..addListener(() => setState(() {}));

  /// Momento em que o card fica verde.
  static const _verde = 0.36;
  static const _nado = Interval(0.18, 1, curve: Cubic(0.45, 0.1, 0.55, 0.9));

  @override
  void didUpdateWidget(MetaCard old) {
    super.didUpdateWidget(old);
    final concluiuAgora =
        old.meta.id == widget.meta.id && !old.meta.concluida && widget.meta.concluida;
    if (!concluiuAgora || widget.compact || Movimento.reduzido(context)) return;
    HapticFeedback.mediumImpact();
    _festa.forward(from: 0).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _festa.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final meta = widget.meta;
    final p = meta.progresso;
    // Durante a comemoração o card só fica verde depois de a barra encher.
    final done = meta.concluida && !(_festa.isAnimating && _festa.value < _verde);

    final card = FinSurface.convex(
      afunda: 0.97,
      padding: const EdgeInsets.all(18),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Emblem.meta(meta.icone, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meta.titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FinType.titleM.copyWith(color: c.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${Fmt.brl(meta.valorAtual)} de ${Fmt.brl(meta.valorMeta)}',
                      style: FinType.bodyM.copyWith(color: c.textVar),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${(p.clamp(0.0, 1.0) * 100).round()}%',
                style: FinType.titleS.copyWith(
                  color: done ? c.done : c.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FinProgress(value: p, tone: done ? FinTone.green : FinTone.primary),
          const SizedBox(height: 14),
          SizedBox(
            height: 40,
            child: Row(
              children: [
                if (done) ...[
                  Icon(Icons.check, size: 18, color: c.done),
                  const SizedBox(width: 6),
                  Text(
                    'Meta concluída',
                    style: FinType.labelL.copyWith(color: c.done, fontWeight: FontWeight.w700),
                  ),
                ] else ...[
                  Expanded(
                    child: Text(
                      'Faltam ${Fmt.brl(meta.valorMeta - meta.valorAtual)}',
                      style: FinType.bodyM.copyWith(color: c.textVar),
                    ),
                  ),
                  if (!widget.compact && widget.onAporte != null)
                    FinButton.text(
                      label: 'Adicionar aporte',
                      icon: Icons.add,
                      onPressed: widget.onAporte,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    return Stack(
      children: [
        card,
        if (_festa.isAnimating)
          Positioned.fill(
            child: IgnorePointer(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: CarpaAtravessando(t: _nado.transform(_festa.value)),
              ),
            ),
          ),
      ],
    );
  }
}
