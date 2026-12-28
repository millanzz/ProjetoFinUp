import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';
import '../services/previsao.dart';
import 'fin_controls.dart';
import 'fin_movimento.dart';
import 'fin_surface.dart';

/// Card de saldo da Início. Mostra um valor por vez: o que a pessoa tem hoje
/// ou o que deve ter no fim do mês. As caixas acompanham: o que ainda falta
/// receber e pagar, ou tudo o que deve entrar e sair no mês.
class SaldoCard extends StatefulWidget {
  final Previsao previsao;
  final DateTime hoje;

  const SaldoCard({super.key, required this.previsao, required this.hoje});

  @override
  State<SaldoCard> createState() => _SaldoCardState();
}

class _SaldoCardState extends State<SaldoCard> {
  bool _fimDoMes = false;

  Widget _aba(String texto, bool fimDoMes) {
    final ativa = _fimDoMes == fimDoMes;
    return Expanded(
      child: Semantics(
        button: true,
        selected: ativa,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _fimDoMes = fimDoMes),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: AnimatedContainer(
              duration: Movimento.de(context, Movimento.selecao),
              constraints: const BoxConstraints(minHeight: 40),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: Colors.white.withValues(alpha: ativa ? 0.95 : 0),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  texto,
                  style: FinType.labelL.copyWith(
                    color: ativa ? const Color(0xff1C3F9E) : Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "1 dez", "Hoje" e "31 dez" embaixo da linha. No começo e no fim do mês,
  /// "Hoje" ficaria em cima da ponta, então fica só ele.
  Widget _dias(BuildContext context) {
    final p = widget.previsao;
    final mes = Fmt.mesesCurtos[widget.hoje.month - 1];
    final fim = DateTime(widget.hoje.year, widget.hoje.month + 1, 0).day;
    final estilo = FinType.labelS.copyWith(color: Colors.white.withValues(alpha: 0.75));
    final onde = (p.passado.length - 1) / math.max(1, p.passado.length + p.futuro.length - 1);
    final folga = 0.14 * MediaQuery.textScalerOf(context).scale(1);
    return Stack(
      children: [
        // Sempre presentes para a altura não mudar; somem quando não cabem.
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(onde < folga ? '' : '1 $mes', style: estilo),
            Text(1 - onde < folga ? '' : '$fim $mes', style: estilo),
          ],
        ),
        Align(
          alignment: Alignment(2 * onde - 1, 0),
          child: Text(
            'Hoje',
            style: estilo.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.previsao;
    final valor = _fimDoMes ? p.fimDoMes : p.saldoHoje;
    final rotulo = valor < 0
        ? (_fimDoMes ? 'Deve terminar com' : 'Seu saldo')
        : (_fimDoMes ? 'Deve sobrar' : 'Você tem');

    return FinGradCard(
      tone: FinTone.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              color: const Color(0xff0B2A7A).withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [_aba('Hoje', false), _aba('Fim do mês', true)]),
          ),
          const SizedBox(height: 16),
          TrocaTexto(
            rotulo,
            style: FinType.bodyM.copyWith(
              color: const Color(0xffEEF4FF),
              shadows: FinFx.textOnColor(0.45),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: ContaValor(
              valor: valor,
              formato: Fmt.comSinal,
              style: FinType.displayS.copyWith(
                color: Colors.white,
                shadows: FinFx.textOnColor(0.35),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 64,
            // A chave muda só quando o saldo muda: aí a linha se desenha de novo.
            child: TweenAnimationBuilder<double>(
              key: ValueKey(Object.hash(Object.hashAll(p.passado), Object.hashAll(p.futuro))),
              tween: Tween(begin: 0, end: 1),
              duration: Movimento.de(context, const Duration(milliseconds: 1100)),
              builder: (_, t, __) =>
                  CustomPaint(painter: _LinhaPrevistaPainter(p.passado, p.futuro, t)),
            ),
          ),
          const SizedBox(height: 4),
          _dias(context),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _Caixa(
                  label: _fimDoMes ? 'Entradas previstas' : 'A receber',
                  valor: _fimDoMes ? p.entradasPrevistas : p.aReceber,
                  icon: Icons.arrow_downward,
                  iconColor: const Color(0xffD6E6FF),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Caixa(
                  label: _fimDoMes ? 'Saídas previstas' : 'A pagar',
                  valor: _fimDoMes ? p.saidasPrevistas : p.aPagar,
                  icon: Icons.arrow_upward,
                  iconColor: const Color(0xffFFD3C4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Caixa extends StatelessWidget {
  final String label;
  final double valor;
  final IconData icon;
  final Color iconColor;

  const _Caixa({
    required this.label,
    required this.valor,
    required this.icon,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: iconColor),
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: TrocaTexto(
                    label,
                    style: FinType.bodyS.copyWith(color: Colors.white.withValues(alpha: 0.85)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: ContaValor(
              valor: valor,
              formato: Fmt.brl,
              style: FinType.titleM.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                shadows: FinFx.textOnColor(0.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Saldo dia a dia: linha cheia até hoje e tracejada até o fim do mês.
class _LinhaPrevistaPainter extends CustomPainter {
  final List<double> passado;
  final List<double> futuro;

  /// Quanto da linha já foi desenhado (0 a 1).
  final double t;

  _LinhaPrevistaPainter(this.passado, this.futuro, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final pontos = [...passado, ...futuro];
    if (pontos.length < 2) return;
    final cw = size.width, ch = size.height;
    final maxV = pontos.reduce(math.max);
    final minV = math.min(0.0, pontos.reduce(math.min));
    final faixa = (maxV - minV).abs() < 0.01 ? 1.0 : maxV - minV;
    final base = ch - 6;

    final xy = <Offset>[
      for (var i = 0; i < pontos.length; i++)
        Offset(
          i / (pontos.length - 1) * cw,
          base - ((pontos[i] - minV) / faixa) * (ch - 14),
        ),
    ];
    final hoje = xy[passado.length - 1];

    Path caminho(Iterable<Offset> pts) {
      final c = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        c.lineTo(p.dx, p.dy);
      }
      return c;
    }

    final linha = caminho(xy.take(passado.length));
    final prevista = caminho(xy.skip(passado.length - 1));
    final area = Path.from(linha)
      ..lineTo(hoje.dx, base)
      ..lineTo(0, base)
      ..close();

    final corre = Movimento.corrida.transform((t / 0.82).clamp(0.0, 1.0));
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(-10, -10, (cw + 20) * corre - 10, ch + 10));
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.32),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Offset.zero & size),
    );

    final traco = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;

    canvas.drawPath(
      linha.shift(const Offset(0, 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = const Color(0xff0B2A7A).withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawPath(linha, traco);

    traco.color = Colors.white.withValues(alpha: 0.75);
    for (final m in prevista.computeMetrics()) {
      for (var d = 8.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, math.min(d + 3.5, m.length)), traco);
      }
    }
    canvas.restore();

    // Cada ponto só aparece quando a linha chega até ele.
    void ponto(Offset onde, double chegada, void Function(double escala) desenhar) {
      final e = Movimento.suave.transform(((corre - chegada) / 0.12).clamp(0.0, 1.0));
      if (e > 0) desenhar(e);
    }

    if (futuro.isNotEmpty) {
      ponto(xy.last, 0.88, (e) {
        canvas.drawCircle(xy.last, 4 * e, Paint()..color = const Color(0xff2A57C9));
        canvas.drawCircle(
          xy.last,
          4 * e,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = Colors.white,
        );
      });
    }
    ponto(hoje, math.min(0.88, hoje.dx / cw), (e) {
      canvas.drawCircle(
        hoje,
        8 * e,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.7)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawCircle(hoje, 5 * e, Paint()..color = Colors.white);
    });
  }

  @override
  bool shouldRepaint(_LinhaPrevistaPainter old) =>
      old.passado != passado || old.futuro != futuro || old.t != t;
}
