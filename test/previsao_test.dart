import 'package:financas_familia/core/mes.dart';
import 'package:financas_familia/core/meta.dart';
import 'package:financas_familia/core/previsao.dart';
import 'package:financas_familia/core/relatorio.dart';
import 'package:flutter_test/flutter_test.dart';

ContaDoMes conta(String nome, int dia, int valor,
        {OrigemConta origem = OrigemConta.fixo, bool pago = false, bool noCartao = false}) =>
    ContaDoMes(
        chave: nome, nome: nome, data: DateTime(2026, 12, dia), valor: valor, origem: origem, pago: pago, noCartao: noCartao);

void main() {
  final hoje = DateTime(2026, 12, 11);

  group('previsão do mês', () {
    final contas = [
      conta('Nubank', 5, 128430, origem: OrigemConta.fatura, pago: true),
      conta('Plano de saúde', 10, 41200, pago: true),
      conta('Internet', 11, 11990),
      conta('Aluguel', 15, 145000),
      conta('Itaú Visa', 18, 94000, origem: OrigemConta.fatura),
      conta('Energia', 22, 23000),
      conta('Salário', 30, 520000, origem: OrigemConta.receita),
    ];

    test('só o que falta entra: saldo − fixos − faturas + receitas', () {
      final p = calcularPrevisao(hoje: hoje, saldoHoje: 684210, contas: contas);
      expect(p.fixosFaltam, 11990 + 145000 + 23000);
      expect(p.faturasFaltam, 94000);
      expect(p.noFimDoMes, 684210 - 179990 - 94000 + 520000);
      expect(p.diasRestantes, 20);
      expect(p.realista, isNull, reason: 'sem média do dia a dia, não inventa estimativa');
    });

    test('receita já recebida não conta de novo; a que falta entra', () {
      final p = calcularPrevisao(hoje: hoje, saldoHoje: 0, contas: [
        conta('Salário', 5, 500000, origem: OrigemConta.receita, pago: true),
        conta('Freela', 20, 80000, origem: OrigemConta.receita),
      ]);
      expect(p.receitasFaltam, 80000);
    });

    test('gasto fixo no cartão não sai do saldo neste mês (entra pela fatura)', () {
      final p = calcularPrevisao(hoje: hoje, saldoHoje: 100000, contas: [
        conta('Netflix', 20, 5590, noCartao: true),
        conta('Aluguel', 15, 145000),
      ]);
      expect(p.fixosFaltam, 145000);
    });

    test('o guardado em metas sai do livre', () {
      final sem = calcularPrevisao(hoje: hoje, saldoHoje: 100000, contas: []);
      final com = calcularPrevisao(hoje: hoje, saldoHoje: 100000, contas: [], reservado: 30000);
      expect(sem.noFimDoMes - com.noFimDoMes, 30000);
    });

    test('estimativa realista desconta a média diária dos dias que faltam', () {
      final p = calcularPrevisao(hoje: hoje, saldoHoje: 500000, contas: [], mediaDia: 11800);
      expect(p.diaADia, 11800 * 20);
      expect(p.realista, 500000 - 11800 * 20);
    });

    test('no último dia do mês não restam dias', () {
      final p = calcularPrevisao(hoje: DateTime(2026, 12, 31), saldoHoje: 1, contas: [], mediaDia: 5000);
      expect(p.diasRestantes, 0);
      expect(p.realista, 1);
    });

    test('situação: atrasada, hoje, a vencer e paga', () {
      expect(conta('a', 8, 1).situacao(hoje), SituacaoConta.atrasada);
      expect(conta('a', 11, 1).situacao(hoje), SituacaoConta.hoje);
      expect(conta('a', 12, 1).situacao(hoje), SituacaoConta.aVencer);
      expect(conta('a', 1, 1, pago: true).situacao(hoje), SituacaoConta.paga);
    });

    test('ordem: o que falta por dia, as pagas no fim', () {
      final ordem = ordenarContas(contas, hoje).map((c) => c.nome).toList();
      expect(ordem, ['Internet', 'Aluguel', 'Itaú Visa', 'Energia', 'Salário', 'Nubank', 'Plano de saúde']);
    });
  });

  group('gasto médio do dia a dia', () {
    test('tira os gastos fixos e divide pelos dias dos meses fechados', () {
      final meses = [
        MesResumo(const Mes(2026, 9), 0, 300000 + 90000), // 30 dias
        MesResumo(const Mes(2026, 10), 0, 300000 + 93000), // 31 dias
        MesResumo(const Mes(2026, 11), 0, 300000 + 90000), // 30 dias
        MesResumo(const Mes(2026, 12), 0, 50000, emAndamento: true),
      ];
      // gasto total 1.173.000 − 3 × 300.000 = 273.000 em 91 dias = 3.000 por dia
      expect(mediaDoDiaADia(meses, fixosPorMes: 300000), 3000);
    });

    test('nunca fica negativa e é nula sem mês fechado', () {
      expect(mediaDoDiaADia([MesResumo(const Mes(2026, 11), 0, 100000)], fixosPorMes: 500000), 0);
      expect(mediaDoDiaADia([MesResumo(const Mes(2026, 12), 0, 100000, emAndamento: true)], fixosPorMes: 0), isNull);
      expect(mediaDoDiaADia([], fixosPorMes: 0), isNull);
    });
  });

  group('metas', () {
    final h = DateTime(2026, 12, 11);

    test('progresso e percentual', () {
      const p = ProgressoMeta(600000, 215000);
      expect(p.percentual, 35);
      expect(p.falta, 385000);
      expect(p.concluida, isFalse);
      expect(const ProgressoMeta(1000, 999).percentual, 99);
      expect(const ProgressoMeta(1000, 1500).fracao, 1.0);
      expect(const ProgressoMeta(1000, 1500).concluida, isTrue);
    });

    test('meses para guardar: contam o mês de hoje e o do prazo, no mínimo 1', () {
      expect(mesesParaGuardar(DateTime(2027, 7, 31), h), 8);
      expect(mesesParaGuardar(DateTime(2027, 1, 31), h), 2);
      expect(mesesParaGuardar(DateTime(2026, 12, 31), h), 1);
      expect(mesesParaGuardar(DateTime(2026, 10, 1), h), 1);
    });

    test('sugestão por mês arredonda para cima em R\$ 10 e não passa do que falta', () {
      // faltam 3.850 em 8 meses = 481,25 → 490
      expect(sugestaoPorMes(alvo: 600000, guardado: 215000, prazo: DateTime(2027, 7, 31), hoje: h), 49000);
      // 1.000 em 3 meses (dez, jan, fev) = 333,33 → 340
      expect(sugestaoPorMes(alvo: 100000, guardado: 0, prazo: DateTime(2027, 2, 28), hoje: h), 34000);
      // falta R$ 3: sugere R$ 3, não R$ 10
      expect(sugestaoPorMes(alvo: 10000, guardado: 9700, prazo: DateTime(2027, 3, 31), hoje: h), 300);
    });

    test('sem sugestão sem prazo ou com a meta concluída', () {
      expect(sugestaoPorMes(alvo: 1000, guardado: 0, prazo: null, hoje: h), isNull);
      expect(sugestaoPorMes(alvo: 1000, guardado: 1000, prazo: DateTime(2027, 1, 1), hoje: h), isNull);
    });

    test('prazo que passou', () {
      expect(prazoPassou(alvo: 1000, guardado: 0, prazo: DateTime(2026, 12, 10), hoje: h), isTrue);
      expect(prazoPassou(alvo: 1000, guardado: 0, prazo: DateTime(2026, 12, 11), hoje: h), isFalse);
      expect(prazoPassou(alvo: 1000, guardado: 1000, prazo: DateTime(2026, 1, 1), hoje: h), isFalse);
      expect(prazoPassou(alvo: 1000, guardado: 0, prazo: null, hoje: h), isFalse);
    });
  });
}
