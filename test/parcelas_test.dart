import 'package:financas_familia/core/parcelas.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parcelas', () {
    test('divide e a primeira leva o resto', () {
      expect(dividirEmParcelas(10000, 3), [3334, 3333, 3333]);
      expect(dividirEmParcelas(4590, 1), [4590]);
      expect(dividirEmParcelas(10000, 4).reduce((a, b) => a + b), 10000);
    });

    test('mesmo dia nos meses seguintes, ajustando o fim do mês', () {
      expect(somarMeses(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(somarMeses(DateTime(2026, 11, 15), 2), DateTime(2027, 1, 15));
      expect(somarMeses(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
    });
  });
}
