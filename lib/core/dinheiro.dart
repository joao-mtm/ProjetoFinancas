/// Dinheiro sempre em centavos (int). Nunca double.
library;

const _nbsp = ' ';

/// 123456 -> "R$ 1.234,56"; -500 -> "−R$ 5,00".
String formatarReais(int centavos, {bool comSimbolo = true}) {
  final negativo = centavos < 0;
  final abs = centavos.abs();
  final inteiros = (abs ~/ 100).toString();
  final resto = (abs % 100).toString().padLeft(2, '0');

  final grupos = StringBuffer();
  for (var i = 0; i < inteiros.length; i++) {
    final faltam = inteiros.length - i;
    grupos.write(inteiros[i]);
    if (faltam > 1 && faltam % 3 == 1) grupos.write('.');
  }
  final numero = '$grupos,$resto';
  final texto = comSimbolo ? 'R\$$_nbsp$numero' : numero;
  return negativo ? '−$texto' : texto;
}

/// "R$ 1.234" sem centavos, para números grandes de resumo (arredonda para baixo).
String formatarReaisCurto(int centavos) {
  final completo = formatarReais((centavos ~/ 100) * 100);
  return completo.substring(0, completo.length - 3);
}

/// Teclado de valor: cada dígito entra pela direita, como em maquininha.
/// 1, 2, 3, 4 -> R$ 12,34.
class TecladoValor {
  static const maxDigitos = 9; // até R$ 9.999.999,99

  String _digitos = '';

  int get centavos => _digitos.isEmpty ? 0 : int.parse(_digitos);
  bool get vazio => centavos == 0;

  void digitar(String d) {
    assert(d.length == 1 && '0123456789'.contains(d));
    if (_digitos.isEmpty && d == '0') return;
    if (_digitos.length >= maxDigitos) return;
    _digitos += d;
  }

  void apagar() {
    if (_digitos.isNotEmpty) _digitos = _digitos.substring(0, _digitos.length - 1);
  }

  void definir(int centavos) {
    _digitos = centavos <= 0 ? '' : centavos.toString();
    if (_digitos.length > maxDigitos) _digitos = _digitos.substring(0, maxDigitos);
  }

  void limpar() => _digitos = '';
}
