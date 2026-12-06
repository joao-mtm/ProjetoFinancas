/// Compra parcelada: divide o valor e espalha as parcelas pelos meses.
library;

/// Valor de cada parcela. A primeira leva os centavos que sobram da divisão.
List<int> dividirEmParcelas(int total, int parcelas) {
  assert(parcelas >= 1 && total > 0);
  final base = total ~/ parcelas;
  final resto = total - base * parcelas;
  return [for (var i = 0; i < parcelas; i++) i == 0 ? base + resto : base];
}

/// Mesmo dia nos meses seguintes. Dia 31 vira o último dia dos meses curtos.
DateTime somarMeses(DateTime d, int meses) {
  final alvo = DateTime(d.year, d.month + meses, 1);
  final ultimo = DateTime(alvo.year, alvo.month + 1, 0).day;
  return DateTime(alvo.year, alvo.month, d.day > ultimo ? ultimo : d.day);
}
