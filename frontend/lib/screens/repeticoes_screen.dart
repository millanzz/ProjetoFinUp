import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/repeticao_model.dart';
import '../services/api_client.dart';
import '../services/repeticao_service.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_surface.dart';

/// Contas e receitas que se repetem: ver, pausar, retomar e encerrar.
class RepeticoesScreen extends StatefulWidget {
  const RepeticoesScreen({super.key});

  @override
  State<RepeticoesScreen> createState() => _RepeticoesScreenState();
}

class _RepeticoesScreenState extends State<RepeticoesScreen> {
  List<RepeticaoModel>? _itens;
  ApiException? _falha;

  /// Uma mudança por vez: ignora o segundo toque.
  bool _mudando = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() => recarregarComAviso(
        context,
        () async {
          if (_falha != null) setState(() => _falha = null);
          try {
            final itens = await RepeticaoService.listar();
            if (mounted) setState(() => _itens = itens);
          } catch (e) {
            if (mounted) {
              setState(() => _falha =
                  e is ApiException ? e : ApiException('Não foi possível carregar as repetições.'));
            }
            rethrow;
          }
        },
        temDados: () => _itens != null,
      );

  Future<void> _mudar(Future<void> Function() gravar, String feito) async {
    if (_mudando) return;
    _mudando = true;
    try {
      await gravar();
      if (mounted) showFinSnack(context, feito);
    } on ApiException catch (e) {
      if (mounted) showFinSnack(context, e.message, erro: true);
    } catch (_) {
      if (mounted) showFinSnack(context, 'Não foi possível alterar. Tente novamente.', erro: true);
    } finally {
      _mudando = false;
    }
    if (mounted) await _carregar();
  }

  Future<void> _confirmarPausa(RepeticaoModel r) async {
    final ok = await finConfirm(
      context,
      titulo: 'Pausar repetição',
      mensagem: '"${r.titulo}" para de se repetir, e as que ainda vão vencer saem da lista. '
          'As anteriores continuam. Você pode retomar quando quiser.',
      confirmar: 'Pausar',
    );
    if (ok) await _mudar(() => RepeticaoService.pausar(r, true), 'Repetição pausada');
  }

  Future<void> _confirmarFim(RepeticaoModel r) async {
    final ok = await finConfirm(
      context,
      titulo: 'Encerrar repetição',
      mensagem: '"${r.titulo}" deixa de se repetir de vez, e as que ainda vão vencer saem da lista. '
          'As anteriores continuam.',
      confirmar: 'Encerrar',
    );
    if (ok) await _mudar(() => RepeticaoService.encerrar(r), 'Repetição encerrada');
  }

  void _menu(RepeticaoModel r) {
    showFinSheet<void>(
      context: context,
      builder: (ctx, _) {
        final c = ctx.fin;
        void escolher(void Function() acao) {
          Navigator.pop(ctx);
          acao();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(r.titulo, style: FinType.titleM.copyWith(color: c.text)),
            Text(
              '${r.isReceita ? '+' : '−'} ${Fmt.brl(r.valor)} · ${r.frequencia.rotulo}',
              style: FinType.bodyM.copyWith(color: c.textVar),
            ),
            const SizedBox(height: 12),
            SheetAction(
              icon: r.pausada ? Icons.play_arrow : Icons.pause,
              label: r.pausada ? 'Retomar' : 'Pausar',
              onTap: () => escolher(() => r.pausada
                  ? _mudar(() => RepeticaoService.pausar(r, false), 'Repetição retomada')
                  : _confirmarPausa(r)),
            ),
            SheetAction(
              icon: Icons.stop_circle_outlined,
              label: 'Encerrar',
              perigo: true,
              onTap: () => escolher(() => _confirmarFim(r)),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    final itens = _itens;
    return FinScaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const FinTopBar(title: 'Contas que se repetem', lead: Icons.arrow_back),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (itens == null && _falha != null)
                  AvisoFalha(falha: _falha!, tentarDeNovo: _carregar)
                else if (itens == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 60),
                    child: Center(child: CircularProgressIndicator(color: c.primary)),
                  )
                else if (itens.isEmpty)
                  const EmptyCard(
                    icon: Icons.event_repeat,
                    texto: 'Nada se repete ainda. Ao lançar uma conta ou receita, ligue "Repetir".',
                  )
                else ...[
                  ListCard(rows: [for (final r in itens) _linha(c, r)]),
                  const SizedBox(height: 12),
                  Text(
                    'Para mudar o valor ou a data, edite um lançamento e escolha "Esta e as próximas".',
                    style: FinType.bodyM.copyWith(color: c.textVar),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _linha(FinColors c, RepeticaoModel r) => InkWell(
        onTap: () => _menu(r),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Emblem.categoria(r.categoria, size: 42),
              const SizedBox(width: 14),
              Expanded(
                // Wrap: com título longo ou fonte grande, o valor desce.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.titulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FinType.bodyL.copyWith(color: c.text, fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 2),
                        Text([r.frequencia.rotulo, if (r.cartaoNome != null) r.cartaoNome].join(' · '),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: FinType.bodyM.copyWith(color: c.textVar)),
                        if (r.pausada || r.proxima != null)
                          Text(
                            r.pausada ? 'Pausada' : 'Próxima em ${Fmt.dataCurta(r.proxima!)}',
                            style: FinType.bodyM.copyWith(color: c.textVar),
                          ),
                      ],
                    ),
                    Text(
                      '${r.isReceita ? '+' : '−'} ${Fmt.brl(r.valor)}',
                      style: FinType.titleS.copyWith(
                        color: r.pausada ? c.textVar : (r.isReceita ? c.income : c.expense),
                        fontWeight: FontWeight.w700,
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
