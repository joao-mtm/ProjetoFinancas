/// Relatórios: junta os totais que vêm do banco do jeito de cada tela.
///
/// O banco devolve linhas já somadas por mês, conta, categoria e pessoa
/// (função relatorio_lancamentos). Aqui ficam o filtro Eu / Família, a comparação
/// com o mês anterior e os 12 meses. Tudo em centavos.
library;

import '../data/modelos.dart';
import 'filtro.dart';
import 'mes.dart';

/// Uma linha somada do banco.
class LinhaRelatorio {
  final Mes mes;
  final bool despesa; // false = entrada
  final String contaId;
  final String? categoriaId;
  final String? paraQuemId; // null = Casa
  final bool daFamilia;

  /// Lançamentos até o dia pedido (para comparar com o mês anterior pela metade).
  final bool ateODia;
  final int total;
  final int quantos;

  const LinhaRelatorio({
    required this.mes,
    required this.despesa,
    required this.contaId,
    this.categoriaId,
    this.paraQuemId,
    this.daFamilia = false,
    this.ateODia = true,
    required this.total,
    this.quantos = 1,
  });

  factory LinhaRelatorio.fromJson(Map<String, dynamic> j) => LinhaRelatorio(
        mes: Mes.de(lerDataIso((j['mes'] as String).substring(0, 10))),
        despesa: j['tipo'] == 'despesa',
        contaId: j['conta_id'],
        categoriaId: j['categoria_id'],
        paraQuemId: j['para_quem_id'],
        daFamilia: j['da_familia'] == true,
        ateODia: j['ate_o_dia'] != false,
        total: (j['total_centavos'] as num).toInt(),
        quantos: (j['quantos'] as num?)?.toInt() ?? 1,
      );
}

/// Deixa só o que entra na visão escolhida (e nas contas escolhidas, se houver).
List<LinhaRelatorio> filtrarRelatorio(
  Iterable<LinhaRelatorio> linhas, {
  required Visao visao,
  required Map<String, Conta> contas,
  required Map<String, Membro> membros,
  required String meuMembroId,
  Set<String>? soContas,
}) =>
    linhas
        .where((l) => soContas == null || soContas.contains(l.contaId))
        .where((l) => naVisaoDe(
              contaId: l.contaId,
              paraQuemId: l.paraQuemId,
              daFamilia: l.daFamilia,
              visao: visao,
              contas: contas,
              membros: membros,
              meuMembroId: meuMembroId,
            ))
        .toList();

/// Variação em % de [antes] para [atual], arredondada. null quando não dá para comparar.
int? variacao(int atual, int antes) {
  if (antes <= 0) return null;
  return ((atual - antes) * 100 / antes).round();
}

/// Total de uma categoria no mês, com o do mês anterior para comparar.
class TotalCategoria {
  final String? categoriaId;

  /// O mês inteiro (bate com o orçamento).
  final int total;

  /// O que entra na comparação: até o mesmo dia, se o mês ainda não acabou.
  final int comparavel;
  final int antes;
  final int quantos;

  const TotalCategoria(this.categoriaId, this.total, this.antes, this.quantos, {int? comparavel})
      : comparavel = comparavel ?? total;

  int? get variacaoPct => variacao(comparavel, antes);
}

/// Total de uma pessoa (null = Casa) no mês, com as categorias em que mais gastou.
class TotalPessoa {
  final String? pessoaId;
  final int total;
  final int comparavel;
  final int antes;
  final List<String?> categorias;

  const TotalPessoa(this.pessoaId, this.total, this.antes, this.categorias, {int? comparavel})
      : comparavel = comparavel ?? total;

  int? get variacaoPct => variacao(comparavel, antes);
}

class RelatorioMes {
  final Mes mes;

  /// O mês inteiro (bate com o orçamento).
  final int total;

  /// Este mês e o anterior no mesmo pedaço: até o mesmo dia se [comparadoAteODia].
  final int totalComparavel;
  final int totalAntes;
  final bool comparadoAteODia;
  final List<TotalCategoria> categorias;
  final List<TotalPessoa> pessoas;

  const RelatorioMes({
    required this.mes,
    required this.total,
    required this.totalComparavel,
    required this.totalAntes,
    required this.comparadoAteODia,
    required this.categorias,
    required this.pessoas,
  });

  int? get variacaoPct => variacao(totalComparavel, totalAntes);

  int get diferenca => totalComparavel - totalAntes;
}

