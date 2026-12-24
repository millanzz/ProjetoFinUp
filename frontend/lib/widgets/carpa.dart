import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/movimento.dart';

/// Carpa do FinUp vista de cima, virada para a direita. [cauda] é o ângulo
/// do rabo em radianos.
class Carpa extends StatelessWidget {
  final double largura;
  final double cauda;

  const Carpa({super.key, required this.largura, this.cauda = 0});

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(largura, largura * 0.48),
        painter: _CarpaPainter(cauda),
      );
}

/// Ângulo do rabo ao longo do tempo: uma batida a cada 0,42 s.
double batidaDaCauda(double segundos) =>
    17 * math.pi / 180 * math.sin(segundos / 0.42 * math.pi);

class _CarpaPainter extends CustomPainter {
  final double cauda;

  const _CarpaPainter(this.cauda);

  // Desenho numa caixa de 100 × 48 com o centro em (0, 0).
  static final _rabo = Path()
    ..moveTo(-24, 0)
    ..cubicTo(-31, -3, -43, -14, -49, -20)
    ..cubicTo(-50, -8, -39, 1, -24, 0)
    ..close()
    ..moveTo(-24, 0)
    ..cubicTo(-31, 3, -43, 14, -49, 20)
    ..cubicTo(-50, 8, -39, -1, -24, 0)
    ..close();

  static final _nadadeiras = Path()
    ..moveTo(20, -10)
    ..cubicTo(14, -18, 4, -23, -4, -23)
    ..cubicTo(-2, -16, 4, -10, 10, -8)
    ..close()
    ..moveTo(20, 10)
    ..cubicTo(14, 18, 4, 23, -4, 23)
    ..cubicTo(-2, 16, 4, 10, 10, 8)
    ..close();

  static final _corpo = Path()
    ..moveTo(45, 0)
    ..cubicTo(41, -12, 23, -15, 5, -11)
    ..cubicTo(-9, -8, -19, -3, -28, 0)
    ..cubicTo(-19, 3, -9, 8, 5, 11)
    ..cubicTo(23, 15, 41, 12, 45, 0)
    ..close();

  static final _faixa = Path()
    ..moveTo(-10, 1)
    ..cubicTo(-4, -6, 4, -5, 6, 0)
    ..cubicTo(8, 5, 16, 6, 22, -1);

  static final _tinta = Paint()
    ..shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xff7FB0FF), Color(0xff1F4FD0)],
    ).createShader(const Rect.fromLTRB(-50, -23, 45, 23));

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 100);

    canvas.save();
    canvas.translate(-24, 0);
    canvas.rotate(cauda);
    canvas.translate(24, 0);
    canvas.drawPath(_rabo, _tinta);
    canvas.restore();

    canvas.drawPath(_nadadeiras, _tinta);
    canvas.drawPath(_corpo, _tinta);
    canvas.drawPath(
      _faixa,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    final olho = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(34, -5.5), 1.9, olho);
    canvas.drawCircle(const Offset(34, 5.5), 1.9, olho);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CarpaPainter old) => old.cauda != cauda;
}

// ═══════════════════════════════════════════════════════════════════
// Puxar para atualizar
// ═══════════════════════════════════════════════════════════════════

/// Puxar para atualizar com a carpa: ela gira junto com o dedo e nada em
/// círculo enquanto os dados chegam.
class CarpaRefresh extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final Widget child;

  const CarpaRefresh({super.key, required this.onRefresh, required this.child});

  @override
  State<CarpaRefresh> createState() => _CarpaRefreshState();
}

class _CarpaRefreshState extends State<CarpaRefresh> with TickerProviderStateMixin {
  /// Vão em que a carpa nada. Esticar a tela até aqui já dispara a atualização.
  static const _vao = RolagemElastica.vaoDoTopo;

  /// Tempo mínimo nadando, para a carpa não piscar quando a rede é rápida.
  static const _minimo = Duration(milliseconds: 900);

  /// Quanto a rolagem elástica esticou além do topo, em pixels.
  final _esticado = ValueNotifier<double>(0);

  /// Vão mantido aberto durante a atualização, em pixels. Abre e fecha com
  /// mola, por isso pode passar um pouco do ponto (até ficar negativo).
  late final _aberto = AnimationController.unbounded(vsync: this);

  /// Nado contínuo, uma volta a cada 1,15 s; só roda durante a atualização.
  late final _nado = AnimationController(vsync: this, duration: const Duration(milliseconds: 1150));

  bool _armado = false;
  bool _atualizando = false;

  /// Ângulo em que a carpa estava ao soltar: o nado continua dali.
  double _giroInicial = 0;

  @override
  void dispose() {
    _esticado.dispose();
    _aberto.dispose();
    _nado.dispose();
    super.dispose();
  }

  static double _giroPuxando(double esticado) => esticado / _vao * 5.2;

