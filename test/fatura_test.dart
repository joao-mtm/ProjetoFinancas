import 'package:financas_familia/core/fatura.dart';
import 'package:financas_familia/core/mes.dart';
import 'package:financas_familia/data/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

const _nubank = Conta(
  id: 'nu',
  familiaId: 'f',
  donoId: null,
  tipo: TipoConta.cartao,
  nome: 'Nubank',
  saldoInicial: 0,
  visivelPara: Visibilidade.familia,
  diaFechamento: 28,
  diaVencimento: 5,
  limite: 500000,
);

Transacao _compra(int valor, DateTime data, {TipoTransacao tipo = TipoTransacao.despesa, Mes? fatura}) => Transacao(
      id: '$valor-$data',
      familiaId: 'f',
      contaId: 'nu',
      categoriaId: null,
      autorId: null,
      paraQuemId: null,
      tipo: tipo,
      valor: valor,
      data: data,
      descricao: null,
      daFamilia: false,
      versao: 1,
      fatura: fatura,
    );

Transacao _pagamento(int valor, DateTime data, Mes fatura) => Transacao(
      id: 'pag-$valor-$data',
      familiaId: 'f',
      contaId: 'corrente',
      categoriaId: null,
      autorId: null,
      paraQuemId: null,
      tipo: TipoTransacao.transferencia,
      valor: valor,
      data: data,
      descricao: null,
      daFamilia: false,
      versao: 1,
      contaDestinoId: 'nu',
      fatura: fatura,
    );

