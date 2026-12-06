/// Regras do orçamento: alerta em 80%, vermelho acima do limite.
library;

enum EstadoLimite { semLimite, tranquilo, perto, estourado }

EstadoLimite estadoDoLimite(int gasto, int? limite) {
  if (limite == null || limite <= 0) return EstadoLimite.semLimite;
  if (gasto > limite) return EstadoLimite.estourado;
  if (gasto * 100 >= limite * 80) return EstadoLimite.perto;
  return EstadoLimite.tranquilo;
}

/// Fração preenchida da barra (0..1), presa ao limite.
double fracao(int gasto, int? limite) {
  if (limite == null || limite <= 0) return 0;
  return (gasto / limite).clamp(0.0, 1.0);
}

/// Porcentagem inteira para o texto ("92%"), sem teto.
int porcentagem(int gasto, int limite) => limite <= 0 ? 0 : (gasto * 100 / limite).round();

class LinhaOrcamento {
  final String categoriaId;
  final int? limite;
  final int gasto;

  const LinhaOrcamento({required this.categoriaId, required this.limite, required this.gasto});

  EstadoLimite get estado => estadoDoLimite(gasto, limite);
}

class ResumoMes {
  /// Soma dos limites definidos.
  final int totalLimites;

  /// Gasto nas categorias com limite.
  final int gastoNoOrcamento;

  /// Gasto em categorias sem limite.
  final int gastoForaDoOrcamento;

  const ResumoMes(this.totalLimites, this.gastoNoOrcamento, this.gastoForaDoOrcamento);

  factory ResumoMes.de(Iterable<LinhaOrcamento> linhas) {
    var limites = 0, dentro = 0, fora = 0;
    for (final l in linhas) {
      if (l.limite != null && l.limite! > 0) {
        limites += l.limite!;
        dentro += l.gasto;
      } else {
        fora += l.gasto;
      }
    }
    return ResumoMes(limites, dentro, fora);
  }

  bool get temLimites => totalLimites > 0;

  /// Quanto ainda dá para gastar (negativo se passou).
  int get restante => totalLimites - gastoNoOrcamento;

  int get gastoTotal => gastoNoOrcamento + gastoForaDoOrcamento;

  EstadoLimite get estado => estadoDoLimite(gastoNoOrcamento, temLimites ? totalLimites : null);
}

/// Categorias para "perto do limite": as que passaram de 80%, da mais cheia para a menos.
List<LinhaOrcamento> pertoDoLimite(Iterable<LinhaOrcamento> linhas, {int maximo = 3}) {
  final lista = linhas
      .where((l) => l.estado == EstadoLimite.perto || l.estado == EstadoLimite.estourado)
      .toList()
    ..sort((a, b) => (b.gasto / b.limite!).compareTo(a.gasto / a.limite!));
  return lista.take(maximo).toList();
}
