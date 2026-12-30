import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/movimento.dart';
import 'fin_movimento.dart';
import 'fin_surface.dart';

enum FinButtonKind { primary, coral, soft, text, danger }

/// Botões do sistema: principal (azul), coral, suave (convexo) e texto.
class FinButton extends StatelessWidget {
  final FinButtonKind kind;
  final String label;
  final IconData? icon;
  final double height;
  final VoidCallback? onPressed;
  final bool loading;

  /// Deu certo: o indicador vira um ✓ (antes de a tela fechar).
  final bool concluido;
  final bool expand;

  const FinButton({
    super.key,
    required this.label,
    this.kind = FinButtonKind.primary,
    this.icon,
    this.height = 52,
    this.onPressed,
    this.loading = false,
    this.concluido = false,
    this.expand = false,
  });

  const FinButton.text({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.height = 40,
    bool danger = false,
  })  : kind = danger ? FinButtonKind.danger : FinButtonKind.text,
        loading = false,
        concluido = false,
        expand = false;

  bool get _colored => kind == FinButtonKind.primary || kind == FinButtonKind.coral;

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final ocupado = loading || concluido;
    final disabled = onPressed == null || ocupado;

    if (kind == FinButtonKind.text || kind == FinButtonKind.danger) {
      return _BotaoTexto(
        label: label,
        icon: icon,
        height: height,
        cor: kind == FinButtonKind.danger ? c.expense : c.primary,
        onPressed: onPressed,
      );
    }

