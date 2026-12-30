import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_routes.dart';
import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';
import '../core/transicoes.dart';
import '../models/lancamento_model.dart';
import '../screens/lancamento_form_screen.dart';
import '../screens/fatura_screen.dart';
import '../services/api_client.dart';
import '../services/cartao_service.dart';
import '../services/lancamento_service.dart';
import 'fin_controls.dart';
import 'fin_feedback.dart';
import 'fin_movimento.dart';
import 'antecipar_parcelas.dart';
import 'fin_surface.dart';

/// Fluxos de lançamento usados em várias telas.
class LancamentoAcoes {
  LancamentoAcoes._();

  /// Abre o formulário de criação e, ao salvar, mostra a snackbar
  /// "Despesa salva · Desfazer". O formulário nasce de [origem] (o botão).
  static Future<void> novo(
    BuildContext context,
    TipoLancamento tipo, {
    bool acimaDoFab = false,
    BuildContext? origem,
  }) async {
    final criado = await Navigator.push<Object?>(
      context,
      RotaExpandir(
        origem: origem,
        tone: tipo == TipoLancamento.receita ? FinTone.primary : FinTone.coral,
        builder: (_) => LancamentoFormScreen(tipo: tipo),
      ),
    );
    // Se uma tentativa ficou sem resposta, busca o que o servidor gravou.
    LancamentoService.carregarSeDesatualizado().catchError((_) {});
    if (criado is! LancamentoModel || !context.mounted) return;

    final tipoTexto = criado.isReceita
        ? 'Receita salva'
        : criado.noCartao
            ? 'Salva na fatura de ${Fmt.meses[criado.data.month - 1]}'
            : 'Despesa salva';
    showFinSnack(
      context,
      criado.isParcela
          ? '$tipoTexto em ${criado.parcelaTotal}x'
          : criado.repete == null
              ? tipoTexto
              : '$tipoTexto · ${criado.repete!.rotulo}',
      acao: 'Desfazer',
      acimaDoFab: acimaDoFab,
      onAcao: () async {
        try {
          // Desfazer remove todas as parcelas, ou a repetição inteira.
          await ListasVivas.retirar(
            context,
            _parcelasDe(criado),
            () => criado.repete == null
                ? LancamentoService.removerParcelamento(criado)
                : LancamentoService.removerRepeticao(criado, todos: true),
          );
        } catch (_) {
          if (context.mounted) {
            showFinSnack(context, 'Não foi possível desfazer.', erro: true);
          }
        }
      },
    );
  }

  /// Linhas do mesmo parcelamento ou repetição (ou só a própria).
  static Iterable<String> _parcelasDe(LancamentoModel l) => {
        l.chave,
        for (final x in LancamentoService.comAtrasados)
          if (x.tipo == l.tipo &&
              ((l.parcelaGrupo != null && x.parcelaGrupo == l.parcelaGrupo) ||
                  (l.recorrenciaId != null && x.recorrenciaId == l.recorrenciaId)))
            x.chave,
      };

  static Future<void> editar(
    BuildContext context,
    LancamentoModel l, {
    BuildContext? origem,
  }) async {
    final ok = await LancamentoFormScreen.abrirEdicao(context, l, origem: origem);
    if (ok == true && context.mounted) {
      showFinSnack(context, 'Lançamento atualizado');
    }
  }

  /// Lançamentos com a situação sendo gravada: ignora o segundo toque.
  static final _marcando = <String>{};

  /// Marca como pago (ou volta para em aberto), com "Desfazer". [linha] é a
  /// chave da linha que deve sair da lista, quando ela só mostra os em aberto.
  static Future<void> marcarPago(
    BuildContext context,
    LancamentoModel l,
    bool pago, {
    String? linha,
    bool acimaDoFab = false,
  }) async {
    if (!_marcando.add(l.chave)) return;
    try {
      Future<void> gravar() => LancamentoService.marcarPago(l, pago);
      HapticFeedback.mediumImpact();
      await (linha == null ? gravar() : ListasVivas.retirar(context, [linha], gravar));
      if (!context.mounted) return;
      showFinSnack(
        context,
        pago
            ? 'Marcada como ${l.textoPago}'
            : l.antecipadaDe == null
                ? 'Voltou para em aberto'
                : 'Voltou para o vencimento em ${Fmt.dataCurta(l.antecipadaDe!)}',
        // Marcar de novo não refaria a antecipação.
        acao: l.antecipadaDe == null ? 'Desfazer' : null,
        acimaDoFab: acimaDoFab,
        onAcao: () async {
          try {
            await LancamentoService.marcarPago(l, !pago);
          } catch (_) {
            if (context.mounted) showFinSnack(context, 'Não foi possível desfazer.', erro: true);
          }
        },
      );
    } on ApiException catch (e) {
      if (context.mounted) showFinSnack(context, e.message, erro: true, acimaDoFab: acimaDoFab);
    } finally {
      _marcando.remove(l.chave);
    }
  }

