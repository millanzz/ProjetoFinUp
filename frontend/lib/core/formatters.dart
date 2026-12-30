/// Formatação de moeda e datas em pt-BR (sem depender do pacote intl).
class Fmt {
  Fmt._();

  static const meses = [
    'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
    'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
  ];
  static const mesesCurtos = [
    'jan', 'fev', 'mar', 'abr', 'mai', 'jun',
    'jul', 'ago', 'set', 'out', 'nov', 'dez',
  ];
  static const _dow = ['Seg.', 'Ter.', 'Qua.', 'Qui.', 'Sex.', 'Sáb.', 'Dom.'];

  /// R$ 1.234,56
  static String brl(double v) {
    v = centavos(v);
    final partes = v.abs().toStringAsFixed(2).split('.');
    final inteiro = partes[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return 'R\$ $inteiro,${partes[1]}';
  }

  /// R$ 1.234,56 ou −R$ 1.234,56 (zero nunca leva sinal).
  static String comSinal(double v) => '${centavos(v) < 0 ? '−' : ''}${brl(v)}';

  /// Arredonda para centavos (2 casas). Somas em ponto flutuante deixam
  /// resíduos como 0,30000000000000004; isto os elimina (DEF-01/02).
  static double centavos(double v) {
    final r = (v * 100).round() / 100;
    return r == 0 ? 0 : r; // também troca -0.0 por 0
  }

  static final _milhares = RegExp(r'^[1-9]\d{0,2}(\.\d{3})+(,\d{0,2})?$');
  static final _comVirgula = RegExp(r'^\d*,\d{0,2}$');
  static final _comPonto = RegExp(r'^\d*\.\d{1,2}$');
  static final _inteiro = RegExp(r'^\d+$');

  /// Aceita "1.234,56", "1234,56", "1234.56", "1.234" e "1234".
  ///
  /// Ponto seguido de 3 dígitos é separador de milhar, como se escreve no
  /// Brasil: "1.000" são mil reais, não um. O que é ambíguo ou tem frações de
  /// centavo ("10,999", "1,234.56") devolve null, para a tela pedir a correção
  /// em vez de salvar outro valor.
  static double? parseValor(String texto) {
    final s = texto.replaceAll('R\$', '').replaceAll(RegExp(r'\s'), '');
    if (!s.contains(RegExp(r'\d'))) return null;
    if (_milhares.hasMatch(s) || _comVirgula.hasMatch(s)) {
      final n = s.replaceAll('.', '').replaceAll(',', '.');
      return double.tryParse('0${n.endsWith('.') ? '${n}0' : n}');
    }
    if (_comPonto.hasMatch(s) || _inteiro.hasMatch(s)) return double.tryParse('0$s');
    return null;
  }

  /// 0,00 para preencher campos de valor.
  static String valorCampo(double v) =>
      v.toStringAsFixed(2).replaceAll('.', ',');

  static String dataCurta(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// "Outubro"
  static String nomeMes(DateTime d) {
    final m = meses[d.month - 1];
    return '${m[0].toUpperCase()}${m.substring(1)}';
  }

  /// "Out 2026"
  static String mesAno(DateTime d) {
    final m = mesesCurtos[d.month - 1];
    return '${m[0].toUpperCase()}${m.substring(1)} ${d.year}';
  }

  /// "Toda segunda-feira" ou "Todo sábado".
  static String todaSemana(DateTime d) => const [
        'Toda segunda-feira', 'Toda terça-feira', 'Toda quarta-feira', 'Toda quinta-feira',
        'Toda sexta-feira', 'Todo sábado', 'Todo domingo',
      ][d.weekday - 1];

  /// "Sáb., 25 de outubro" (com o ano quando não é o ano atual).
  static String diaPorExtenso(DateTime d) {
    final base = '${_dow[d.weekday - 1]}, ${d.day} de ${meses[d.month - 1]}';
    return d.year == DateTime.now().year ? base : '$base de ${d.year}';
  }

  /// Divide [total] em [n] parcelas sem perder centavos; a sobra vai
  /// para a 1ª parcela (mesma regra do backend).
  static List<double> dividirParcelas(double total, int n) {
    if (n <= 0) return const [];
    final centavos = (total * 100).round();
    final base = centavos ~/ n;
    final sobra = centavos - base * n;
    return [for (var i = 0; i < n; i++) (base + (i == 0 ? sobra : 0)) / 100];
  }

  /// "12x de R$ 100,00" ou "1x de R$ 33,34 + 2x de R$ 33,33".
  static String resumoParcelas(double total, int n) {
    final v = dividirParcelas(total, n);
    if (v.isEmpty) return '';
    if (n == 1 || v.first == v.last) return '${n}x de ${brl(v.last)}';
    return '1x de ${brl(v.first)} + ${n - 1}x de ${brl(v.last)}';
  }

  /// Porcentagem de cada valor sobre a soma de todos, como texto.
  ///
  /// Usa o método do maior resto: as porcentagens inteiras sempre
  /// somam exatamente 100%. Um valor real que arredondaria para 0
  /// aparece como "<1%" em vez de "0%".
  static List<String> percentuais(List<double> valores) {
    final total = valores.fold<double>(0, (s, v) => s + v);
    if (total <= 0) return [for (final _ in valores) '0%'];

    final exatos = [for (final v in valores) v / total * 100];
    final inteiros = [for (final e in exatos) e.floor()];
    var falta = 100 - inteiros.fold<int>(0, (s, v) => s + v);

    // Distribui os pontos que faltam para quem tem o maior resto.
    final ordem = List<int>.generate(valores.length, (i) => i)
      ..sort((a, b) => (exatos[b] - inteiros[b]).compareTo(exatos[a] - inteiros[a]));
    for (final i in ordem) {
      if (falta <= 0) break;
      inteiros[i]++;
      falta--;
    }

    return [
      for (var i = 0; i < valores.length; i++)
        inteiros[i] == 0 && valores[i] > 0 ? '<1%' : '${inteiros[i]}%',
    ];
  }

  /// "Inclui R$ 80,00 a pagar e R$ 50,00 a receber": quanto de um total ainda
  /// está em aberto (`null` se nada estiver).
  static String? incluiEmAberto({double aPagar = 0, double aReceber = 0}) {
    final partes = [
      if (centavos(aPagar) > 0) '${brl(aPagar)} a pagar',
      if (centavos(aReceber) > 0) '${brl(aReceber)} a receber',
    ];
    return partes.isEmpty ? null : 'Inclui ${partes.join(' e ')}';
  }

  /// "1 lançamento", "53 lançamentos"
  static String lancamentos(int n) => '$n ${n == 1 ? 'lançamento' : 'lançamentos'}';

  static bool mesmoMes(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  static bool mesmoDia(DateTime a, DateTime b) =>
      mesmoMes(a, b) && a.day == b.day;
}
