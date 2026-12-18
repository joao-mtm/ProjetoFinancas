/// Metas (caixinhas): progresso e quanto guardar por mês.
library;

class ProgressoMeta {
  final int alvo;
  final int guardado;

  const ProgressoMeta(this.alvo, this.guardado);

  int get falta => alvo - guardado > 0 ? alvo - guardado : 0;
  bool get concluida => guardado >= alvo;

  /// De 0 a 1 para a barra.
  double get fracao => alvo <= 0 ? 0 : (guardado / alvo).clamp(0.0, 1.0);

  /// Percentual inteiro, arredondado para baixo (só chega a 100 quando concluída).
  int get percentual => alvo <= 0 ? 0 : (guardado * 100 ~/ alvo).clamp(0, 100);
}

/// Quantos meses há para guardar: o mês de hoje e o do prazo contam, no mínimo 1.
int mesesParaGuardar(DateTime prazo, DateTime hoje) {
  final m = (prazo.year - hoje.year) * 12 + prazo.month - hoje.month + 1;
  return m < 1 ? 1 : m;
}

/// Quanto guardar por mês para chegar no prazo, arredondado para cima em R$ 10
/// (e nunca mais do que falta). Nulo sem prazo, ou com a meta já concluída.
int? sugestaoPorMes({required int alvo, required int guardado, required DateTime? prazo, required DateTime hoje}) {
  final p = ProgressoMeta(alvo, guardado);
  if (prazo == null || p.concluida) return null;
  final meses = mesesParaGuardar(prazo, hoje);
  final cru = (p.falta + meses - 1) ~/ meses; // arredonda para cima em centavos
  final dezReais = ((cru + 999) ~/ 1000) * 1000;
  return dezReais > p.falta ? p.falta : dezReais;
}

/// O prazo já passou e a meta não foi concluída.
bool prazoPassou({required int alvo, required int guardado, required DateTime? prazo, required DateTime hoje}) {
  if (prazo == null || guardado >= alvo) return false;
  final fim = DateTime(prazo.year, prazo.month, prazo.day);
  return DateTime(hoje.year, hoje.month, hoje.day).isAfter(fim);
}
