import 'package:financas_familia/core/dinheiro.dart';
import 'package:financas_familia/core/fila_offline.dart';
import 'package:financas_familia/core/filtro.dart';
import 'package:financas_familia/core/mes.dart';
import 'package:financas_familia/core/orcamento.dart';
import 'package:financas_familia/data/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('dinheiro', () {
    test('formata em reais com milhar e centavos', () {
      expect(formatarReais(0), 'R\$ 0,00');
      expect(formatarReais(5), 'R\$ 0,05');
      expect(formatarReais(34990), 'R\$ 349,90');
      expect(formatarReais(123456789), 'R\$ 1.234.567,89');
      expect(formatarReais(-50000), '−R\$ 500,00');
      expect(formatarReais(100000, comSimbolo: false), '1.000,00');
    });

    test('formato curto corta os centavos', () {
      expect(formatarReaisCurto(206099), 'R\$ 2.060');
    });

    test('teclado preenche pela direita', () {
      final t = TecladoValor();
      for (final d in ['0', '1', '2', '3', '4']) {
        t.digitar(d);
      }
      expect(t.centavos, 1234);
      t.apagar();
      expect(t.centavos, 123);
      t.limpar();
      expect(t.vazio, isTrue);
    });

    test('teclado limita o tamanho', () {
      final t = TecladoValor();
      for (var i = 0; i < 12; i++) {
        t.digitar('9');
      }
      expect(t.centavos, 999999999);
    });
  });

  group('mês', () {
    test('vira o ano', () {
      expect(const Mes(2026, 12).seguinte, const Mes(2027, 1));
      expect(const Mes(2027, 1).anterior, const Mes(2026, 12));
      expect(const Mes(2026, 12).fimExclusivo, DateTime(2027, 1));
    });

    test('rótulos em português', () {
      final hoje = DateTime(2026, 12, 5);
      expect(const Mes(2026, 11).rotulo(hoje: hoje), 'novembro');
      expect(const Mes(2025, 3).rotulo(hoje: hoje), 'março de 2025');
      expect(rotuloDia(DateTime(2026, 12, 5), hoje: hoje), 'Hoje');
      expect(rotuloDia(DateTime(2026, 12, 4), hoje: hoje), 'Ontem');
      expect(rotuloDia(DateTime(2026, 11, 28), hoje: hoje), 'sábado, 28 de novembro');
    });

    test('data local sem fuso', () {
      expect(dataIso(DateTime(2026, 3, 7, 23, 59)), '2026-03-07');
      expect(lerDataIso('2026-03-07'), DateTime(2026, 3, 7));
    });
  });

  group('orçamento', () {
    test('estados em 80% e acima do limite', () {
      expect(estadoDoLimite(100, null), EstadoLimite.semLimite);
      expect(estadoDoLimite(79, 100), EstadoLimite.tranquilo);
      expect(estadoDoLimite(80, 100), EstadoLimite.perto);
      expect(estadoDoLimite(100, 100), EstadoLimite.perto);
      expect(estadoDoLimite(101, 100), EstadoLimite.estourado);
    });

    test('resumo separa o que está fora do orçamento', () {
      final r = ResumoMes.de(const [
        LinhaOrcamento(categoriaId: 'a', limite: 80000, gasto: 61000),
        LinhaOrcamento(categoriaId: 'b', limite: 20000, gasto: 25000),
        LinhaOrcamento(categoriaId: 'c', limite: null, gasto: 9000),
      ]);
      expect(r.totalLimites, 100000);
      expect(r.restante, 14000);
      expect(r.gastoTotal, 95000);
      expect(r.estado, EstadoLimite.perto);
    });

    test('perto do limite ordena pelo mais cheio', () {
      final l = pertoDoLimite(const [
        LinhaOrcamento(categoriaId: 'a', limite: 100, gasto: 85),
        LinhaOrcamento(categoriaId: 'b', limite: 100, gasto: 130),
        LinhaOrcamento(categoriaId: 'c', limite: 100, gasto: 10),
      ]);
      expect(l.map((e) => e.categoriaId), ['b', 'a']);
    });
  });

  group('filtro eu / família', () {
    const ana = Membro(id: 'm1', familiaId: 'f', usuarioId: 'u1', papel: Papel.admin, apelido: 'Ana');
    const lia = Membro(id: 'm3', familiaId: 'f', usuarioId: 'u3', papel: Papel.dependente, apelido: 'Lia');
    final membros = {ana.id: ana, lia.id: lia};
    const casa = Conta(id: 'c1', familiaId: 'f', donoId: null, tipo: TipoConta.corrente, nome: 'Casa', saldoInicial: 0, visivelPara: Visibilidade.familia);
    const minha = Conta(id: 'c2', familiaId: 'f', donoId: 'm1', tipo: TipoConta.dinheiro, nome: 'Carteira', saldoInicial: 0, visivelPara: Visibilidade.privada);
    const mesada = Conta(id: 'c3', familiaId: 'f', donoId: 'm3', tipo: TipoConta.mesada, nome: 'Mesada', saldoInicial: 0, visivelPara: Visibilidade.familia);
    final contas = {casa.id: casa, minha.id: minha, mesada.id: mesada};

    Transacao t(String conta, {String? paraQuem, bool daFamilia = false}) => Transacao(
        id: 'x', familiaId: 'f', contaId: conta, categoriaId: null, autorId: 'm1', paraQuemId: paraQuem,
        tipo: TipoTransacao.despesa, valor: 100, data: DateTime(2026, 11, 1), descricao: null, daFamilia: daFamilia, versao: 1);

    bool ve(Transacao x, Visao v) => naVisao(x, v, contas: contas, membros: membros, meuMembroId: 'm1');

    test('família: compartilhada sim, privada só se marcada, mesada nunca', () {
      expect(ve(t('c1'), Visao.familia), isTrue);
      expect(ve(t('c2'), Visao.familia), isFalse);
      expect(ve(t('c2', daFamilia: true), Visao.familia), isTrue);
      expect(ve(t('c3'), Visao.familia), isFalse);
      expect(ve(t('desconhecida', daFamilia: true), Visao.familia), isTrue);
    });

    test('eu: minhas contas e o que foi para mim', () {
      expect(ve(t('c2'), Visao.eu), isTrue);
      expect(ve(t('c1'), Visao.eu), isFalse);
      expect(ve(t('c1', paraQuem: 'm1'), Visao.eu), isTrue);
    });

    test('padrões do lançamento rápido', () {
      expect(paraQuemPadrao(casa), isNull);
      expect(paraQuemPadrao(minha), 'm1');
      expect(contasParaLancar(contas.values, lia).map((c) => c.id), ['c3']);
      expect(contasParaLancar(contas.values, ana).map((c) => c.id), ['c1', 'c2']);
    });
  });

  group('fila offline', () {
    test('envia em ordem e para sem conexão', () async {
      final fila = FilaOffline(ArmazemNaMemoria());
      await fila.adicionar({'id': 'a'});
      await fila.adicionar({'id': 'b'});
      await fila.adicionar({'id': 'c'});
      final vistos = <String>[];
      final n = await fila.enviarPendentes((d) async {
        vistos.add(d['id']);
        return (d['id'] == 'b' ? ResultadoEnvio.semConexao : ResultadoEnvio.enviado, null);
      });
      expect(n, 1);
      expect(vistos, ['a', 'b']);
      expect(fila.pendentes.map((e) => e.id), ['b', 'c']);
    });

    test('recusado vai para revisar e pode voltar', () async {
      final fila = FilaOffline(ArmazemNaMemoria());
      await fila.adicionar({'id': 'a'});
      await fila.enviarPendentes((d) async => (ResultadoEnvio.recusado, 'Conta apagada'));
      expect(fila.pendentes, isEmpty);
      expect(fila.revisar.single.motivo, 'Conta apagada');
      await fila.tentarDeNovo('a');
      expect(fila.pendentes.single.id, 'a');
      expect(fila.revisar, isEmpty);
    });

    test('sobrevive a fechar o app', () async {
      final armazem = ArmazemNaMemoria();
      final fila = FilaOffline(armazem);
      await fila.adicionar({'id': 'a', 'valor_centavos': 500});
      await fila.editar('a', {'valor_centavos': 700});
      final reaberta = FilaOffline(armazem);
      await reaberta.carregar();
      expect(reaberta.pendentes.single.dados, {'valor_centavos': 700, 'id': 'a'});
    });
  });
}
