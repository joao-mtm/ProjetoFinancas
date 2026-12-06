import 'package:flutter_test/flutter_test.dart';
import 'package:financas_familia/core/busca.dart';

void main() {
  test('ignora acento e maiúscula', () {
    expect(semAcento('Farmácia São João'), 'farmacia sao joao');
    expect(combinaBusca('farmacia', ['Farmácia']), isTrue);
  });

  test('todas as palavras precisam aparecer', () {
    expect(combinaBusca('feira sabado', ['Mercado', 'Feira do sábado']), isTrue);
    expect(combinaBusca('feira domingo', ['Mercado', 'Feira do sábado']), isFalse);
  });

  test('busca vazia combina com tudo', () {
    expect(combinaBusca('  ', ['x']), isTrue);
  });

  test('ignora textos nulos e acha pelo valor', () {
    expect(combinaBusca('45,90', [null, 'R\$ 45,90']), isTrue);
  });
}