  /// Marca como pagas as compras de [f] já feitas, com "Desfazer". Antes do
  /// fechamento, confirma: ainda podem entrar compras.
  static Future<void> pagarFatura(BuildContext context, Fatura f, {String? linha}) async {
    if (!f.fechada) {
      final ok = await finConfirm(
        context,
        titulo: 'Pagar antes de fechar',
        mensagem: 'A fatura de ${Fmt.meses[f.mes.month - 1]} só fecha em ${Fmt.dataCurta(f.fecha)}. '
            'Marcar ${Fmt.brl(f.aPagar)} como pagos agora? As próximas compras ficam em aberto.',
        confirmar: 'Marcar como paga',
      );
      if (!ok || !context.mounted) return;
    }
    // Com algo que ainda vai ser cobrado, a linha continua na lista.
    await _situacaoDaFatura(context, f, true, linha: f.previsto > 0 ? null : linha);
  }

  static Future<void> reabrirFatura(BuildContext context, Fatura f) =>
      _situacaoDaFatura(context, f, false);

  static Future<void> _situacaoDaFatura(
    BuildContext context,
    Fatura f,
    bool pago, {
    String? linha,
  }) async {
    final chave = 'fatura-${f.cartao.id}';
    if (!_marcando.add(chave)) return;
    try {
      Future<List<int>> gravar() => CartaoService.pagarFatura(f.cartao.id, f.mes, pago);
      HapticFeedback.mediumImpact();
      final ids = await (linha == null ? gravar() : ListasVivas.retirar(context, [linha], gravar));
      if (!context.mounted) return;
      showFinSnack(
        context,
        pago ? 'Fatura marcada como paga' : 'Fatura voltou para em aberto',
        acao: ids.isEmpty ? null : 'Desfazer',
        onAcao: () async {
          try {
            await CartaoService.pagarFatura(f.cartao.id, f.mes, !pago, ids: ids);
          } catch (_) {
            if (context.mounted) showFinSnack(context, 'Não foi possível desfazer.', erro: true);
          }
        },
      );
    } on ApiException catch (e) {
      if (e.podeTerGravado) LancamentoService.marcarDesatualizado();
      if (context.mounted) showFinSnack(context, e.message, erro: true);
    } finally {
      _marcando.remove(chave);
    }
  }

  static Future<void> verFatura(BuildContext context, LancamentoModel l) async {
    try {
      if (CartaoService.porId(l.cartaoId) == null) await CartaoService.carregar();
    } catch (_) {}
    final cartao = CartaoService.porId(l.cartaoId);
    if (!context.mounted) return;
    if (cartao == null) {
      showFinSnack(context, 'Não foi possível abrir a fatura. Verifique sua conexão.', erro: true);
      return;
    }
    await FaturaScreen.abrir(context, cartao, DateTime(l.data.year, l.data.month));
  }

  static Future<void> _voltarParcela(BuildContext context, LancamentoModel l) async {
    try {
      await LancamentoService.desfazerAntecipacao([l]);
      if (context.mounted) {
        showFinSnack(context, 'Voltou para a fatura de ${Fmt.meses[l.antecipadaDe!.month - 1]}');
      }
    } on ApiException catch (e) {
      if (context.mounted) showFinSnack(context, e.message, erro: true);
    }
  }

