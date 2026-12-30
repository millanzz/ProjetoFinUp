/// Comparação de textos sem acentos, para destacar o que a busca achou. Quem
/// busca é a API (backend/src/utils/busca.js); aqui é só o desenho.
class Texto {
  Texto._();

  static const _com = 'áàâãäåéèêëíìîïóòôõöúùûüçñýÿ';
  static const _sem = 'aaaaaaeeeeiiiiooooouuuucnyy';

  /// Minúsculas e sem acentos, com o mesmo tamanho do original.
  static String simplificar(String s) => [
        for (final u in s.split('')) _letra(u),
      ].join();

  static String _letra(String u) {
    final m = u.toLowerCase();
    if (m.length != 1) return u;
    final i = _com.indexOf(m);
    return i < 0 ? m : _sem[i];
  }

  /// Palavras de uma busca, sem repetir e sem o "R$".
  static List<String> palavras(String busca) => simplificar(busca)
      .replaceAll('r\$', ' ')
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toSet()
      .toList();

  /// Divide [s] em pedaços, marcando os que batem com alguma das [palavras].
  static List<({String texto, bool achado})> destacar(String s, List<String> palavras) {
    final n = simplificar(s);
    final marcado = List.filled(s.length, false);
    for (final p in palavras) {
      for (var i = n.indexOf(p); i >= 0; i = n.indexOf(p, i + 1)) {
        marcado.fillRange(i, i + p.length, true);
      }
    }
    final pedacos = <({String texto, bool achado})>[];
    for (var i = 0; i < s.length;) {
      var j = i + 1;
      while (j < s.length && marcado[j] == marcado[i]) {
        j++;
      }
      pedacos.add((texto: s.substring(i, j), achado: marcado[i]));
      i = j;
    }
    return pedacos;
  }
}
