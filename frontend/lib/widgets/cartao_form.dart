import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/chave_envio.dart';
import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/cartao_model.dart';
import '../services/api_client.dart';
import '../services/cartao_service.dart';
import 'fin_controls.dart';
import 'fin_feedback.dart';
import 'fin_movimento.dart';

/// Folha para cadastrar um cartão ou editar [cartao]. Devolve o cartão salvo.
Future<CartaoModel?> abrirCartao(BuildContext context, {CartaoModel? cartao}) =>
    showFinSheet<CartaoModel>(
      context: context,
      builder: (_, __) => _FormCartao(cartao: cartao),
    );

class _FormCartao extends StatefulWidget {
  final CartaoModel? cartao;

  const _FormCartao({this.cartao});

  @override
  State<_FormCartao> createState() => _FormCartaoState();
}

class _FormCartaoState extends State<_FormCartao> {
  late final _nome = TextEditingController(text: widget.cartao?.nome);
  late final _fecha = TextEditingController(text: widget.cartao?.fechamento.toString());
  late final _vence = TextEditingController(text: widget.cartao?.vencimento.toString());
  late final _limite = TextEditingController(
    text: widget.cartao?.limite == null ? '' : Fmt.valorCampo(widget.cartao!.limite!),
  );
  final _erroNome = FinErro();
  final _erroFecha = FinErro();
  final _erroVence = FinErro();
  final _erroLimite = FinErro();

  /// A mesma em todas as tentativas de salvar este formulário.
  final _chaveEnvio = novaChaveEnvio();
  bool _salvando = false;

  @override
  void initState() {
    super.initState();
    for (final (campo, erro) in [
      (_nome, _erroNome), (_fecha, _erroFecha), (_vence, _erroVence), (_limite, _erroLimite),
    ]) {
      campo.addListener(() {
        erro.limpar();
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_nome, _fecha, _vence, _limite]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _dia(TextEditingController campo) {
    final d = int.tryParse(campo.text);
    return d != null && d >= 1 && d <= 31 ? d : null;
  }

  /// Mostra na prática o que os dias digitados querem dizer.
  String get _exemplo {
    final fecha = _dia(_fecha), vence = _dia(_vence);
    if (fecha == null || vence == null) {
      return 'Os dois dias aparecem na fatura ou no aplicativo do cartão.';
    }
    final c = CartaoModel(id: '', nome: '', fechamento: fecha, vencimento: vence);
    final mes = c.faturaDe(Relogio.hoje);
    return 'Uma compra de hoje cai na fatura que vence em ${Fmt.dataCurta(c.venceEm(mes))}.';
  }

  Future<void> _salvar() async {
    final nome = _nome.text.trim();
    final fecha = _dia(_fecha), vence = _dia(_vence);
    final limite = _limite.text.trim().isEmpty ? null : Fmt.parseValor(_limite.text);
    if (nome.isEmpty) return _erroNome.mostrar('Dê um nome ao cartão.');
    if (fecha == null) return _erroFecha.mostrar('Informe um dia de 1 a 31.');
    if (vence == null) return _erroVence.mostrar('Informe um dia de 1 a 31.');
    if (_limite.text.trim().isNotEmpty && (limite == null || limite <= 0)) {
      return _erroLimite.mostrar('Informe um valor válido ou deixe em branco.');
    }

    FocusScope.of(context).unfocus();
    setState(() => _salvando = true);
    try {
      final c = widget.cartao;
      final salvo = c == null
          ? await CartaoService.criar(
              nome: nome, fechamento: fecha, vencimento: vence, limite: limite, chaveEnvio: _chaveEnvio)
          : await CartaoService.editar(c,
              nome: nome, fechamento: fecha, vencimento: vence, limite: limite);
      if (mounted) Navigator.pop(context, salvo);
    } catch (e) {
      if (!mounted) return;
      setState(() => _salvando = false);
      _erroNome.mostrar(e is ApiException ? e.message : 'Não foi possível salvar. Tente novamente.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final editando = widget.cartao != null;
    Widget dia(String label, TextEditingController campo, FinErro erro) => FinField(
          label: label,
          controller: campo,
          erro: erro,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(2),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(editando ? 'Editar cartão' : 'Novo cartão',
            style: FinType.titleL.copyWith(color: c.text)),
        const SizedBox(height: 4),
        Text(
          'Só o apelido e os dias. O número do cartão não é necessário.',
          style: FinType.bodyM.copyWith(color: c.textVar),
        ),
        const SizedBox(height: 18),
        FinField(
          label: 'Nome',
          hint: 'Ex.: Cartão do dia a dia',
          controller: _nome,
          erro: _erroNome,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(40)],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: dia('Fecha no dia', _fecha, _erroFecha)),
            const SizedBox(width: 12),
            Expanded(child: dia('Vence no dia', _vence, _erroVence)),
          ],
        ),
        const SizedBox(height: 14),
        FinField(
          label: 'Limite (opcional)',
          controller: _limite,
          erro: _erroLimite,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 12),
        Text(_exemplo, style: FinType.bodyM.copyWith(color: c.textVar)),
        if (editando) ...[
          const SizedBox(height: 6),
          Text(
            'O fechamento novo vale para as próximas compras. As que já estão numa fatura não mudam.',
            style: FinType.bodyM.copyWith(color: c.textVar),
          ),
        ],
        const SizedBox(height: 18),
        FinButton(
          label: editando ? 'Salvar alterações' : 'Salvar cartão',
          height: 52,
          expand: true,
          loading: _salvando,
          onPressed: _salvar,
        ),
      ],
    );
  }
}
