import 'package:financas_familia/core/filtro.dart';
import 'package:financas_familia/core/mes.dart';
import 'package:financas_familia/core/relatorio.dart';
import 'package:financas_familia/data/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

const _nov = Mes(2026, 11);
const _dez = Mes(2026, 12);

const _ana = Membro(id: 'ana', familiaId: 'f', usuarioId: 'u1', papel: Papel.admin, apelido: 'Ana');
const _joao = Membro(id: 'joao', familiaId: 'f', usuarioId: 'u2', papel: Papel.adulto, apelido: 'João');
final _membros = {_ana.id: _ana, _joao.id: _joao};

const _casa = Conta(
    id: 'casa', familiaId: 'f', donoId: null, tipo: TipoConta.corrente, nome: 'Casa', saldoInicial: 0,
    visivelPara: Visibilidade.familia);
const _daAna = Conta(
    id: 'ana-priv', familiaId: 'f', donoId: 'ana', tipo: TipoConta.corrente, nome: 'Da Ana', saldoInicial: 0,
    visivelPara: Visibilidade.privada);
final _contas = {_casa.id: _casa, _daAna.id: _daAna};

LinhaRelatorio _g(Mes mes, String cat, int total,
        {String conta = 'casa', String? para, bool ateODia = true, bool despesa = true, int quantos = 1}) =>
    LinhaRelatorio(
      mes: mes,
      despesa: despesa,
      contaId: conta,
      categoriaId: cat,
      paraQuemId: para,
      ateODia: ateODia,
      total: total,
      quantos: quantos,
    );