/// Gastos do [mes] por categoria e por pessoa, comparados com o mês anterior.
/// Com [ateODia], a comparação usa só as linhas até o mesmo dia dos dois meses
/// (parcelas com data mais para frente no mês não deixam a comparação injusta).
/// Com [comparar] false, não há comparação (variação fica nula).
RelatorioMes relatorioDoMes(Iterable<LinhaRelatorio> linhas, Mes mes, {bool ateODia = false, bool comparar = true}) {
  final gastos = linhas.where((l) => l.despesa).toList();
  final doMes = gastos.where((l) => l.mes == mes).toList();
  final comparaveis = doMes.where((l) => !ateODia || l.ateODia).toList();
  final antes = comparar ? gastos.where((l) => l.mes == mes.anterior && (!ateODia || l.ateODia)).toList() : <LinhaRelatorio>[];

  Map<K, int> somar<K>(Iterable<LinhaRelatorio> ls, K Function(LinhaRelatorio) chave) {
    final m = <K, int>{};
    for (final l in ls) {
      m.update(chave(l), (v) => v + l.total, ifAbsent: () => l.total);
    }
    return m;
  }

  final porCat = somar(doMes, (l) => l.categoriaId);
  final porCatComp = somar(comparaveis, (l) => l.categoriaId);
  final porCatAntes = somar(antes, (l) => l.categoriaId);
  final quantos = <String?, int>{};
  for (final l in doMes) {
    quantos.update(l.categoriaId, (v) => v + l.quantos, ifAbsent: () => l.quantos);
  }
  final categorias = [
    for (final e in porCat.entries)
      TotalCategoria(e.key, e.value, porCatAntes[e.key] ?? 0, quantos[e.key] ?? 0, comparavel: porCatComp[e.key] ?? 0),
  ]..sort((a, b) => b.total.compareTo(a.total));

  final porPessoa = somar(doMes, (l) => l.paraQuemId);
  final porPessoaComp = somar(comparaveis, (l) => l.paraQuemId);
  final porPessoaAntes = somar(antes, (l) => l.paraQuemId);
  final pessoas = [
    for (final e in porPessoa.entries)
      TotalPessoa(e.key, e.value, porPessoaAntes[e.key] ?? 0, _maioresCategorias(doMes.where((l) => l.paraQuemId == e.key)),
          comparavel: porPessoaComp[e.key] ?? 0),
  ]..sort((a, b) => b.total.compareTo(a.total));

  return RelatorioMes(
    mes: mes,
    total: doMes.fold(0, (s, l) => s + l.total),
    totalComparavel: comparaveis.fold(0, (s, l) => s + l.total),
    totalAntes: antes.fold(0, (s, l) => s + l.total),
    comparadoAteODia: ateODia && comparar,
    categorias: categorias,
    pessoas: pessoas,
  );
}

List<String?> _maioresCategorias(Iterable<LinhaRelatorio> linhas, {int maximo = 3}) {
  final m = <String?, int>{};
  for (final l in linhas) {
    m.update(l.categoriaId, (v) => v + l.total, ifAbsent: () => l.total);
  }
  final lista = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return lista.take(maximo).map((e) => e.key).toList();
}

/// Quanto cada categoria gastou em cada mês (para as barras da categoria).
Map<Mes, int> gastoPorMes(Iterable<LinhaRelatorio> linhas, String? categoriaId) {
  final m = <Mes, int>{};
  for (final l in linhas.where((l) => l.despesa && l.categoriaId == categoriaId)) {
    m.update(l.mes, (v) => v + l.total, ifAbsent: () => l.total);
  }
  return m;
}

/// Média dos meses que já acabaram (ignora o mês em andamento e os vazios do começo).
int mediaDosFechados(Map<Mes, int> porMes, List<Mes> meses, Mes atual) {
  final fechados = meses.where((m) => m.compareTo(atual) < 0).toList();
  final primeiro = fechados.indexWhere((m) => (porMes[m] ?? 0) > 0);
  if (primeiro < 0) return 0;
  final usados = fechados.sublist(primeiro);
  return usados.fold(0, (s, m) => s + (porMes[m] ?? 0)) ~/ usados.length;
}

/// Um mês na visão de 12 meses.
class MesResumo {
  final Mes mes;
  final int entrou;
  final int saiu;

  /// O mês ainda não acabou (fica fora da conta do que sobrou).
  final bool emAndamento;

  const MesResumo(this.mes, this.entrou, this.saiu, {this.emAndamento = false});

  int get sobrou => entrou - saiu;
}

/// Os [n] meses que terminam em [ultimo], do mais antigo para o mais novo.
/// Os meses vazios do começo (antes de usar o app) ficam de fora.
List<MesResumo> evolucao(Iterable<LinhaRelatorio> linhas, Mes ultimo, {int n = 12, required Mes atual}) {
  final entrou = <Mes, int>{}, saiu = <Mes, int>{};
  for (final l in linhas) {
    final m = l.despesa ? saiu : entrou;
    m.update(l.mes, (v) => v + l.total, ifAbsent: () => l.total);
  }
  final lista = [
    for (var i = n - 1; i >= 0; i--)
      MesResumo(ultimo.mais(-i), entrou[ultimo.mais(-i)] ?? 0, saiu[ultimo.mais(-i)] ?? 0,
          emAndamento: ultimo.mais(-i).compareTo(atual) >= 0),
  ];
  final primeiro = lista.indexWhere((m) => m.entrou > 0 || m.saiu > 0);
  return primeiro < 0 ? [] : lista.sublist(primeiro);
}

/// Resumo do que sobrou nos meses que já acabaram.
class SobraDoPeriodo {
  final int total;
  final int meses;
  final List<Mes> noVermelho;

  const SobraDoPeriodo(this.total, this.meses, this.noVermelho);

  int get media => meses == 0 ? 0 : total ~/ meses;
}

SobraDoPeriodo sobraDoPeriodo(List<MesResumo> meses) {
  final fechados = meses.where((m) => !m.emAndamento).toList();
  return SobraDoPeriodo(
    fechados.fold(0, (s, m) => s + m.sobrou),
    fechados.length,
    [for (final m in fechados) if (m.sobrou < 0) m.mes],
  );
}

/// Fatias da rosca: as maiores categorias e o resto junto em "Outras".
/// Devolve (categoriaId, total, ehOutras).
List<(String?, int, bool)> fatiasDaRosca(List<TotalCategoria> categorias, {int maximo = 6}) {
  final positivas = categorias.where((c) => c.total > 0).toList();
  if (positivas.length <= maximo) return [for (final c in positivas) (c.categoriaId, c.total, false)];
  final resto = positivas.skip(maximo - 1).fold(0, (s, c) => s + c.total);
  return [
    for (final c in positivas.take(maximo - 1)) (c.categoriaId, c.total, false),
    (null, resto, true),
  ];
}
