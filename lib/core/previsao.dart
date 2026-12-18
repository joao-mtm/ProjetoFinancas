/// Contas do mês e previsão do saldo no fim do mês.
library;

import 'relatorio.dart';

/// De onde vem: gasto fixo, fatura de cartão ou receita fixa (salário).
enum OrigemConta { fixo, fatura, receita }

/// Uma conta que sai (ou já saiu) neste mês: gasto fixo ou fatura de cartão.
class ContaDoMes {
  final String chave;
  final String nome;

  /// Dia do vencimento.
  final DateTime data;

  /// Quanto falta pagar (se já está paga, quanto foi).
  final int valor;
  final OrigemConta origem;
  final bool pago;
  final String? recorrenteId;
  final String? contaId;
  final String? categoriaId;

  /// Gasto fixo num cartão de crédito: sai do saldo pela fatura, não neste mês.
  final bool noCartao;

  /// Só nas faturas: o mês da fatura, no formato do banco ("2026-12-01").
  final String? faturaMes;

  const ContaDoMes({
    required this.chave,
    required this.nome,
    required this.data,
    required this.valor,
    required this.origem,
    required this.pago,
    this.recorrenteId,
    this.contaId,
    this.categoriaId,
    this.faturaMes,
    this.noCartao = false,
  });

  SituacaoConta situacao(DateTime hoje) {
    if (pago) return SituacaoConta.paga;
    final h = DateTime(hoje.year, hoje.month, hoje.day);
    final d = DateTime(data.year, data.month, data.day);
    if (d == h) return SituacaoConta.hoje;
    return d.isBefore(h) ? SituacaoConta.atrasada : SituacaoConta.aVencer;
  }
}

enum SituacaoConta { atrasada, hoje, aVencer, paga }

/// Ordem da tela "Contas do mês": o que pede atenção primeiro, as pagas no fim.
List<ContaDoMes> ordenarContas(Iterable<ContaDoMes> contas, DateTime hoje) {
  final lista = contas.toList();
  lista.sort((a, b) {
    if (a.pago != b.pago) return a.pago ? 1 : -1;
    final c = a.data.compareTo(b.data);
    return c != 0 ? c : a.nome.compareTo(b.nome);
  });
  return lista;
}

int ultimoDiaDoMes(DateTime d) => DateTime(d.year, d.month + 1, 0).day;

/// Saldo previsto para o último dia do mês.
class Previsao {
  final int saldoHoje;
  final int fixosFaltam;
  final int faturasFaltam;
  final int receitasFaltam;

  /// Guardado em metas: continua na conta, mas não está livre.
  final int reservado;

  /// Quanto se gasta por dia fora dos gastos fixos (média dos últimos meses). Nulo se não deu para calcular.
  final int? mediaDia;
  final int diasRestantes;

  const Previsao({
    required this.saldoHoje,
    required this.fixosFaltam,
    required this.faturasFaltam,
    required this.receitasFaltam,
    required this.reservado,
    required this.mediaDia,
    required this.diasRestantes,
  });

  /// Só o que já está combinado.
  int get noFimDoMes => saldoHoje - fixosFaltam - faturasFaltam + receitasFaltam - reservado;

  int? get diaADia => mediaDia == null ? null : mediaDia! * diasRestantes;

  /// Contando também o gasto do dia a dia no ritmo da média.
  int? get realista => diaADia == null ? null : noFimDoMes - diaADia!;
}

/// [contas] são as do mês (pagas e a pagar, gastos e receitas); só as que faltam entram na conta.
Previsao calcularPrevisao({
  required DateTime hoje,
  required int saldoHoje,
  required Iterable<ContaDoMes> contas,
  int reservado = 0,
  int? mediaDia,
}) {
  var fixos = 0, faturas = 0, receitas = 0;
  for (final c in contas.where((c) => !c.pago)) {
    switch (c.origem) {
      case OrigemConta.fatura:
        faturas += c.valor;
      case OrigemConta.receita:
        receitas += c.valor;
      case OrigemConta.fixo:
        // Num cartão, o gasto só sai do saldo quando a fatura vence (e então já está na fatura)
        if (!c.noCartao) fixos += c.valor;
    }
  }
  return Previsao(
    saldoHoje: saldoHoje,
    fixosFaltam: fixos,
    faturasFaltam: faturas,
    receitasFaltam: receitas,
    reservado: reservado,
    mediaDia: mediaDia,
    diasRestantes: ultimoDiaDoMes(hoje) - hoje.day,
  );
}

/// Gasto médio por dia fora dos gastos fixos, nos [meses] já fechados.
/// Nulo quando não há mês fechado para tirar a média.
int? mediaDoDiaADia(Iterable<MesResumo> meses, {required int fixosPorMes}) {
  final fechados = meses.where((m) => !m.emAndamento).toList();
  if (fechados.isEmpty) return null;
  var gasto = 0, dias = 0;
  for (final m in fechados) {
    gasto += m.saiu;
    dias += DateTime(m.mes.ano, m.mes.mes + 1, 0).day;
  }
  final semFixos = gasto - fixosPorMes * fechados.length;
  return semFixos <= 0 ? 0 : semFixos ~/ dias;
}
