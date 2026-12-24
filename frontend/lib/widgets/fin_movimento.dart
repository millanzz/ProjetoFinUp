import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../core/app_theme.dart';
import '../core/movimento.dart';

/// Vai de 0 (desligado) a 1 (ligado) quando [ligado] muda.
/// Não anima na primeira montagem.
class Ligado extends StatelessWidget {
  final bool ligado;
  final Duration duracao;
  final Curve curva;
  final Widget Function(BuildContext context, double t, Widget? child) builder;
  final Widget? child;

  const Ligado({
    super.key,
    required this.ligado,
    required this.builder,
    this.duracao = Movimento.selecao,
    this.curva = Curves.easeOutCubic,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: ligado ? 1 : 0),
      duration: Movimento.de(context, duracao),
      curve: curva,
      builder: builder,
      child: child,
    );
  }
}

/// Pressão de uma peça: desce rápido ao toque e volta com mola.
///
/// O valor vai de 0 (solta) a 1 (no fundo) e, na volta, passa um pouco do 0.
/// Um toque curto ainda mostra a descida inteira.
mixin Pressionavel<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  AnimationController? _pressao;
  bool _segurando = false;

  /// Criado só no primeiro toque: a maioria das superfícies nunca é tocada.
  AnimationController get _controle => _pressao ??= AnimationController.unbounded(vsync: this)
    ..addListener(() => setState(() {}));

  double get pressao => _pressao?.value ?? 0;

  void pressionar() {
    if (_segurando) return;
    _segurando = true;
    _controle
        .animateTo(1, duration: const Duration(milliseconds: 90), curve: Curves.easeOut)
        .then((_) {
      if (!_segurando) _voltar();
    });
  }

  void soltar() {
    if (!_segurando) return;
    _segurando = false;
    // Ainda descendo: a volta começa quando chegar ao fundo.
    if (!_controle.isAnimating) _voltar();
  }

  void _voltar() {
    if (!mounted) return;
    _controle.animateTo(
      0,
      duration: const Duration(milliseconds: 340),
      curve: Movimento.reduzido(context) ? Curves.easeOut : Movimento.mola,
    );
  }

  /// Escala da peça para a [pressao] atual.
  double escala(BuildContext context, double fundo) =>
      Movimento.reduzido(context) ? 1 : 1 - (1 - fundo) * pressao;

  @override
  void dispose() {
    _pressao?.dispose();
    super.dispose();
  }
}

/// Dá um pulinho com amassado quando [ativo] passa a ser verdadeiro.
class Pulinho extends StatefulWidget {
  final bool ativo;
  final double altura;
  final Widget child;

  const Pulinho({super.key, required this.ativo, required this.child, this.altura = 13});

  @override
  State<Pulinho> createState() => _PulinhoState();
}

class _PulinhoState extends State<Pulinho> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 480));

  static Animatable<double> _passos(double inicio, double pico, double amassa) => TweenSequence([
        TweenSequenceItem(
          tween: Tween(begin: inicio, end: pico).chain(CurveTween(curve: Curves.easeOut)),
          weight: 34,
        ),
        TweenSequenceItem(
          tween: Tween(begin: pico, end: amassa).chain(CurveTween(curve: Curves.easeIn)),
          weight: 33,
        ),
        TweenSequenceItem(
          tween: Tween(begin: amassa, end: inicio).chain(CurveTween(curve: Curves.easeOut)),
          weight: 33,
        ),
      ]);

  static final _y = _passos(0, -1, 0);
  static final _sx = _passos(1, 1.16, 1.12);
  static final _sy = _passos(1, 1.16, 0.86);

  @override
  void didUpdateWidget(Pulinho old) {
    super.didUpdateWidget(old);
    if (widget.ativo && !old.ativo && !Movimento.reduzido(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, _y.evaluate(_c) * widget.altura),
        child: Transform(
          alignment: Alignment.bottomCenter,
          transform: Matrix4.diagonal3Values(_sx.evaluate(_c), _sy.evaluate(_c), 1),
          child: child,
        ),
      ),
    );
  }
}