  static Future<void> excluir(BuildContext context, LancamentoModel l) async {
    if (l.isParcela) return _excluirParcela(context, l);
    if (l.repete != null) return _excluirRepeticao(context, l);

    final confirmar = await finConfirm(
      context,
      titulo: 'Excluir lançamento',
      mensagem: 'Deseja excluir "${l.titulo}" (${Fmt.brl(l.valor)})?',
      confirmar: 'Excluir',
    );
    if (!confirmar || !context.mounted) return;

    try {
      await ListasVivas.retirar(context, [l.chave], () => LancamentoService.remover(l));
      if (context.mounted) showFinSnack(context, 'Lançamento excluído');
    } catch (_) {
      if (context.mounted) {
        showFinSnack(context, 'Não foi possível excluir. Tente novamente.', erro: true);
      }
    }
  }

  /// Parcela: pergunta se exclui só ela ou o parcelamento inteiro.
  static Future<void> _excluirParcela(BuildContext context, LancamentoModel l) async {
    final escolha = await showFinDialog<String>(
      context: context,
      titulo: 'Excluir parcela',
      conteudo: (ctx, _) => Text(
        '"${l.titulo}" é a ${l.rotuloParcela!.toLowerCase()} '
        '(${Fmt.brl(l.valor)}). O que deseja excluir?',
        style: FinType.bodyM.copyWith(color: ctx.fin.textVar),
      ),
      acoes: (ctx, _) => [
        FinButton.text(label: 'Cancelar', onPressed: () => Navigator.pop(ctx)),
        FinButton.text(
          label: 'Só esta',
          danger: true,
          onPressed: () => Navigator.pop(ctx, 'uma'),
        ),
        FinButton.text(
          label: 'Todas as ${l.parcelaTotal}',
          danger: true,
          onPressed: () => Navigator.pop(ctx, 'todas'),
        ),
      ],
    );
    if (escolha == null || !context.mounted) return;

    try {
      if (escolha == 'todas') {
        final n = await ListasVivas.retirar(
          context,
          _parcelasDe(l),
          () => LancamentoService.removerParcelamento(l),
        );
        if (context.mounted) showFinSnack(context, '$n parcelas excluídas');
      } else {
        await ListasVivas.retirar(context, [l.chave], () => LancamentoService.remover(l));
        if (context.mounted) showFinSnack(context, 'Parcela excluída');
      }
    } catch (_) {
      if (context.mounted) {
        showFinSnack(context, 'Não foi possível excluir. Tente novamente.', erro: true);
      }
    }
  }

  /// Lançamento que se repete: pergunta se exclui só ele ou também os próximos.
  static Future<void> _excluirRepeticao(BuildContext context, LancamentoModel l) async {
    final alcance = await perguntarAlcance(
      context,
      l,
      titulo: 'Excluir lançamento',
      mensagem: '"${l.titulo}" (${Fmt.brl(l.valor)}) se repete ${l.repete!.rotulo.toLowerCase()}. '
          'O que deseja excluir?',
      danger: true,
    );
    if (alcance == null || !context.mounted) return;

    try {
      if (alcance == Alcance.proximos) {
        await ListasVivas.retirar(
          context,
          [
            l.chave,
            for (final x in LancamentoService.comAtrasados)
              if (LancamentoService.saiComOsProximos(x, l)) x.chave,
          ],
          () => LancamentoService.removerRepeticao(l),
        );
        if (context.mounted) showFinSnack(context, 'Excluída, e não se repete mais');
      } else {
        await ListasVivas.retirar(context, [l.chave], () => LancamentoService.remover(l));
        if (context.mounted) showFinSnack(context, 'Lançamento excluído');
      }
    } catch (_) {
      if (context.mounted) {
        showFinSnack(context, 'Não foi possível excluir. Tente novamente.', erro: true);
      }
    }
  }