void main() {
  group('fatura da compra (igual ao banco)', () {
    test('nome do mês em que vence', () {
      expect(faturaDaCompra(DateTime(2026, 12, 10), 28, 5), const Mes(2027, 1));
      expect(faturaDaCompra(DateTime(2026, 12, 28), 28, 5), const Mes(2027, 1));
      expect(faturaDaCompra(DateTime(2026, 12, 29), 28, 5), const Mes(2027, 2));
      expect(faturaDaCompra(DateTime(2026, 12, 3), 6, 13), const Mes(2026, 12));
      expect(faturaDaCompra(DateTime(2026, 12, 7), 6, 13), const Mes(2027, 1));
      expect(faturaDaCompra(DateTime(2027, 2, 28), 30, 7), const Mes(2027, 3));
      expect(faturaDaCompra(DateTime(2027, 1, 31), 30, 7), const Mes(2027, 3));
    });

    test('dias de fechamento e vencimento de cada fatura', () {
      expect(fechamentoDa(const Mes(2027, 1), 28, 5), DateTime(2026, 12, 28));
      expect(vencimentoDa(const Mes(2027, 1), 5), DateTime(2027, 1, 5));
      expect(fechamentoDa(const Mes(2026, 12), 6, 13), DateTime(2026, 12, 6));
      // Fevereiro fecha no último dia
      expect(fechamentoDa(const Mes(2027, 3), 30, 7), DateTime(2027, 2, 28));
      expect(vencimentoDa(const Mes(2027, 2), 31), DateTime(2027, 2, 28));
    });

    test('rótulo com o ano só quando está longe', () {
      final hoje = DateTime(2026, 12, 10);
      expect(rotuloFatura(const Mes(2027, 1), hoje: hoje), 'janeiro');
      expect(rotuloFatura(const Mes(2028, 1), hoje: hoje), 'janeiro de 2028');
    });
  });

  group('faturas do cartão', () {
    final hoje = DateTime(2026, 12, 10);

    test('agrupa por fatura, soma estornos e pagamentos', () {
      final faturas = faturasDoCartao(_nubank, [
        _compra(31240, DateTime(2026, 12, 10)),
        _compra(12000, DateTime(2026, 12, 8)),
        _compra(2000, DateTime(2026, 12, 9), tipo: TipoTransacao.receita), // estorno
        _compra(12000, DateTime(2027, 1, 8)), // parcela 2
        _compra(5000, DateTime(2026, 11, 20)),
        _pagamento(5000, DateTime(2026, 12, 4), const Mes(2026, 12)),
      ], hoje);

      expect(faturas.map((f) => f.mes), [const Mes(2026, 12), const Mes(2027, 1), const Mes(2027, 2)]);
      final dez = faturas[0];
      expect(dez.total, 5000);
      expect(dez.situacao(hoje), SituacaoFatura.paga);
      expect(dez.pagaEm, DateTime(2026, 12, 4));

      final jan = faturas[1];
      expect(jan.total, 31240 + 12000 - 2000);
      expect(jan.situacao(hoje), SituacaoFatura.aberta);
      expect(jan.compras.first.data, DateTime(2026, 12, 10)); // mais nova primeiro

      expect(faturas[2].total, 12000);
    });

    test('usa a fatura que o banco gravou, mesmo se os dias mudaram depois', () {
      final f = faturasDoCartao(_nubank, [_compra(100, DateTime(2026, 12, 10), fatura: const Mes(2026, 12))], hoje);
      expect(f.first.mes, const Mes(2026, 12));
    });

    test('sempre mostra a fatura aberta, mesmo sem compras', () {
      final f = faturasDoCartao(_nubank, [], hoje);
      expect(f.single.mes, const Mes(2027, 1));
      expect(f.single.total, 0);
    });

    test('cartão sem dias não tem fatura', () {
      const semDias = Conta(
        id: 'x',
        familiaId: 'f',
        donoId: null,
        tipo: TipoConta.cartao,
        nome: 'X',
        saldoInicial: 0,
        visivelPara: Visibilidade.familia,
      );
      expect(faturasDoCartao(semDias, [_compra(100, hoje)], hoje), isEmpty);
    });

    test('fechada, vencida, pagamento parcial e urgência', () {
      final mes = const Mes(2026, 12);
      final f = Fatura(
        contaId: 'nu',
        mes: mes,
        fecha: DateTime(2026, 12, 6),
        vence: DateTime(2026, 12, 13),
        compras: [_compra(98000, DateTime(2026, 11, 20))],
        pago: 50000,
        pagamentos: [_pagamento(50000, DateTime(2026, 12, 10), mes)],
      );
      expect(f.situacao(DateTime(2026, 12, 6)), SituacaoFatura.aberta);
      expect(f.situacao(DateTime(2026, 12, 10)), SituacaoFatura.fechada);
      expect(f.falta, 48000);
      expect(f.diasParaVencer(DateTime(2026, 12, 10, 15, 30)), 3);
      expect(f.urgente(DateTime(2026, 12, 10)), isTrue);
      expect(f.urgente(DateTime(2026, 12, 7)), isFalse); // faltam 6 dias
      expect(f.situacao(DateTime(2026, 12, 14)), SituacaoFatura.vencida);
    });

    test('destaque: fechada sem pagar primeiro, senão a aberta', () {
      final faturas = faturasDoCartao(_nubank, [
        _compra(5000, DateTime(2026, 11, 20)), // fatura de dezembro, venceu dia 5
        _compra(100, DateTime(2026, 12, 10)),
      ], hoje);
      expect(faturaEmDestaque(faturas, hoje)!.mes, const Mes(2026, 12));
      expect(faturaEmDestaque(faturas, hoje)!.situacao(hoje), SituacaoFatura.vencida);

      final semDivida = faturasDoCartao(_nubank, [_compra(100, DateTime(2026, 12, 10))], hoje);
      expect(faturaEmDestaque(semDivida, hoje)!.mes, const Mes(2027, 1));
    });

    test('pagamentos abatem da fatura mais antiga, mesmo sem fatura marcada', () {
      final semFatura = Transacao(
        id: 'antigo',
        familiaId: 'f',
        contaId: 'corrente',
        categoriaId: null,
        autorId: null,
        paraQuemId: null,
        tipo: TipoTransacao.transferencia,
        valor: 7000,
        data: DateTime(2026, 11, 3),
        descricao: null,
        daFamilia: false,
        versao: 1,
        contaDestinoId: 'nu',
      );
      final faturas = faturasDoCartao(_nubank, [
        _compra(5000, DateTime(2026, 10, 10)), // fatura de novembro
        _compra(4000, DateTime(2026, 11, 10)), // fatura de dezembro
        _compra(3000, DateTime(2026, 12, 10)), // fatura de janeiro (aberta)
        semFatura, // de antes da Etapa 1
        // Marcou janeiro, mas ainda falta dezembro: abate dezembro primeiro
        _pagamento(2000, DateTime(2026, 12, 9), const Mes(2027, 1)),
      ], hoje);
      final porMes = {for (final f in faturas) f.mes: f};
      expect(porMes[const Mes(2026, 11)]!.falta, 0);
      expect(porMes[const Mes(2026, 12)]!.falta, 0); // 2000 do antigo + 2000 do novo
      expect(porMes[const Mes(2027, 1)]!.falta, 3000);
      expect(porMes[const Mes(2026, 12)]!.pagamentos.length, 2);
      expect(faturaEmDestaque(faturas, hoje)!.mes, const Mes(2027, 1));
    });

    test('pagar a mais vira crédito na fatura seguinte', () {
      final faturas = faturasDoCartao(_nubank, [
        _compra(5000, DateTime(2026, 11, 10)),
        _compra(3000, DateTime(2026, 12, 10)),
        _pagamento(6000, DateTime(2026, 12, 4), const Mes(2026, 12)),
      ], hoje);
      expect(faturas[0].falta, 0);
      expect(faturas[1].pago, 1000);
      expect(faturas[1].falta, 2000);
    });

    test('parcela que ainda está no celular segue a fatura da parcela 1', () {
      // Fecha dia 28: compra em 30/01 é da fatura de março; a parcela 2 (28/02) vai para abril
      Transacao parcela(int n, DateTime d, {Mes? fatura}) => Transacao(
            id: 'p$n',
            familiaId: 'f',
            contaId: 'nu',
            categoriaId: null,
            autorId: null,
            paraQuemId: null,
            tipo: TipoTransacao.despesa,
            valor: 10000,
            data: d,
            descricao: null,
            daFamilia: false,
            versao: 1,
            parcelaGrupo: 'g',
            parcelaNum: n,
            parcelaTotal: 3,
            fatura: fatura,
          );
      final faturas = faturasDoCartao(_nubank, [
        parcela(1, DateTime(2027, 1, 30)),
        parcela(2, DateTime(2027, 2, 28)),
        parcela(3, DateTime(2027, 3, 30)),
      ], hoje);
      final comParcela = faturas.where((f) => f.compras.isNotEmpty).map((f) => f.mes).toList();
      expect(comParcela, [const Mes(2027, 3), const Mes(2027, 4), const Mes(2027, 5)]);
    });

    test('ajuste de saldo não entra na fatura', () {
      final faturas = faturasDoCartao(_nubank, [
        _compra(3000, DateTime(2026, 12, 10)),
        _compra(9000, DateTime(2026, 12, 10), tipo: TipoTransacao.ajuste),
      ], hoje);
      expect(faturas.single.total, 3000);
    });

    test('limite livre desconta toda a dívida, inclusive parcelas futuras', () {
      expect(limiteLivre(500000, -232030), 267970);
      expect(limiteLivre(500000, 1000), 500000); // pagou a mais: crédito não aumenta o limite
      expect(limiteUsado(-232030), 232030);
    });
  });
}
