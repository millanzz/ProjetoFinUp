import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';

/// Uma série do gráfico: um valor por mês.
class SerieMeses {
  final String nome;
  final FinTone tone;
  final List<double> valores;

  const SerieMeses(this.nome, this.tone, this.valores);

  /// Azul para o que entra, coral para o que sai (contraste conferido nos dois temas).
  Color cor(FinColors c) => tone == FinTone.coral
      ? const Color(0xffD9694A)
      : c.corEntre(const Color(0xff3478EE), const Color(0xff4C8BF5));
}

/// Colunas por mês, com uma ou duas séries. Tocar ou arrastar escolhe um mês, e
/// os valores dele aparecem em cima, que é também a legenda.
class GraficoMeses extends StatefulWidget {
  final List<DateTime> meses;
  final List<SerieMeses> series;

  /// Fora do período do relatório, a coluna fica mais clara.
  final bool Function(DateTime mes) destaque;

  const GraficoMeses({
    super.key,
    required this.meses,
    required this.series,
    required this.destaque,
  });

  /// Valores redondos para o eixo, do zero até passar de [maximo].
  static List<double> eixo(double maximo) {
    if (maximo <= 0) return const [0];
    final bruto = maximo / 3;
    final base = math.pow(10, (math.log(bruto) / math.ln10).floor()).toDouble();
    final passo = [1, 2, 2.5, 5, 10].map((m) => m * base).firstWhere((p) => p >= bruto * 0.999);
    return [for (var i = 0; i <= (maximo / passo - 0.001).ceil(); i++) Fmt.centavos(i * passo)];
  }

  /// "800", "1,5 mil", "2 mi".
  static String curto(double v) {
    String n(double x) {
      final s = x.toStringAsFixed(x >= 100 ? 0 : 2).replaceAll('.', ',');
      return s.contains(',') ? s.replaceFirst(RegExp(r',?0+$'), '') : s;
    }

    if (v >= 1000000) return '${n(v / 1000000)} mi';
    return v >= 1000 ? '${n(v / 1000)} mil' : n(v);
  }

  @override
  State<GraficoMeses> createState() => _GraficoMesesState();
}

