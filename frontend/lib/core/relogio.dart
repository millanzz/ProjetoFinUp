/// Data de hoje para as telas e os serviços que dependem do mês atual.
///
/// Centralizada para que todas usem o mesmo "este mês" e para os testes
/// poderem simular a virada do mês.
class Relogio {
  Relogio._();

  static DateTime Function() agora = DateTime.now;

  /// Primeiro dia do mês atual.
  static DateTime get inicioDoMes {
    final hoje = agora();
    return DateTime(hoje.year, hoje.month);
  }

  /// Último dia do mês atual: até onde vão os totais de "Este mês",
  /// "3 meses", "6 meses" e "Tudo". O que vence depois fica no seu mês.
  static DateTime get fimDoMes {
    final hoje = agora();
    return DateTime(hoje.year, hoje.month + 1, 0);
  }
}
