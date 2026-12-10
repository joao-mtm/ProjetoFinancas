/// Mês civil do orçamento (dia 1 ao último dia).
library;

const nomesDosMeses = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
];

class Mes implements Comparable<Mes> {
  final int ano;
  final int mes; // 1..12

  const Mes(this.ano, this.mes) : assert(mes >= 1 && mes <= 12);

  factory Mes.de(DateTime d) => Mes(d.year, d.month);
  factory Mes.atual() => Mes.de(DateTime.now());

  DateTime get inicio => DateTime(ano, mes);
  DateTime get fimExclusivo => mes == 12 ? DateTime(ano + 1, 1) : DateTime(ano, mes + 1);

  Mes get anterior => mes == 1 ? Mes(ano - 1, 12) : Mes(ano, mes - 1);
  Mes get seguinte => mes == 12 ? Mes(ano + 1, 1) : Mes(ano, mes + 1);

  /// [n] meses depois (ou antes, se negativo).
  Mes mais(int n) {
    final total = ano * 12 + (mes - 1) + n;
    return Mes(total ~/ 12, total % 12 + 1);
  }

  bool contem(DateTime d) => d.year == ano && d.month == mes;

  String get nome => nomesDosMeses[mes - 1];

  /// "novembro" no ano corrente, "novembro de 2025" nos outros.
  String rotulo({DateTime? hoje}) {
    final h = hoje ?? DateTime.now();
    return h.year == ano ? nome : '$nome de $ano';
  }

  /// Formato do banco: "2026-11-01".
  String get isoInicio => dataIso(inicio);

  @override
  int compareTo(Mes other) => ano != other.ano ? ano.compareTo(other.ano) : mes.compareTo(other.mes);

  @override
  bool operator ==(Object other) => other is Mes && other.ano == ano && other.mes == mes;

  @override
  int get hashCode => Object.hash(ano, mes);
}

/// Data local sem fuso no formato do banco (nunca toIso8601String de UTC).
String dataIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "2026-11-28" -> DateTime local à meia-noite.
DateTime lerDataIso(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

const _diasDaSemana = ['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];

/// "Hoje", "Ontem" ou "sexta, 28 de novembro".
String rotuloDia(DateTime d, {DateTime? hoje}) {
  final h = hoje ?? DateTime.now();
  final hojeDia = DateTime(h.year, h.month, h.day);
  final dia = DateTime(d.year, d.month, d.day);
  final diff = hojeDia.difference(dia).inDays;
  if (diff == 0) return 'Hoje';
  if (diff == 1) return 'Ontem';
  final base = '${_diasDaSemana[dia.weekday - 1]}, ${dia.day} de ${nomesDosMeses[dia.month - 1]}';
  return dia.year == hojeDia.year ? base : '$base de ${dia.year}';
}