class _GraficoMesesState extends State<GraficoMeses> {
  late int _mes = widget.meses.length - 1;

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final mes = widget.meses[_mes];
    // Os rótulos do eixo crescem com a fonte, mas só até onde ainda cabem: o
    // valor exato está em cima, no tamanho escolhido pela pessoa.
    final escala = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${Fmt.nomeMes(mes)} de ${mes.year}',
          style: FinType.titleS.copyWith(color: c.text),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 18,
          runSpacing: 4,
          children: [
            for (final s in widget.series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: s.cor(c),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      '${s.nome}: ${Fmt.brl(s.valores[_mes])}',
                      style: FinType.bodyM.copyWith(color: c.textVar),
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 12),
        Semantics(
          label: 'Gráfico por mês. Os valores também estão em Mês a mês.',
          child: LayoutBuilder(
            builder: (context, box) {
              _ColunasPainter pintor(double t) => _ColunasPainter(
                meses: widget.meses,
                series: widget.series,
                destaque: [for (final m in widget.meses) widget.destaque(m)],
                escolhido: _mes,
                c: c,
                escala: escala,
                t: t,
              );
              void escolher(Offset p) {
                final i = pintor(1).mesEm(p.dx, box.maxWidth);
                if (i != _mes) setState(() => _mes = i);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => escolher(d.localPosition),
                onHorizontalDragUpdate: (d) => escolher(d.localPosition),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Movimento.de(context, Movimento.barra),
                  curve: Movimento.suave,
                  builder: (_, t, __) => CustomPaint(
                    size: Size(box.maxWidth, 150 + escala.scale(16)),
                    painter: pintor(t),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ColunasPainter extends CustomPainter {
  final List<DateTime> meses;
  final List<SerieMeses> series;
  final List<bool> destaque;
  final int escolhido;
  final FinColors c;
  final TextScaler escala;

  /// Quanto as colunas já cresceram (0 a 1).
  final double t;

  late final List<double> _eixo = GraficoMeses.eixo(
    series.expand((s) => s.valores).fold(0.0, math.max),
  );
  late final List<TextPainter> _marcas = [for (final v in _eixo) _texto(GraficoMeses.curto(v))];
  late final double _esquerda = _marcas.map((m) => m.width).reduce(math.max) + 10;

  _ColunasPainter({
    required this.meses,
    required this.series,
    required this.destaque,
    required this.escolhido,
    required this.c,
    required this.escala,
    required this.t,
  });

  TextPainter _texto(String s, {bool forte = false}) => TextPainter(
        text: TextSpan(
          text: s,
          style: FinType.labelS.copyWith(
            color: forte ? c.text : c.textVar,
            fontWeight: forte ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: escala,
      )..layout();

  int mesEm(double x, double largura) =>
      ((x - _esquerda) / ((largura - _esquerda) / meses.length))
          .floor()
          .clamp(0, meses.length - 1);

  @override
  void paint(Canvas canvas, Size size) {
    final topo = _marcas.first.height / 2;
    final base = size.height - _marcas.first.height - 8;
    final faixa = (size.width - _esquerda) / meses.length;
    double y(double v) => _eixo.last == 0 ? base : base - v / _eixo.last * (base - topo);

    // Mês escolhido: uma faixa discreta atrás das colunas.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(_esquerda + faixa * escolhido, topo, _esquerda + faixa * (escolhido + 1), base),
        const Radius.circular(8),
      ),
      Paint()..color = c.outlineVar.withValues(alpha: 0.45),
    );

    for (var i = 0; i < _eixo.length; i++) {
      final yy = y(_eixo[i]);
      canvas.drawLine(
        Offset(_esquerda, yy),
        Offset(size.width, yy),
        Paint()
          ..color = c.outlineVar
          ..strokeWidth = 1,
      );
      _marcas[i].paint(canvas, Offset(_esquerda - 10 - _marcas[i].width, yy - _marcas[i].height / 2));
    }

    final n = series.length;
    final largura = math.min(n == 1 ? 24.0 : 16.0, (faixa * 0.72 - 2 * (n - 1)) / n);
    for (var m = 0; m < meses.length; m++) {
      var x = _esquerda + faixa * (m + 0.5) - (largura * n + 2 * (n - 1)) / 2;
      for (final s in series) {
        final v = s.valores[m];
        if (v > 0) {
          // Um valor pequeno ainda aparece, com 2 px.
          final alto = math.max(2.0, (base - y(v)) * t);
          final raio = Radius.circular(math.min(4, math.min(alto, largura / 2)));
          canvas.drawRRect(
            RRect.fromRectAndCorners(Rect.fromLTWH(x, base - alto, largura, alto),
                topLeft: raio, topRight: raio),
            Paint()..color = s.cor(c).withValues(alpha: destaque[m] ? 1 : 0.4),
          );
        }
        x += largura + 2;
      }
    }

    // Nomes dos meses: o escolhido sempre, os outros só onde cabem.
    final nomes = [
      for (var m = 0; m < meses.length; m++)
        _texto(Fmt.mesesCurtos[meses[m].month - 1], forte: m == escolhido),
    ];
    Rect lugar(int m) {
      final p = nomes[m];
      final x = (_esquerda + faixa * (m + 0.5) - p.width / 2).clamp(0.0, size.width - p.width);
      return Rect.fromLTWH(x, base + 8, p.width, p.height);
    }

    final ocupados = <Rect>[lugar(escolhido).inflate(3)];
    nomes[escolhido].paint(canvas, lugar(escolhido).topLeft);
    for (var m = meses.length - 1; m >= 0; m--) {
      final onde = lugar(m);
      if (m == escolhido || ocupados.any(onde.overlaps)) continue;
      nomes[m].paint(canvas, onde.topLeft);
      ocupados.add(onde.inflate(3));
    }
  }

  @override
  bool shouldRepaint(_ColunasPainter old) =>
      old.t != t || old.escolhido != escolhido || old.series != series || old.c != c || old.escala != escala;
}