    final fg = _colored ? Colors.white : c.primary;
    final textStyle = _colored
        ? FinType.titleS.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            shadows: FinFx.textOnColor(0.35),
          )
        : FinType.labelL.copyWith(color: c.primary, fontWeight: FontWeight.w700);

    final rotulo = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(
            icon,
            size: 20,
            color: fg,
            shadows: _colored ? FinFx.textOnColor(0.2) : null,
          ),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            style: textStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    final radius = BorderRadius.circular(height / 2 < 18 ? height / 2 : 18);
    final padding = EdgeInsets.only(
      left: icon != null ? 18 : 26,
      right: icon != null ? 22 : 26,
    );

    Widget superficie({
      required Widget child,
      required BorderRadius raio,
      required EdgeInsets margem,
      double? largura,
      bool centro = false,
    }) =>
        _colored
            ? FinSurface.colored(
                tone: kind == FinButtonKind.coral ? FinTone.coral : FinTone.primary,
                width: largura,
                height: height,
                borderRadius: raio,
                padding: margem,
                alignment: centro ? Alignment.center : null,
                onTap: disabled ? null : onPressed,
                child: child,
              )
            : FinSurface.convex(
                depth: 6,
                width: largura,
                height: height,
                borderRadius: raio,
                padding: margem,
                alignment: centro ? Alignment.center : null,
                onTap: disabled ? null : onPressed,
                child: child,
              );

    final opacidade = onPressed == null && !ocupado ? 0.6 : 1.0;
    if (!expand) {
      return Opacity(
        opacity: opacidade,
        child: superficie(
          raio: radius,
          margem: padding,
          child: Center(
            widthFactor: 1,
            child: loading ? _Giro(cor: fg) : rotulo,
          ),
        ),
      );
    }

    // Largura toda: ao salvar, o botão encolhe até virar um círculo com o
    // indicador e, se der certo, o ✓ se desenha dentro dele.
    return Semantics(
      liveRegion: ocupado,
      label: concluido ? 'Salvo' : (loading ? 'Salvando' : null),
      child: Opacity(
        opacity: opacidade,
        child: LayoutBuilder(
          builder: (context, box) => Ligado(
            ligado: ocupado,
            duracao: const Duration(milliseconds: 320),
            curva: Movimento.suave,
            builder: (context, t, _) => Center(
              heightFactor: 1,
              child: _PulsoAoConcluir(
                concluido: concluido,
                child: superficie(
                  largura: box.maxWidth + (height - box.maxWidth) * t,
                  raio: BorderRadius.lerp(radius, BorderRadius.circular(height / 2), t)!,
                  margem: EdgeInsets.lerp(padding, EdgeInsets.zero, t)!,
                  centro: true,
                  child: t < 0.5
                      ? Opacity(opacity: 1 - t * 2, child: rotulo)
                      : Opacity(
                          opacity: t * 2 - 1,
                          child: Ligado(
                            ligado: concluido,
                            duracao: const Duration(milliseconds: 300),
                            builder: (context, v, _) => v > 0
                                ? VistoDesenhado(t: v, size: 30, color: fg)
                                : _Giro(cor: fg),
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
}

class _Giro extends StatelessWidget {
  final Color cor;

  const _Giro({required this.cor});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2.4, color: cor),
      );
}

/// Cresce e volta uma vez quando a gravação dá certo.
class _PulsoAoConcluir extends StatelessWidget {
  final bool concluido;
  final Widget child;

  const _PulsoAoConcluir({required this.concluido, required this.child});

  @override
  Widget build(BuildContext context) {
    final parado = Movimento.reduzido(context);
    return Ligado(
      ligado: concluido,
      duracao: const Duration(milliseconds: 340),
      curva: Curves.easeInOut,
      child: child,
      // Sobe até 1,16 no meio do caminho e termina no tamanho normal.
      builder: (_, t, child) => Transform.scale(
        scale: parado ? 1 : 1 + 0.16 * 4 * t * (1 - t),
        child: child,
      ),
    );
  }
}

/// Botão de texto: afunda como os outros, mantendo o realce do Material.
class _BotaoTexto extends StatefulWidget {
  final String label;
  final IconData? icon;
  final double height;
  final Color cor;
  final VoidCallback? onPressed;

  const _BotaoTexto({
    required this.label,
    required this.icon,
    required this.height,
    required this.cor,
    required this.onPressed,
  });

  @override
  State<_BotaoTexto> createState() => _BotaoTextoState();
}

class _BotaoTextoState extends State<_BotaoTexto>
    with SingleTickerProviderStateMixin, Pressionavel {
  @override
  Widget build(BuildContext context) {
    final w = widget;
    return Opacity(
      opacity: w.onPressed == null ? 0.5 : 1,
      child: Transform.scale(
        scale: escala(context, 0.91),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTapDown: w.onPressed == null ? null : (_) => pressionar(),
          onTapUp: (_) => soltar(),
          onTapCancel: soltar,
          onTap: w.onPressed,
          child: SizedBox(
            height: w.height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (w.icon != null) ...[
                    Icon(w.icon, size: 20, color: w.cor),
                    const SizedBox(width: 8),
                  ],
                  Text(w.label, style: FinType.labelL.copyWith(color: w.cor)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botão de ícone 44×44 convexo (voltar, fechar).
class FinIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  const FinIconButton({super.key, required this.icon, this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final btn = FinSurface.convex(
      width: 44,
      height: 44,
      depth: 4,
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      alignment: Alignment.center,
      child: Icon(icon, size: 22, color: context.fin.text),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// Campo côncavo com rótulo interno (Figma: "Campo").
class FinField extends StatefulWidget {
  final String label;
  final String? hint;
  final TextEditingController controller;
  final IconData? icon;
  final bool obscure;
  final TextInputType? keyboardType;
  final String? helper;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final TextCapitalization textCapitalization;
  final List<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;

  /// Quando informado, o campo treme e mostra o motivo embaixo.
  final FinErro? erro;

  const FinField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.icon,
    this.obscure = false,
    this.keyboardType,
    this.helper,
    this.textInputAction,
    this.onSubmitted,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.inputFormatters,
    this.erro,
  });

  @override
  State<FinField> createState() => _FinFieldState();
}

class _FinFieldState extends State<FinField> {
  final _focus = FocusNode();
  late bool _oculto = widget.obscure;

  late bool _vazio = widget.controller.text.isEmpty;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_redesenhar);
    widget.controller.addListener(_aoEditar);
    widget.erro?.addListener(_redesenhar);
  }

  @override
  void didUpdateWidget(FinField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_aoEditar);
      widget.controller.addListener(_aoEditar);
      _vazio = widget.controller.text.isEmpty;
    }
    if (old.erro != widget.erro) {
      old.erro?.removeListener(_redesenhar);
      widget.erro?.addListener(_redesenhar);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_aoEditar);
    widget.erro?.removeListener(_redesenhar);
    _focus.dispose();
    super.dispose();
  }

  void _redesenhar() => setState(() {});

  void _aoEditar() {
    final vazio = widget.controller.text.isEmpty;
    if (vazio != _vazio) setState(() => _vazio = vazio);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final focado = _focus.hasFocus;
    final comErro = widget.erro?.ativo ?? false;
    final escala = MediaQuery.textScalerOf(context);
    // Com fonte muito ampliada o rótulo fica sempre em cima: grande, no
    // lugar do texto, ele não caberia no campo.
    final noAlto = focado || !_vazio || escala.scale(10) > 13;

    final campo = Ligado(
      ligado: focado,
      duracao: const Duration(milliseconds: 160),
      builder: (context, foco, _) {
        final base = comErro ? c.expense : c.textVar;
        final cor = Color.lerp(base, comErro ? c.expense : c.primary, foco)!;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: foco == 0
                ? const []
                : [
                    BoxShadow(
                      color: (comErro ? c.expense : const Color(0xff3B82F6))
                          .withValues(alpha: 0.28 * foco),
                      blurRadius: 14,
                      spreadRadius: 1,
                    ),
                  ],
          ),
          // Altura mínima (e não fixa) de 58: com a fonte do sistema ampliada o
          // campo cresce em vez de cortar o texto (DEF-12).
          child: FinSurface.pressed(
            borderRadius: BorderRadius.circular(16),
            border: comErro ? c.expense : null,
            padding: EdgeInsets.fromLTRB(widget.icon != null ? 14 : 18, 9, 16, 9),
            onTap: () => _focus.requestFocus(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 22, color: cor),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Ligado(
                      ligado: noAlto,
                      duracao: const Duration(milliseconds: 200),
                      curva: Movimento.suave,
                      builder: (context, alto, _) => Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Vazio, o rótulo ocupa o lugar do texto; ao focar, sobe.
                          Transform.translate(
                            offset: Offset(0, escala.scale(12) * (1 - alto)),
                            child: Transform.scale(
                              alignment: Alignment.centerLeft,
                              scale: 1 + (16 / 12 - 1) * (1 - alto),
                              child: Text(
                                widget.label,
                                style: FinType.bodyS.copyWith(
                                  color: cor,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                          TextField(
                            controller: widget.controller,
                            focusNode: _focus,
                            obscureText: _oculto,
                            keyboardType: widget.keyboardType,
                            textInputAction: widget.textInputAction,
                            onChanged: (_) => widget.erro?.limpar(),
                            onSubmitted: widget.onSubmitted,
                            textCapitalization: widget.textCapitalization,
                            autofillHints: widget.autofillHints,
                            inputFormatters: widget.inputFormatters,
                            style: FinType.bodyL.copyWith(color: c.text),
                            cursorColor: c.primary,
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              hintText: widget.hint,
                              hintStyle: FinType.bodyL.copyWith(
                                color: c.textVar.withValues(alpha: alto.clamp(0.0, 1.0)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.obscure)
                    GestureDetector(
                      onTap: () => setState(() => _oculto = !_oculto),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Icon(
                          _oculto ? Icons.visibility : Icons.visibility_off,
                          size: 22,
                          color: c.textVar,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );

    final erro = widget.erro;
    final completo = erro == null ? campo : ComErro(erro: erro, child: campo);
    if (widget.helper == null) return completo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        completo,
        // O motivo do erro ocupa o lugar da dica.
        if (erro?.mensagem == null)
          Padding(
            padding: const EdgeInsets.only(left: 16, top: 6),
            child: Text(widget.helper!, style: FinType.bodyS.copyWith(color: c.textVar)),
          ),
      ],
    );
  }
}

/// Seta que gira enquanto o seletor está aberto.
class SetaQueGira extends StatelessWidget {
  final bool aberto;
  final double size;
  final Color color;

  const SetaQueGira({super.key, required this.aberto, required this.size, required this.color});

  @override
  Widget build(BuildContext context) => AnimatedRotation(
        turns: aberto ? 0.5 : 0,
        duration: Movimento.de(context, const Duration(milliseconds: 260)),
        curve: Movimento.suave,
        child: Icon(Icons.expand_more, size: size, color: color),
      );
}

/// Campo côncavo que abre um seletor (ex.: data).
class FinPickerField extends StatefulWidget {
  final String label;
  final String value;
  final IconData icon;

  /// Abre o seletor; a seta fica virada até ele fechar.
  final Future<void> Function() onTap;

  const FinPickerField({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  @override
  State<FinPickerField> createState() => _FinPickerFieldState();
}

class _FinPickerFieldState extends State<FinPickerField> {
  bool _aberto = false;

  Future<void> _abrir() async {
    if (_aberto) return;
    setState(() => _aberto = true);
    try {
      await widget.onTap();
    } finally {
      if (mounted) setState(() => _aberto = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    // Altura mínima (e não fixa): com fonte ampliada o campo cresce (DEF-12)
    return FinSurface.pressed(
      borderRadius: BorderRadius.circular(16),
      padding: const EdgeInsets.fromLTRB(14, 9, 16, 9),
      onTap: _abrir,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Icon(widget.icon, size: 22, color: c.textVar),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.label,
                      style: FinType.bodyS.copyWith(
                          color: c.textVar, fontWeight: FontWeight.w500)),
                  TrocaTexto(widget.value, style: FinType.bodyL.copyWith(color: c.text)),
                ],
              ),
            ),
            SetaQueGira(aberto: _aberto, size: 22, color: c.textVar),
          ],
        ),
      ),
    );
  }
}

/// Texto curto que, ao mudar, sobe no lugar do anterior.
class TrocaTexto extends StatelessWidget {
  final String texto;
  final TextStyle style;
  final Alignment alinhamento;

  const TrocaTexto(
    this.texto, {
    super.key,
    required this.style,
    this.alinhamento = Alignment.centerLeft,
  });

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: Movimento.de(context, const Duration(milliseconds: 240)),
        reverseDuration: Movimento.de(context, const Duration(milliseconds: 90)),
        switchInCurve: Movimento.suave,
        layoutBuilder: (atual, anteriores) => Stack(
          alignment: alinhamento,
          children: [...anteriores, if (atual != null) atual],
        ),
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(a),
            child: child,
          ),
        ),
        child: Text(texto, key: ValueKey(texto), style: style),
      );
}

/// Chip de filtro (selecionado = azul com check). A cor se espalha a partir
/// do ponto tocado e o ✓ se desenha.
class FinChip extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// Tocar abre uma folha de opções: mostra uma seta para baixo.
  final bool abreOpcoes;

  const FinChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.abreOpcoes = false,
  });

  @override
  State<FinChip> createState() => _FinChipState();
}

class _FinChipState extends State<FinChip> {
  Offset? _toque;

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    const r = BorderRadius.all(Radius.circular(12));
    return Semantics(
      selected: widget.selected,
      child: Ligado(
        ligado: widget.selected,
        duracao: const Duration(milliseconds: 340),
        builder: (context, t, _) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            boxShadow: t == 0
                ? null
                : [
                    for (final s in FinFx.glow(c, FinColors.glowOf(FinTone.primary), 4))
                      s.scale(t),
                  ],
          ),
          child: FinSurface.convex(
            height: 34,
            depth: 4,
            borderRadius: r,
            onTapDown: (p) => _toque = p,
            onTap: widget.onTap,
            child: SizedBox(
              height: 34,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CorCheia(t: t, raio: r, origem: _toque),
                  ),
                  Padding(
                    padding: EdgeInsets.only(left: 14 - 4 * t, right: widget.abreOpcoes ? 8 : 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 22 * t,
                          child: OverflowBox(
                            alignment: Alignment.centerLeft,
                            minWidth: 16,
                            maxWidth: 16,
                            maxHeight: 16,
                            child: VistoDesenhado(t: (t - 0.3) / 0.7, size: 16),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FinType.labelL.copyWith(
                              color: Color.lerp(c.textVar, Colors.white, t),
                              fontWeight: t >= 0.5 ? FontWeight.w700 : FontWeight.w500,
                              shadows: t >= 0.5 ? FinFx.textOnColor(0.2) : null,
                            ),
                          ),
                        ),
                        if (widget.abreOpcoes)
                          Icon(
                            Icons.arrow_drop_down,
                            size: 20,
                            color: Color.lerp(c.textVar, Colors.white, t),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Preenchimento azul em relevo usado por chips, checkbox e ícones. Conforme
/// [t] vai de 0 a 1, a cor se espalha a partir de [origem] (ou do centro).
///
/// O desenho já sai com os cantos arredondados: o Impeller (motor gráfico do
/// Android) não aplica o recorte da peça a um degradê que a cobre inteira.
class CorCheia extends StatelessWidget {
  final double t;
  final BorderRadius raio;
  final Offset? origem;

  const CorCheia({super.key, required this.t, required this.raio, this.origem});

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.infinite,
        painter: _CorCheiaPainter(t.clamp(0.0, 1.0), raio, origem, context.fin.gPrimary),
      );
}

class _CorCheiaPainter extends CustomPainter {
  final double t;
  final BorderRadius raio;
  final Offset? origem;
  final List<Color> cores;

  const _CorCheiaPainter(this.t, this.raio, this.origem, this.cores);

  @override
  void paint(Canvas canvas, Size size) {
    if (t == 0) return;
    final area = Offset.zero & size;
    final peca = raio.toRRect(area);

    var forma = Path()..addRRect(peca);
    if (t < 1) {
      final o = origem ?? area.center;
      final alcance = [area.topLeft, area.topRight, area.bottomLeft, area.bottomRight]
          .map((p) => (p - o).distance)
          .reduce(math.max);
      forma = Path.combine(
        PathOperation.intersect,
        forma,
        Path()..addOval(Rect.fromCircle(center: o, radius: alcance * t)),
      );
    }
    for (final g in [FinFx.diag(cores), FinFx.gloss(0.24, 0.45)]) {
      canvas.drawPath(forma, Paint()..shader = g.createShader(area));
    }
  }

  @override
  bool shouldRepaint(_CorCheiaPainter old) =>
      old.t != t || old.raio != raio || old.origem != origem || old.cores != cores;
}

/// Caixa de seleção 22×22 em relevo.
class FinCheckbox extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const FinCheckbox({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    const r = BorderRadius.all(Radius.circular(7));
    return Semantics(
      checked: value,
      child: FinSurface.pressed(
        width: 22,
        height: 22,
        depth: 2,
        borderRadius: r,
        onTap: () => onChanged(!value),
        child: Ligado(
          ligado: value,
          duracao: const Duration(milliseconds: 300),
          builder: (_, t, __) => Stack(
            fit: StackFit.expand,
            children: [
              CorCheia(t: t / 0.7, raio: r),
              Center(child: VistoDesenhado(t: (t - 0.35) / 0.65, size: 16)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interruptor: trilho côncavo com botão convexo.
class FinSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const FinSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(!value);
      },
      child: SizedBox(
        width: 54,
        height: 32,
        child: Stack(
          children: [
            FinSurface.pressed(
              width: 54,
              height: 32,
              depth: 3,
              borderRadius: BorderRadius.circular(16),
            ),
            Ligado(
              ligado: value,
              curva: Movimento.suave,
              builder: (_, t, __) => Stack(
                children: [
                  Positioned(
                    left: 4 + 22 * t,
                    top: 4,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: Gradient.lerp(
                          FinFx.diag([c.gConvex[0], Color.lerp(c.gConvex[0], c.gConvex[1], 0.45)!, c.gConvex[1]]),
                          FinFx.diag(c.gPrimary),
                          t,
                        ),
                        boxShadow: BoxShadow.lerpList(
                          FinFx.raised(c, 3),
                          FinFx.glow(c, FinColors.glowOf(FinTone.primary), 3),
                          t,
                        ),
                      ),
                      foregroundDecoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: FinFx.gloss(c.entre(0.5, 0.08 + 0.42 * t), 0.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Avatar circular azul com as iniciais.
class FinAvatar extends StatelessWidget {
  /// Liga o avatar da Início ao do Perfil: um cresce até virar o outro.
  static const heroi = 'avatar-do-usuario';

  final String iniciais;
  final double size;
  final VoidCallback? onTap;

  const FinAvatar({super.key, required this.iniciais, this.size = 44, this.onTap});

  @override
  Widget build(BuildContext context) {
    final grande = size >= 80;
    return FinSurface.colored(
      width: size,
      height: size,
      depth: grande ? 12 : 5,
      borderRadius: BorderRadius.circular(size / 2),
      alignment: Alignment.center,
      onTap: onTap,
      child: Text(
        iniciais,
        style: (grande ? FinType.headlineL : FinType.labelL).copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          shadows: FinFx.textOnColor(grande ? 0.3 : 0.25),
        ),
      ),
    );
  }
}