  bool _aoRolar(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    _esticado.value = math.max(0.0, n.metrics.minScrollExtent - n.metrics.pixels);
    if (n is! ScrollUpdateNotification || _atualizando) return false;

    if (n.dragDetails != null) {
      final passou = _esticado.value >= _vao;
      // Um toque leve avisa que já dá para soltar.
      if (passou && !_armado) HapticFeedback.selectionClick();
      _armado = passou;
    } else if (_armado) {
      // O dedo soltou com a tela esticada o bastante.
      _armado = false;
      _atualizar();
    }
    return false;
  }

  Future<void> _atualizar() async {
    _atualizando = true;
    final reduzido = Movimento.reduzido(context);
    _giroInicial = _giroPuxando(_esticado.value);
    // A tela volta com o elástico e descansa no vão, com a carpa nadando.
    _aberto.value = _esticado.value;
    _molaAte(_vao);
    if (!reduzido) _nado.repeat();
    try {
      await Future.wait([
        widget.onRefresh(),
        if (!reduzido) Future<void>.delayed(_minimo),
      ]);
    } finally {
      _atualizando = false;
      if (mounted) _fechar();
    }
  }

  TickerFuture _molaAte(double destino) => _aberto.animateWith(
        SpringSimulation(
          RolagemElastica.mola(balanca: !Movimento.reduzido(context)),
          _aberto.value,
          destino,
          0,
        ),
      );

  /// A carpa continua nadando até o vão sumir, em vez de travar no meio.
  Future<void> _fechar() async {
    try {
      await _molaAte(0).orCancel;
    } on TickerCanceled {
      return; // outra atualização começou ou a tela saiu
    }
    _aberto.value = 0;
    _nado.stop();
  }

  Widget _carpa(BuildContext context) {
    final reduzido = Movimento.reduzido(context);
    final esticado = _esticado.value;
    final vao = math.max(esticado, _aberto.value);
    if (vao <= 0) return const SizedBox.shrink();
    final nadando = _nado.isAnimating;
    final s = (_nado.lastElapsedDuration?.inMilliseconds ?? 0) / 1000;
    final giro = nadando ? _giroInicial + _nado.value * 2 * math.pi : _giroPuxando(esticado);
    // Fica no meio do vão e cresce um pouco quando a tela estica além dele.
    return Align(
      alignment: Alignment.topCenter,
      child: Transform.translate(
        offset: Offset(0, (vao - 58) / 2),
        child: Semantics(
          label: _atualizando ? 'Atualizando' : null,
          child: Opacity(
            opacity: (vao / _vao).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: reduzido ? 1 : 1 + 0.3 * ((vao - _vao) / _vao).clamp(0.0, 1.0),
              child: Transform.rotate(
                angle: reduzido ? 0 : giro,
                child: SizedBox(
                  width: 58,
                  height: 58,
                  child: Align(
                    // Nada na borda do círculo; parada, fica no centro.
                    alignment: reduzido ? Alignment.center : const Alignment(0, -1.1),
                    child: Carpa(
                      largura: 42,
                      cauda: reduzido ? 0 : batidaDaCauda(nadando ? s : esticado / _vao * 1.6),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: AnimatedBuilder(
            animation: Listenable.merge([_esticado, _aberto, _nado]),
            builder: (context, _) => _carpa(context),
          ),
        ),
        AnimatedBuilder(
          animation: Listenable.merge([_esticado, _aberto]),
          // A lista já desce sozinha ao esticar; aqui só completamos o vão.
          builder: (_, child) => Transform.translate(
            offset: Offset(
              0,
              _aberto.value < 0 ? _aberto.value : math.max(0, _aberto.value - _esticado.value),
            ),
            child: child,
          ),
          child: NotificationListener<ScrollNotification>(
            onNotification: _aoRolar,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// Meta concluída
// ═══════════════════════════════════════════════════════════════════

/// A carpa atravessando um card, com ondas na água. [t] vai de 0 a 1.
class CarpaAtravessando extends StatelessWidget {
  final double t;

  const CarpaAtravessando({super.key, required this.t});

  static const _largura = 104.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final x = -_largura - 16 + t * (w + _largura + 32);
        final fase = t * 2 * math.pi;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(child: CustomPaint(painter: _OndasPainter(t))),
            Positioned(
              left: x,
              top: h / 2 - _largura * 0.24 + math.sin(fase) * math.min(30, h * 0.18),
              child: Transform.rotate(
                angle: math.cos(fase) * 20 * math.pi / 180,
                child: Carpa(largura: _largura, cauda: batidaDaCauda(t * 1.5)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _OndasPainter extends CustomPainter {
  final double t;

  const _OndasPainter(this.t);

  /// Lugar de cada onda (fração da largura) e quando começa.
  static const _ondas = [(0.2, 0.18), (0.5, 0.40), (0.78, 0.60)];

  @override
  void paint(Canvas canvas, Size size) {
    for (final (x, inicio) in _ondas) {
      final p = ((t - inicio) / 0.4).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      canvas.drawCircle(
        Offset(size.width * x, size.height / 2),
        72 * Movimento.suave.transform(p),
        Paint()
          ..color = const Color(0xff3478EE).withValues(alpha: 0.5 * (1 - p))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_OndasPainter old) => old.t != t;
}