void main() {
  group('linha do banco', () {
    test('lê o json da função', () {
      final l = LinhaRelatorio.fromJson({
        'mes': '2026-12-01',
        'tipo': 'despesa',
        'conta_id': 'casa',
        'categoria_id': 'mercado',
        'para_quem_id': null,
        'da_familia': false,
        'ate_o_dia': false,
        'total_centavos': 81240,
        'quantos': 3,
      });
      expect(l.mes, _dez);
      expect(l.despesa, isTrue);
      expect(l.ateODia, isFalse);
      expect(l.total, 81240);
      expect(l.quantos, 3);
    });
  });

  group('variação', () {
    test('arredonda e não compara com zero', () {
      expect(variacao(81240, 68850), 18);
      expect(variacao(65000, 65000), 0);
      expect(variacao(23680, 28000), -15);
      expect(variacao(100, 0), isNull);
    });
  });

  group('gastos do mês', () {
    final linhas = [
      _g(_dez, 'mercado', 81240, para: 'ana', quantos: 3),
      _g(_dez, 'lazer', 14000, para: 'joao'),
      _g(_dez, 'moradia', 65000),
      _g(_nov, 'mercado', 50000, para: 'ana'),
      _g(_nov, 'mercado', 18850, para: 'ana', ateODia: true),
      _g(_nov, 'mercado', 40000, para: 'ana', ateODia: false), // depois do dia 11
      _g(_nov, 'lazer', 21000, para: 'joao'),
      _g(_dez, 'salario', 900000, despesa: false), // entrada não é gasto
    ];

    test('soma por categoria, da maior para a menor, e compara até o mesmo dia', () {
      final r = relatorioDoMes(linhas, _dez, ateODia: true);
      expect(r.total, 81240 + 14000 + 65000);
      expect(r.totalAntes, 50000 + 18850 + 21000);
      expect(r.categorias.map((c) => c.categoriaId), ['mercado', 'moradia', 'lazer']);
      expect(r.categorias.first.antes, 68850);
      expect(r.categorias.first.variacaoPct, 18);
      expect(r.categorias.first.quantos, 3);
      expect(r.categorias[1].variacaoPct, isNull); // moradia não tinha em novembro
      expect(r.categorias[2].variacaoPct, -33);
    });

    test('parcela com data mais para frente conta no total, mas não na comparação', () {
      final comParcela = [...linhas, _g(_dez, 'mercado', 12000, para: 'ana', ateODia: false)];
      final r = relatorioDoMes(comParcela, _dez, ateODia: true);
      expect(r.total, 81240 + 14000 + 65000 + 12000);
      expect(r.totalComparavel, 81240 + 14000 + 65000);
      expect(r.categorias.first.total, 93240);
      expect(r.categorias.first.variacaoPct, 18);
      expect(r.diferenca, 160240 - 89850);
    });

    test('sem comparar: nenhuma variação', () {
      final r = relatorioDoMes(linhas, _dez, comparar: false);
      expect(r.variacaoPct, isNull);
      expect(r.categorias.every((c) => c.variacaoPct == null), isTrue);
      expect(r.comparadoAteODia, isFalse);
    });

    test('mês que já acabou compara com o anterior inteiro', () {
      final r = relatorioDoMes(linhas, _dez);
      expect(r.totalAntes, 50000 + 18850 + 40000 + 21000);
    });

    test('por pessoa: para quem foi, Casa quando ninguém, com as maiores categorias', () {
      final r = relatorioDoMes(linhas, _dez, ateODia: true);
      expect(r.pessoas.map((p) => p.pessoaId), ['ana', null, 'joao']);
      expect(r.pessoas.first.categorias, ['mercado']);
      expect(r.pessoas.last.variacaoPct, -33);
    });
  });

  group('filtro Eu / Família', () {
    final linhas = [
      _g(_dez, 'mercado', 1000),
      _g(_dez, 'lazer', 2000, conta: 'ana-priv', para: 'ana'),
      _g(_dez, 'lazer', 3000, para: 'joao'),
    ];

    test('Família não soma a conta privada da Ana', () {
      final f = filtrarRelatorio(linhas,
          visao: Visao.familia, contas: _contas, membros: _membros, meuMembroId: 'ana');
      expect(f.map((l) => l.total), [1000, 3000]);
    });

    test('Eu soma as minhas contas e o que foi para mim', () {
      final eu = filtrarRelatorio(linhas,
          visao: Visao.eu, contas: _contas, membros: _membros, meuMembroId: 'ana');
      expect(eu.map((l) => l.total), [2000]);
      final joao = filtrarRelatorio(linhas,
          visao: Visao.eu, contas: _contas, membros: _membros, meuMembroId: 'joao');
      expect(joao.map((l) => l.total), [3000]);
    });

    test('só as contas escolhidas', () {
      final f = filtrarRelatorio(linhas,
          visao: Visao.familia, contas: _contas, membros: _membros, meuMembroId: 'ana', soContas: {'ana-priv'});
      expect(f, isEmpty); // a conta privada não está na visão Família
    });
  });

  group('12 meses', () {
    final linhas = [
      _g(const Mes(2026, 3), 'salario', 945000, despesa: false),
      _g(const Mes(2026, 3), 'mercado', 981000),
      _g(const Mes(2026, 4), 'salario', 920000, despesa: false),
      _g(const Mes(2026, 4), 'mercado', 812000),
      _g(_dez, 'salario', 920000, despesa: false),
      _g(_dez, 'mercado', 253760),
    ];

    test('corta os meses vazios do começo e marca o mês em andamento', () {
      final e = evolucao(linhas, _dez, atual: _dez);
      expect(e.first.mes, const Mes(2026, 3));
      expect(e.length, 10);
      expect(e.last.emAndamento, isTrue);
      expect(e[1].sobrou, 108000);
      expect(e[2].entrou, 0); // maio vazio no meio continua
    });

    test('sobra soma só os meses que acabaram e lista os no vermelho', () {
      final s = sobraDoPeriodo(evolucao(linhas, _dez, atual: _dez));
      expect(s.total, (945000 - 981000) + (920000 - 812000));
      expect(s.meses, 9);
      expect(s.noVermelho, [const Mes(2026, 3)]);
    });

    test('sem nada lançado volta vazio', () {
      expect(evolucao(const [], _dez, atual: _dez), isEmpty);
    });
  });

  group('categoria em 6 meses', () {
    test('média só dos meses fechados, a partir do primeiro com gasto', () {
      final linhas = [
        _g(const Mes(2026, 9), 'mercado', 150000),
        _g(const Mes(2026, 10), 'mercado', 146000),
        _g(_nov, 'mercado', 154000),
        _g(_dez, 'mercado', 81240),
        _g(_nov, 'lazer', 99999),
      ];
      final porMes = gastoPorMes(linhas, 'mercado');
      expect(porMes[_nov], 154000);
      final meses = [for (var i = 5; i >= 0; i--) _dez.mais(-i)];
      expect(mediaDosFechados(porMes, meses, _dez), 150000);
    });
  });

  group('rosca', () {
    test('junta o que passa de 6 fatias em Outras', () {
      final cats = [for (var i = 0; i < 8; i++) TotalCategoria('c$i', 800 - i * 100, 0, 1)];
      final f = fatiasDaRosca(cats);
      expect(f.length, 6);
      expect(f.last.$3, isTrue);
      expect(f.last.$2, 300 + 200 + 100);
      expect(f.fold(0, (s, x) => s + x.$2), cats.fold(0, (s, c) => s + c.total));
    });
  });
}
