import 'package:flutter/material.dart';

/// Ritmo das animações do FinUp.
///
/// O geral é discreto e rápido; a mola aparece só onde a peça é "física"
/// (botões, categoria, avatar) e nos momentos especiais (salvar, meta concluída).
class Movimento {
  Movimento._();

  /// Chega rápido e assenta sem passar do ponto.
  static const Curve suave = Cubic(0.16, 1, 0.3, 1);

  /// Passa um pouco do ponto e volta, como uma peça com mola.
  static const Curve mola = Cubic(0.34, 1.75, 0.5, 1);

  static const Curve corrida = Cubic(0.4, 0, 0.2, 1);

  static const selecao = Duration(milliseconds: 220);
  static const pilula = Duration(milliseconds: 340);
  static const barra = Duration(milliseconds: 700);
  static const contagem = Duration(milliseconds: 750);

  /// Tempo que uma linha excluída leva para sair da lista.
  static const linhaSai = Duration(milliseconds: 400);

  /// Tempo para ver o chip marcado antes de a folha fechar.
  static const verEscolha = Duration(milliseconds: 240);

  /// Tempo do ✓ na tela antes de o formulário fechar.
  static const verConfirmacao = Duration(milliseconds: 620);

  static const tema = Duration(milliseconds: 450);

  /// O sistema pediu menos movimento (Android/iOS/navegador)?
  static bool reduzido(BuildContext context) => MediaQuery.disableAnimationsOf(context);

  /// [d], ou zero quando o sistema pede menos movimento.
  static Duration de(BuildContext context, Duration d) => reduzido(context) ? Duration.zero : d;
}

/// Marca quais itens das listas acabaram de ser criados ou estão saindo,
/// para as linhas abrirem espaço ao entrar e encolherem ao sair.
///
/// Só itens marcados aqui se animam: carregar, filtrar ou rolar a lista
/// não dispara nada.
class ListasVivas {
  ListasVivas._();

  static const _validade = Duration(seconds: 20);
  static final Map<String, DateTime> _novos = {};

  static final ValueNotifier<Set<String>> saindo = ValueNotifier(const {});

  static void marcarNovos(Iterable<String> chaves) {
    final agora = DateTime.now();
    _novos.removeWhere((_, quando) => agora.difference(quando) > _validade);
    for (final c in chaves) {
      _novos[c] = agora;
    }
  }

  static bool ehNovo(String chave) {
    final quando = _novos[chave];
    return quando != null && DateTime.now().difference(quando) <= _validade;
  }

  /// Encolhe as linhas [chaves], executa [remover] e só então as solta.
  /// Se a exclusão falhar, as linhas voltam a aparecer.
  static Future<T> retirar<T>(
    BuildContext context,
    Iterable<String> chaves,
    Future<T> Function() remover,
  ) async {
    final grupo = chaves.toSet();
    final espera =
        context.mounted ? Movimento.de(context, Movimento.linhaSai) : Duration.zero;
    saindo.value = {...saindo.value, ...grupo};
    try {
      await Future<void>.delayed(espera);
      return await remover();
    } finally {
      saindo.value = saindo.value.difference(grupo);
    }
  }
}

/// Rolagem elástica em todo o app: passar do começo ou do fim estica a tela,
/// com resistência crescente, e ao soltar ela volta com um leve balanço.
class RolagemElastica extends MaterialScrollBehavior {
  const RolagemElastica();

  /// Esticar o topo até aqui, em pixels, atualiza a tela (nas que atualizam).
  static const vaoDoTopo = 82.0;

  /// O elástico: com [balanca] passa um pouco do ponto antes de parar.
  static SpringDescription mola({required bool balanca}) => SpringDescription.withDampingRatio(
        mass: 0.5,
        stiffness: 130,
        ratio: balanca ? 0.5 : 1.1,
      );

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      _FisicaElastica(balanca: !Movimento.reduzido(context));

  // O próprio esticar já mostra que a lista acabou.
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) =>
      child;
}

class _FisicaElastica extends BouncingScrollPhysics {
  final bool balanca;

  const _FisicaElastica({required this.balanca, super.parent});

  @override
  _FisicaElastica applyTo(ScrollPhysics? ancestor) =>
      _FisicaElastica(balanca: balanca, parent: buildParent(ancestor));

  @override
  SpringDescription get spring => RolagemElastica.mola(balanca: balanca);

  // Puxada que atualiza: quem balança é o vão da carpa (CarpaRefresh). Se a
  // lista também passasse do ponto, o topo dela apareceria cortado.
  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    final puxouTudo =
        position.pixels <= position.minScrollExtent - RolagemElastica.vaoDoTopo;
    return balanca && puxouTudo
        ? _FisicaElastica(balanca: false, parent: parent)
            .createBallisticSimulation(position, velocity)
        : super.createBallisticSimulation(position, velocity);
  }
}