  /// "Só esta", "Esta e as próximas" ou, em parcela, "Todas" (`null` se desistir).
  static Future<Alcance?> perguntarAlcance(
    BuildContext context,
    LancamentoModel l, {
    required String titulo,
    required String mensagem,
    bool danger = false,
  }) =>
      showFinDialog<Alcance>(
        context: context,
        titulo: titulo,
        conteudo: (ctx, _) => Text(
          mensagem,
          style: FinType.bodyM.copyWith(color: ctx.fin.textVar),
        ),
        acoes: (ctx, _) => [
          FinButton.text(label: 'Cancelar', onPressed: () => Navigator.pop(ctx)),
          FinButton.text(
            label: 'Só esta',
            danger: danger,
            onPressed: () => Navigator.pop(ctx, Alcance.este),
          ),
          if (!l.isParcela || l.parcelaNumero! < l.parcelaTotal!)
            FinButton.text(
              label: 'Esta e as próximas',
              danger: danger,
              onPressed: () => Navigator.pop(ctx, Alcance.proximos),
            ),
          if (l.isParcela)
            FinButton.text(
              label: 'Todas as ${l.parcelaTotal}',
              danger: danger,
              onPressed: () => Navigator.pop(ctx, Alcance.todos),
            ),
        ],
      );

  /// Folha com Marcar como paga / Editar / Excluir. No cartão, quem é paga é a
  /// fatura; com [naFatura], a pessoa já está nela.
  static Future<void> menu(
    BuildContext context,
    LancamentoModel l, {
    BuildContext? origem,
    bool naFatura = false,
  }) {
    return showFinSheet<void>(
      context: context,
      builder: (ctx, _) {
        final c = ctx.fin;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Emblem.categoria(l.categoria, size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.titulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FinType.titleM.copyWith(color: c.text),
                      ),
                      Text(
                        '${l.isReceita ? '+' : '−'} ${Fmt.brl(l.valor)} · ${Fmt.dataCurta(l.compraEm ?? l.data)}',
                        style: FinType.bodyM.copyWith(color: c.textVar),
                      ),
                      if (l.noCartao)
                        Text(
                          'Fatura ${l.cartaoNome} de ${Fmt.meses[l.data.month - 1]}, '
                          '${l.pago ? 'paga' : 'vence em ${Fmt.dataCurta(l.data)}'}',
                          style: FinType.bodyM.copyWith(color: c.textVar),
                        ),
                      if (l.antecipadaDe != null)
                        Text(
                          '${l.rotuloParcela} antecipada, vencia em ${Fmt.dataCurta(l.antecipadaDe!)}',
                          style: FinType.bodyM.copyWith(color: c.textVar),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!l.noCartao)
              EmSequencia(
                indice: 0,
                child: SheetAction(
                  icon: l.pago ? Icons.undo : Icons.check_circle_outline,
                  label: l.pago ? 'Voltar para em aberto' : 'Marcar como ${l.textoPago}',
                  onTap: () {
                    Navigator.pop(ctx);
                    marcarPago(context, l, !l.pago);
                  },
                ),
              )
            else if (!naFatura)
              EmSequencia(
                indice: 0,
                child: SheetAction(
                  icon: Icons.credit_card,
                  label: 'Ver fatura',
                  onTap: () {
                    Navigator.pop(ctx);
                    verFatura(context, l);
                  },
                ),
              ),
            EmSequencia(
              indice: 1,
              child: SheetAction(
                icon: Icons.edit,
                label: 'Editar lançamento',
                onTap: () {
                  Navigator.pop(ctx);
                  editar(context, l, origem: origem);
                },
              ),
            ),
            if (l.noCartao && l.antecipadaDe != null && !l.pago)
              EmSequencia(
                indice: 2,
                child: SheetAction(
                  icon: Icons.undo,
                  label: 'Desfazer antecipação',
                  onTap: () {
                    Navigator.pop(ctx);
                    _voltarParcela(context, l);
                  },
                ),
              ),
            if (LancamentoService.parcelasAVencer(l).isNotEmpty)
              EmSequencia(
                indice: 2,
                child: SheetAction(
                  icon: Icons.fast_forward,
                  label: 'Antecipar parcelas',
                  onTap: () {
                    Navigator.pop(ctx);
                    anteciparParcelas(context, l);
                  },
                ),
              ),
            if (l.repete != null)
              EmSequencia(
                indice: 2,
                child: SheetAction(
                  icon: Icons.event_repeat,
                  label: 'Pausar ou encerrar repetição',
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.pushNamed(context, AppRoutes.repeticoes);
                  },
                ),
              ),
            EmSequencia(
              indice: 3,
              child: SheetAction(
                icon: Icons.delete_outline,
                label: 'Excluir lançamento',
                perigo: true,
                onTap: () {
                  Navigator.pop(ctx);
                  excluir(context, l);
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