/// Opção de uma folha entrando em sequência (sobe um pouco e aparece).
class EmSequencia extends StatelessWidget {
  final int indice;
  final Widget child;

  const EmSequencia({super.key, required this.indice, required this.child});

  @override
  Widget build(BuildContext context) {
    if (Movimento.reduzido(context)) return child;
    final int espera = 90 + math.min(indice * 24, 300);
    final total = espera + 300;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(espera / total, 1, curve: Movimento.suave),
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
      ),
    );
  }
}

/// Valor em dinheiro que corre até o total quando muda.
///
/// O espaço é sempre o do valor final, então nada em volta se mexe, e o
/// leitor de tela lê direto o total.
class ContaValor extends StatelessWidget {
  final double valor;
  final String Function(double v) formato;
  final TextStyle style;

  const ContaValor({super.key, required this.valor, required this.formato, required this.style});

  @override
  Widget build(BuildContext context) {
    final total = formato(valor);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: valor),
      duration: Movimento.de(context, Movimento.contagem),
      curve: Curves.easeOutQuart,
      builder: (context, v, _) {
        final agora = formato(v);
        final contando = agora != total;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Opacity(
              opacity: contando ? 0 : 1,
              alwaysIncludeSemantics: true,
              child: Text(total, style: style, maxLines: 1, softWrap: false),
            ),
            if (contando)
              Positioned(
                left: 0,
                top: 0,
                // Só um efeito visual: o texto de verdade é o total, acima.
                child: ExcludeSemantics(
                  child: RichText(
                    text: TextSpan(
                      text: agora,
                      style: DefaultTextStyle.of(context).style.merge(style),
                    ),
                    textScaler: MediaQuery.textScalerOf(context),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// ✓ desenhado aos poucos conforme [t] vai de 0 a 1.
class VistoDesenhado extends StatelessWidget {
  final double t;
  final double size;
  final Color color;

  const VistoDesenhado({super.key, required this.t, this.size = 16, this.color = Colors.white});

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _VistoPainter(t.clamp(0.0, 1.0), color),
      );
}

class _VistoPainter extends CustomPainter {
  final double t;
  final Color color;

  const _VistoPainter(this.t, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final s = size.width / 24;
    final linha = Path()
      ..moveTo(5 * s, 12.5 * s)
      ..lineTo(9.8 * s, 17.3 * s)
      ..lineTo(19.5 * s, 7 * s);
    final medida = linha.computeMetrics().first;
    canvas.drawPath(
      medida.extractPath(0, medida.length * t),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_VistoPainter old) => old.t != t || old.color != color;
}

/// Mancha de cor que se espalha a partir do ponto tocado.
class ManchaDeCor extends StatelessWidget {
  final double t;
  final Offset? origem;
  final Widget child;

  const ManchaDeCor({super.key, required this.t, required this.child, this.origem});

  @override
  Widget build(BuildContext context) => t <= 0
      ? const SizedBox.shrink()
      : t >= 1
          ? child
          : ClipPath(clipper: _Circulo(t, origem), child: child);
}

class _Circulo extends CustomClipper<Path> {
  final double t;
  final Offset? origem;

  const _Circulo(this.t, this.origem);

  @override
  Path getClip(Size size) {
    final o = origem ?? size.center(Offset.zero);
    final raio = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((p) => (p - o).distance).reduce(math.max);
    return Path()..addOval(Rect.fromCircle(center: o, radius: raio * t));
  }

  @override
  bool shouldReclip(_Circulo old) => old.t != t || old.origem != origem;
}

// ═══════════════════════════════════════════════════════════════════
// Erro no próprio campo
// ═══════════════════════════════════════════════════════════════════

/// Erro de um campo: quem valida chama [mostrar], o campo treme e exibe o
/// motivo; ao editar, chama-se [limpar].
class FinErro extends ChangeNotifier {
  String? _mensagem;
  bool _ativo = false;
  int _vez = 0;

  /// Motivo exibido embaixo do campo.
  String? get mensagem => _mensagem;

  /// Campo destacado (com ou sem motivo próprio).
  bool get ativo => _ativo;

  int get vez => _vez;

  /// Sem [mensagem], só treme e destaca (o motivo está em outro campo).
  void mostrar([String? mensagem]) {
    _mensagem = mensagem;
    _ativo = true;
    _vez++;
    notifyListeners();
  }

  void limpar() {
    if (!_ativo) return;
    _mensagem = null;
    _ativo = false;
    notifyListeners();
  }
}

/// Envolve um campo: treme e mostra o motivo quando [erro] é acionado.
class ComErro extends StatefulWidget {
  final FinErro erro;
  final Widget child;
  final double recuo;

  const ComErro({super.key, required this.erro, required this.child, this.recuo = 16});

  @override
  State<ComErro> createState() => _ComErroState();
}

class _ComErroState extends State<ComErro> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  static const _passos = <double>[0, -7, 6, -4, 3, 0];
  late int _vez = widget.erro.vez;

  @override
  void initState() {
    super.initState();
    widget.erro.addListener(_mudou);
  }

  @override
  void didUpdateWidget(ComErro old) {
    super.didUpdateWidget(old);
    if (old.erro != widget.erro) {
      old.erro.removeListener(_mudou);
      widget.erro.addListener(_mudou);
      _vez = widget.erro.vez;
    }
  }

  @override
  void dispose() {
    widget.erro.removeListener(_mudou);
    _c.dispose();
    super.dispose();
  }

  void _mudou() {
    setState(() {});
    if (widget.erro.vez == _vez) return;
    _vez = widget.erro.vez;
    if (!Movimento.reduzido(context)) _c.forward(from: 0);
    final msg = widget.erro.mensagem;
    if (msg == null) return;
    SemanticsService.sendAnnouncement(View.of(context), msg, Directionality.of(context));
    // Traz o campo para a tela se ele estiver rolado para fora.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final caixa = context.findRenderObject();
      if (caixa is! RenderBox || !caixa.hasSize) return;
      // Já conta com o espaço que o motivo vai ocupar embaixo.
      final area = Offset.zero & caixa.size;
      caixa.showOnScreen(
            rect: Rect.fromLTRB(area.left, area.top - 12, area.right, area.bottom + 32),
            duration: Movimento.de(context, const Duration(milliseconds: 260)),
            curve: Movimento.suave,
          );
    });
  }

  double get _desvio {
    if (!_c.isAnimating) return 0;
    final p = _c.value * (_passos.length - 1);
    final i = math.min(p.floor(), _passos.length - 2);
    return lerpDouble(_passos[i], _passos[i + 1], p - i)!;
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.erro.mensagem;
    final cor = context.fin.expense;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (_, child) =>
              Transform.translate(offset: Offset(_desvio, 0), child: child),
        ),
        AnimatedSize(
          duration: Movimento.de(context, const Duration(milliseconds: 200)),
          curve: Movimento.suave,
          alignment: Alignment.topCenter,
          child: msg == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: EdgeInsets.fromLTRB(widget.recuo, 6, 8, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline, size: 16, color: cor),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          msg,
                          style: FinType.bodyS.copyWith(color: cor, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// Listas que se ajustam
// ═══════════════════════════════════════════════════════════════════

/// Item de lista que abre espaço quando acabou de ser criado e encolhe
/// quando está sendo excluído (ver [ListasVivas]).
class LinhaViva extends StatefulWidget {
  final String chave;
  final Widget child;

  LinhaViva({required this.chave, required this.child}) : super(key: ValueKey(chave));

  @override
  State<LinhaViva> createState() => _LinhaVivaState();
}

class _LinhaVivaState extends State<LinhaViva> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  bool _saindo = false;

  @override
  void initState() {
    super.initState();
    final nova = ListasVivas.ehNovo(widget.chave);
    _c = AnimationController(
      vsync: this,
      value: nova ? 0 : 1,
      duration: const Duration(milliseconds: 600),
      reverseDuration: Movimento.linhaSai,
    );
    // Numa aba escondida o relógio fica parado: a entrada toca quando ela abre.
    if (nova) _c.forward();
    ListasVivas.saindo.addListener(_conferir);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Movimento.reduzido(context) && !_saindo) _c.value = 1;
  }

  void _conferir() {
    final sai = ListasVivas.saindo.value.contains(widget.chave);
    if (sai == _saindo) return;
    setState(() => _saindo = sai);
    if (Movimento.reduzido(context)) return;
    sai ? _c.reverse(from: 1) : _c.forward();
  }

  @override
  void dispose() {
    ListasVivas.saindo.removeListener(_conferir);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: IgnorePointer(ignoring: _saindo, child: widget.child),
      builder: (_, child) {
        final t = _c.value;
        // Entrando: espera 20%, abre o espaço e aparece.
        // Saindo (de 1 a 0): some para a esquerda e depois o espaço fecha.
        final altura = _saindo
            ? Curves.easeInOut.transform((t / 0.55).clamp(0.0, 1.0))
            : Movimento.suave.transform(((t - 0.2) / 0.55).clamp(0.0, 1.0));
        final opacidade =
            _saindo ? ((t - 0.5) / 0.5).clamp(0.0, 1.0) : ((t - 0.45) / 0.55).clamp(0.0, 1.0);
        // A mesma árvore sempre: trocar a estrutura recriaria a linha.
        return ClipRect(
          clipper: _Corte(t < 1),
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: altura,
            child: Opacity(
              opacity: opacidade,
              child: Transform.translate(
                offset: Offset(_saindo ? -40 * (1 - opacidade) : 0, 0),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Corta só a altura enquanto a linha abre ou fecha; as sombras dos lados
/// (e todas, com a linha parada) continuam aparecendo.
class _Corte extends CustomClipper<Rect> {
  final bool animando;

  const _Corte(this.animando);

  @override
  Rect getClip(Size size) {
    final v = animando ? 0.0 : 60.0;
    return Rect.fromLTRB(-60, -v, size.width + 60, size.height + v);
  }

  @override
  bool shouldReclip(_Corte old) => old.animando != animando;
}

// ═══════════════════════════════════════════════════════════════════
// Abas
// ═══════════════════════════════════════════════════════════════════

/// Mantém todas as abas vivas e, ao trocar, faz o conteúdo entrar do lado
/// da aba escolhida. As abas escondidas não gastam animação.
class AbasAnimadas extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const AbasAnimadas({super.key, required this.index, required this.children});

  @override
  State<AbasAnimadas> createState() => _AbasAnimadasState();
}

class _AbasAnimadasState extends State<AbasAnimadas> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  )..addStatusListener((s) {
      if (s == AnimationStatus.completed) setState(() => _anterior = null);
    });
  int? _anterior;
  int _lado = 1;

  @override
  void didUpdateWidget(AbasAnimadas old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    _anterior = Movimento.reduzido(context) ? null : old.index;
    _lado = widget.index > old.index ? 1 : -1;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parado = Movimento.reduzido(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++) _aba(i, parado),
      ],
    );
  }

  Widget _aba(int i, bool parado) {
    final atual = i == widget.index;
    final saindo = i == _anterior;
    return Offstage(
      key: ValueKey(i),
      offstage: !atual && !saindo,
      child: TickerMode(
        enabled: atual,
        child: IgnorePointer(
          ignoring: !atual,
          child: ExcludeFocus(
            excluding: !atual,
            child: AnimatedBuilder(
              animation: _c,
              child: RepaintBoundary(child: widget.children[i]),
              builder: (_, child) {
                final entra = Movimento.suave.transform(_c.value);
                final sai = (_c.value / 0.4).clamp(0.0, 1.0);
                final opacidade = atual ? entra : (saindo ? 1 - sai : 1.0);
                final dx = parado
                    ? 0.0
                    : atual
                        ? _lado * 26 * (1 - entra)
                        : (saindo ? -_lado * 18 * sai : 0.0);
                return Opacity(
                  opacity: opacidade.clamp(0.0, 1.0),
                  child: Transform.translate(offset: Offset(dx, 0), child: child),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
