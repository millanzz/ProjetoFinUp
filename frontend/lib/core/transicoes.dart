import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'movimento.dart';

/// Tela que nasce da peça tocada: ela se expande até ocupar a tela e, ao
/// fechar, volta para o mesmo lugar.
class RotaExpandir<T> extends PageRoute<T> {
  /// Contexto da peça de origem. Pode deixar de existir enquanto a tela está
  /// aberta (ex.: a linha mudou de mês); nesse caso a tela só esmaece.
  final BuildContext? origem;

  /// Cor da peça de origem, que some enquanto a tela aparece.
  final FinTone? tone;
  final WidgetBuilder builder;

  RotaExpandir({required this.builder, this.origem, this.tone, super.settings});

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 520);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 300);

  /// Última posição conhecida da peça, em coordenadas do Navigator.
  Rect? _ultima;

  Rect? _medir() {
    final o = origem;
    if (o == null || !o.mounted) return null;
    final caixa = o.findRenderObject();
    final base = navigator?.context.findRenderObject();
    if (caixa is! RenderBox || !caixa.attached || !caixa.hasSize || base == null) return null;
    final r = caixa.localToGlobal(Offset.zero, ancestor: base) & caixa.size;
    return r.isEmpty || !r.isFinite ? null : r;
  }

  @override
  TickerFuture didPush() {
    _ultima = _medir();
    return super.didPush();
  }

  @override
  bool didPop(T? result) {
    _ultima = _medir();
    return super.didPop(result);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      Semantics(scopesRoute: true, explicitChildNodes: true, child: builder(context));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduzido = Movimento.reduzido(context);
    final c = context.fin;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final v = animation.value;
        final voltando = animation.status == AnimationStatus.reverse;
        final r = reduzido ? null : _ultima;

        final abre = (voltando ? Movimento.corrida : Movimento.suave).transform(v);
        // Na volta, a tela só some no último quarto, já sobre a peça.
        final opacidade = r == null ? v : (voltando ? (v / 0.25).clamp(0.0, 1.0) : 1.0);
        final conteudo = r == null || voltando
            ? 1.0
            : Movimento.suave.transform(((v - 0.12) / 0.75).clamp(0.0, 1.0));
        final tinta = r == null || tone == null
            ? 0.0
            : (voltando ? 1 - v : 1 - v / 0.58).clamp(0.0, 1.0);

        // A mesma árvore do início ao fim: trocar a estrutura recriaria a
        // tela e apagaria o que foi digitado.
        return Opacity(
          opacity: opacidade,
          child: ClipRRect(
            clipper: r == null || v >= 1 ? null : _Janela(r, abre),
            clipBehavior: r == null || v >= 1 ? Clip.none : Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: c.bg),
                Opacity(
                  opacity: conteudo,
                  child: Transform.translate(
                    offset: Offset(0, 26 * (1 - conteudo)),
                    child: child,
                  ),
                ),
                if (tinta > 0)
                  IgnorePointer(
                    child: Opacity(
                      opacity: tinta,
                      child: DecoratedBox(
                        decoration: BoxDecoration(gradient: FinFx.diag(c.tone(tone!))),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Janela que vai da peça de origem ([de]) até a tela inteira.
class _Janela extends CustomClipper<RRect> {
  final Rect de;
  final double t;

  const _Janela(this.de, this.t);

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
        Rect.lerp(de, Offset.zero & size, t)!,
        Radius.circular(20 + 10 * t),
      );

  @override
  bool shouldReclip(_Janela old) => old.de != de || old.t != t;
}

/// Perfil: a tela esmaece enquanto o avatar cresce até o lugar dele (Hero).
class RotaAvatar<T> extends PageRouteBuilder<T> {
  RotaAvatar({required WidgetBuilder builder, super.settings})
      : super(
          transitionDuration: const Duration(milliseconds: 560),
          reverseTransitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (context, _, __) => builder(context),
          transitionsBuilder: (context, animation, __, child) => FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: const Interval(0, 0.4, curve: Curves.easeOut),
              reverseCurve: Curves.easeOut,
            ),
            child: child,
          ),
        );
}

/// Trajeto do avatar: na ida passa um pouco do tamanho e assenta.
class RetanguloComMola extends RectTween {
  RetanguloComMola({super.begin, super.end});

  static const _mola = Cubic(0.3, 1.4, 0.5, 1);

  @override
  Rect? lerp(double t) {
    final crescendo = (end?.width ?? 0) > (begin?.width ?? 0);
    return Rect.lerp(begin, end, crescendo ? _mola.transform(t) : t);
  }
}
