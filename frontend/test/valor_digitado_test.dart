import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/formatters.dart';

void main() {
  group('Fmt.parseValor', () {
    const aceitos = {
      '1.000': 1000.0, // antes virava R$ 1,00
      '1.500': 1500.0,
      '12.345': 12345.0,
      '1.234.567': 1234567.0,
      '1.000,00': 1000.0,
      '1.234,5': 1234.5,
      'R\$ 1.234,56': 1234.56,
      '1234': 1234.0,
      '1234,56': 1234.56,
      '1234.56': 1234.56,
      '12.5': 12.5,
      ',50': 0.5,
      '10,': 10.0,
      '0,01': 0.01,
    };
    aceitos.forEach((texto, valor) {
      test('"$texto" = $valor', () => expect(Fmt.parseValor(texto), valor));
    });

    // Melhor pedir a correção do que salvar um valor diferente do que a pessoa quis.
    for (final texto in ['', ',', 'abc', '10,999', '0,001', '1,234.56', '1.23.456', '0.500', '1.2345', '-5', '1e3']) {
      test('"$texto" é recusado', () => expect(Fmt.parseValor(texto), isNull));
    }

    test('o valor preenchido na edição volta igual', () {
      for (final v in [0.01, 1.0, 999.99, 1000.0, 1234567.89]) {
        expect(Fmt.parseValor(Fmt.valorCampo(v)), v);
      }
    });
  });
}
