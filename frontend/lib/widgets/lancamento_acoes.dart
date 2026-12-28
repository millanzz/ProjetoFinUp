import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';
import '../core/transicoes.dart';
import '../models/lancamento_model.dart';
import '../screens/lancamento_form_screen.dart';
import '../services/api_client.dart';
import '../services/lancamento_service.dart';
import 'fin_controls.dart';
import 'fin_feedback.dart';
import 'fin_movimento.dart';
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

    final tipoTexto = criado.isReceita ? 'Receita salva' : 'Despesa salva';
    showFinSnack(
      context,
      criado.isParcela ? '$tipoTexto em ${criado.parcelaTotal}x' : tipoTexto,
      acao: 'Desfazer',
      acimaDoFab: acimaDoFab,
      onAcao: () async {
        try {
          // Desfazer um parcelamento remove todas as parcelas.
          await ListasVivas.retirar(
            context,
            _parcelasDe(criado),
            () => LancamentoService.removerParcelamento(criado),
          );
        } catch (_) {
          if (context.mounted) {
            showFinSnack(context, 'Não foi possível desfazer.', erro: true);
          }
        }
      },
    );
  }

  /// Linhas do mesmo parcelamento (ou só a própria, se não for parcela).
  static Iterable<String> _parcelasDe(LancamentoModel l) => l.parcelaGrupo == null
      ? [l.chave]
      : LancamentoService.getAll()
          .where((x) => x.parcelaGrupo == l.parcelaGrupo && x.tipo == l.tipo)
          .map((x) => x.chave)
          .followedBy([l.chave]);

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
        pago ? 'Marcada como ${l.textoPago}' : 'Voltou para em aberto',
        acao: 'Desfazer',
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

  static Future<void> excluir(BuildContext context, LancamentoModel l) async {
    if (l.isParcela) return _excluirParcela(context, l);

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

  /// Folha com Marcar como paga / Editar / Excluir.
  static Future<void> menu(BuildContext context, LancamentoModel l, {BuildContext? origem}) {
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
                        '${l.isReceita ? '+' : '−'} ${Fmt.brl(l.valor)} · ${Fmt.dataCurta(l.data)}',
                        style: FinType.bodyM.copyWith(color: c.textVar),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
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
            EmSequencia(
              indice: 2,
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
