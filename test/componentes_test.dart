import 'package:financas_familia/ui/componentes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('campo de valor', () {
    final f = FormatadorCentavos();
    TextEditingValue digitar(String texto) => f.formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: texto));

    test('digita da direita para a esquerda', () {
      expect(digitar('4590').text, '45,90');
      expect(digitar('5').text, '0,05');
      expect(digitar('123456').text, '1.234,56');
    });

    test('ignora o que não é número e zero vira vazio', () {
      expect(digitar('12,3a4').text, '12,34');
      expect(digitar('000').text, '');
    });

    test('lê os centavos de volta', () {
      expect(centavosDoTexto('1.234,56'), 123456);
      expect(centavosDoTexto(''), 0);
    });
  });
}
