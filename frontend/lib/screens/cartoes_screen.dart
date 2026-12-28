import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/cartao_model.dart';
import '../services/api_client.dart';
import '../services/cartao_service.dart';
import '../services/lancamento_service.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/cartao_form.dart';
import '../widgets/cartao_resumo.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_surface.dart';
import 'fatura_screen.dart';

/// Cartões cadastrados, com a fatura e o limite de cada um.
class CartoesScreen extends StatefulWidget {
  const CartoesScreen({super.key});

  @override
  State<CartoesScreen> createState() => _CartoesScreenState();
}

class _CartoesScreenState extends State<CartoesScreen> {
  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() => recarregarComAviso(
        context,
        () => Future.wait([CartaoService.carregar(), LancamentoService.carregarSeDesatualizado()]),
        temDados: () => CartaoService.carregado,
      );

  Future<void> _novo() async {
    final c = await abrirCartao(context);
    if (c != null && mounted) showFinSnack(context, 'Cartão salvo');
  }

  Future<void> _reativar(CartaoModel c) async {
    try {
      await CartaoService.reativar(c);
      if (mounted) showFinSnack(context, '${c.nome} voltou para as novas compras');
    } on ApiException catch (e) {
      if (mounted) showFinSnack(context, e.message, erro: true);
    }
  }

  void _abrir(CartaoModel c) => FaturaScreen.abrir(context, c, faturaEmDestaque(c).mes);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(
            [CartaoService.revisao, CartaoService.falha, LancamentoService.revisao]),
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final c = context.fin;
    final falha = CartaoService.falha.value;
    final ativos = CartaoService.ativos;
    final arquivados = CartaoService.cartoes.where((x) => x.arquivado).toList();
    return FinScaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const FinTopBar(title: 'Cartões', lead: Icons.arrow_back),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!CartaoService.carregado && falha != null)
                  AvisoFalha(falha: falha, tentarDeNovo: _carregar)
                else if (!CartaoService.carregado)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 60),
                    child: Center(child: CircularProgressIndicator(color: c.primary)),
                  )
                else ...[
                  if (ativos.isEmpty)
                    const EmptyCard(
                      icon: Icons.credit_card,
                      texto: 'Nenhum cartão ainda. Cadastre um para cada compra cair na fatura certa.',
                    )
                  else
                    ListCard(
                      inset: 72,
                      rows: [for (final x in ativos) CartaoRow(cartao: x, onTap: () => _abrir(x))],
                    ),
                  const SizedBox(height: 18),
                  FinButton(label: 'Novo cartão', icon: Icons.add, expand: true, onPressed: _novo),
                  if (arquivados.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    const SectionHead(title: 'Arquivados'),
                    const SizedBox(height: 10),
                    ListCard(
                      inset: 72,
                      rows: [
                        for (final x in arquivados)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              CartaoRow(cartao: x, onTap: () => _abrir(x)),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 12, bottom: 6),
                                  child: FinButton.text(
                                    label: 'Usar de novo',
                                    icon: Icons.unarchive_outlined,
                                    onPressed: () => _reativar(x),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
