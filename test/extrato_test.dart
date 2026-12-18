import 'dart:convert';
import 'dart:typed_data';

import 'package:financas_familia/core/exportar.dart';
import 'package:financas_familia/core/extrato.dart';
import 'package:financas_familia/core/importar.dart';
import 'package:financas_familia/data/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

Transacao lanc(String id, int valor, DateTime data,
        {TipoTransacao tipo = TipoTransacao.despesa, String conta = 'c1', String? desc}) =>
    Transacao(
      id: id,
      familiaId: 'f',
      contaId: conta,
      categoriaId: null,
      autorId: null,
      paraQuemId: null,
      tipo: tipo,
      valor: valor,
      data: data,
      descricao: desc,
      daFamilia: false,
      versao: 1,
    );

void main() {
  group('números e datas', () {
    test('valores do jeito brasileiro e do jeito americano', () {
      expect(centavosDeTexto('1.234,56'), 123456);
      expect(centavosDeTexto('-1234.56'), -123456);
      expect(centavosDeTexto('R\$ 12,00'), 1200);
      expect(centavosDeTexto('(45,90)'), -4590);
      expect(centavosDeTexto('45,90-'), -4590);
      expect(centavosDeTexto('12,5'), 1250);
      expect(centavosDeTexto('1.234'), 123400, reason: 'três dígitos depois do ponto é milhar');
      expect(centavosDeTexto('1.234.567,89'), 123456789);
      expect(centavosDeTexto('0,99'), 99);
      expect(centavosDeTexto(''), isNull);
      expect(centavosDeTexto('abc'), isNull);
    });

    test('datas em vários formatos', () {
      expect(lerDataFlexivel('03/12/2026'), DateTime(2026, 12, 3));
      expect(lerDataFlexivel('03/12/26'), DateTime(2026, 12, 3));
      expect(lerDataFlexivel('2026-12-03'), DateTime(2026, 12, 3));
      expect(lerDataFlexivel('2026-12-03 14:30:00'), DateTime(2026, 12, 3));
      expect(lerDataFlexivel('20261203120000[-3:BRT]'), DateTime(2026, 12, 3));
      expect(lerDataFlexivel('31/02/2026'), isNull);
      expect(lerDataFlexivel('texto'), isNull);
    });

    test('arquivo em Latin-1 também é lido', () {
      expect(decodificarArquivo(Uint8List.fromList([0x43, 0x61, 0x66, 0xE9])), 'Café');
      expect(decodificarArquivo(Uint8List.fromList(utf8.encode('Café'))), 'Café');
    });
  });

  group('OFX', () {
    const ofx = '''
OFXHEADER:100
DATA:OFXSGML
<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKTRANLIST>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20261203120000[-3:BRT]
<TRNAMT>-312.40
<FITID>2026120301
<MEMO>SUPERMERCADO BOM PRECO
</STMTTRN>
<STMTTRN>
<TRNTYPE>CREDIT
<DTPOSTED>20261210
<TRNAMT>200,00
<FITID>2026121001
<NAME>PIX RECEBIDO JOAO
</STMTTRN>
<STMTTRN>
<DTPOSTED>20261211
<TRNAMT>0.00
<FITID>zero
<MEMO>ignorado
</STMTTRN>
</BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>''';

    test('lê lançamentos, código e descrição', () {
      expect(pareceOfx(ofx), isTrue);
      final l = lerOfx(ofx);
      expect(l.length, 2, reason: 'o de valor zero fica de fora');
      expect(l[0].data, DateTime(2026, 12, 3));
      expect(l[0].valor, -31240);
      expect(l[0].codigo, '2026120301');
      expect(l[0].descricao, 'SUPERMERCADO BOM PRECO');
      expect(l[1].valor, 20000);
      expect(l[1].descricao, 'PIX RECEBIDO JOAO');
    });

    test('FITID repetido no mesmo arquivo ganha sufixo', () {
      const xml = '<OFX><STMTTRN><DTPOSTED>20261205</DTPOSTED><TRNAMT>-5.00</TRNAMT><FITID>9</FITID><MEMO>Cafe</MEMO></STMTTRN><STMTTRN><DTPOSTED>20261205</DTPOSTED><TRNAMT>-5.00</TRNAMT><FITID>9</FITID><MEMO>Cafe</MEMO></STMTTRN></OFX>';
      expect(lerOfx(xml).map((l) => l.codigo), ['9', '9#2']);
    });

    test('OFX com as tags fechadas (XML) também funciona', () {
      const xml = '<OFX><STMTTRN><DTPOSTED>20261205</DTPOSTED><TRNAMT>-10.00</TRNAMT><FITID>a</FITID><MEMO>X &amp; Y</MEMO></STMTTRN></OFX>';
      final l = lerOfx(xml);
      expect(l.length, 1);
      expect(l.first.valor, -1000);
      expect(l.first.descricao, 'X & Y');
    });
  });

  group('CSV', () {
    test('separador e aspas', () {
      final r = lerCsv('Data;Histórico;Valor\r\n03/12/2026;"A; B ""C""";-312,40\r\n\r\n04/12/2026;Uber;-23,50\r\n');
      expect(r.length, 3);
      expect(r[1], ['03/12/2026', 'A; B "C"', '-312,40']);
      expect(lerCsv('date,title,amount\n2026-12-03,Ifood,64.90\n')[1], ['2026-12-03', 'Ifood', '64.90']);
    });

    test('adivinha as colunas pelo cabeçalho', () {
      final m = adivinharColunas(['Data', 'Histórico', 'Valor', 'Saldo'], [])!;
      expect([m.data, m.descricao, m.valor], [0, 1, 2]);
      final nu = adivinharColunas(['date', 'title', 'amount'], [])!;
      expect([nu.data, nu.descricao, nu.valor], [0, 1, 2]);
    });

    test('banco com débito e crédito separados', () {
      final linhas = lerCsv('Data;Descrição;Débito;Crédito\n03/12/2026;Mercado;312,40;\n10/12/2026;Pix;;200,00\n');
      final m = adivinharColunas(linhas.first, linhas.skip(1).toList())!;
      expect(m.valor, isNull);
      final l = aplicarMapa(linhas.skip(1).toList(), m);
      expect([l[0].valor, l[1].valor], [-31240, 20000]);
    });

    test('sem cabeçalho de nomes: acha pelo conteúdo', () {
      final linhas = lerCsv('03/12/2026;Mercado;-312,40\n04/12/2026;Uber;-23,50\n05/12/2026;Farmácia;-10,00\n');
      final m = adivinharColunas(['', '', ''], linhas)!;
      expect([m.data, m.descricao, m.valor], [0, 1, 2]);
    });

    test('saída positiva (fatura de cartão) vira negativa', () {
      final linhas = [['2026-12-03', 'Ifood', '64.90'], ['2026-12-04', 'Uber', '23.50'], ['xx', 'inválida', '1']];
      final l = aplicarMapa(linhas, const MapaCsv(data: 0, descricao: 1, valor: 2, saidaPositiva: true));
      expect(l.length, 2, reason: 'linha sem data é pulada');
      expect(l.map((x) => x.valor), [-6490, -2350]);
    });

    test('cabeçalho "Data Lançamento" não vira descrição', () {
      final m = adivinharColunas(['Data Lançamento', 'Descrição', 'Valor', 'Saldo'], [])!;
      expect([m.data, m.descricao, m.valor], [0, 1, 2]);
      final so = adivinharColunas(['Data', 'Lançamento', 'Valor'], [])!;
      expect([so.data, so.descricao], [0, 1]);
    });

    test('detecta sinal invertido', () {
      LinhaExtrato e(int v) => LinhaExtrato(data: DateTime(2026, 12, 1), descricao: 'x', valor: v);
      expect(sinalPareceInvertido([e(100), e(200), e(300), e(-50)]), isTrue);
      expect(sinalPareceInvertido([e(-100), e(-200), e(300), e(-50)]), isFalse);
      expect(sinalPareceInvertido([e(100)]), isFalse);
    });
  });

  group('revisão', () {
    test('chave do estabelecimento ignora números, símbolos e acento', () {
      expect(chaveEstabelecimento('IFOOD *RESTAURANTE 4412'), 'IFOOD RESTAURANTE');
      expect(chaveEstabelecimento('Ifood Restaurante'), 'IFOOD RESTAURANTE');
      expect(chaveEstabelecimento('ATACADAO 112'), 'ATACADAO');
      expect(chaveEstabelecimento('Padaria Doce Vida Ltda Centro'), 'PADARIA DOCE VIDA');
      expect(chaveEstabelecimento('COMPRA NO DEBITO FARMÁCIA SÃO JOÃO'), 'FARMACIA SAO JOAO');
      expect(chaveEstabelecimento('123 456'), '');
    });

    test('pagamento de fatura é reconhecido', () {
      expect(pareceFaturaPaga('PAGAMENTO DE FATURA'), isTrue);
      expect(pareceFaturaPaga('Pagamento recebido'), isTrue);
      expect(pareceFaturaPaga('PGTO FATURA CARTAO'), isTrue);
      expect(pareceFaturaPaga('SUPERMERCADO'), isFalse);
    });

    LinhaExtrato ext(String desc, int valor, DateTime data, {String? codigo}) =>
        LinhaExtrato(data: data, descricao: desc, valor: valor, codigo: codigo);

    test('repetido: mesmo valor, conta e direção, data até 2 dias; cada lançamento cobre uma linha só', () {
      final linhas = [
        ext('NETFLIX', -5590, DateTime(2026, 12, 8)),
        ext('ATACADAO', -14530, DateTime(2026, 12, 9)),
        ext('ATACADAO', -14530, DateTime(2026, 12, 9)),
        ext('FEIRA', -3000, DateTime(2026, 12, 9)),
      ];
      final existentes = [
        lanc('a', 5590, DateTime(2026, 12, 9)),
        lanc('b', 14530, DateTime(2026, 12, 7)),
        lanc('c', 3000, DateTime(2026, 12, 14)), // longe demais
        lanc('d', 3000, DateTime(2026, 12, 9), conta: 'outra'), // outra conta
      ];
      final r = montarRevisao(linhas,
          contaId: 'c1', existentes: existentes, codigosJaImportados: {}, categoriaLembrada: (_) => null);
      expect(r.map((i) => i.repetidoDe != null), [true, true, false, false]);
      expect(r.map((i) => i.marcado), [false, false, true, true]);
    });

    test('transferência já lançada cobre a saída da origem e a entrada do destino', () {
      final transf = Transacao(
        id: 't', familiaId: 'f', contaId: 'c1', categoriaId: null, autorId: null, paraQuemId: null,
        tipo: TipoTransacao.transferencia, valor: 50000, data: DateTime(2026, 12, 9), descricao: null,
        daFamilia: false, versao: 1, contaDestinoId: 'c2',
      );
      final saida = montarRevisao([ext('TED', -50000, DateTime(2026, 12, 9))],
          contaId: 'c1', existentes: [transf], codigosJaImportados: {}, categoriaLembrada: (_) => null);
      final entrada = montarRevisao([ext('TED', 50000, DateTime(2026, 12, 9))],
          contaId: 'c2', existentes: [transf], codigosJaImportados: {}, categoriaLembrada: (_) => null);
      final errada = montarRevisao([ext('TED', 50000, DateTime(2026, 12, 9))],
          contaId: 'c1', existentes: [transf], codigosJaImportados: {}, categoriaLembrada: (_) => null);
      expect(saida.single.repetidoDe, isNotNull);
      expect(entrada.single.repetidoDe, isNotNull);
      expect(errada.single.repetidoDe, isNull);
    });

    test('um gasto no app não cobre uma entrada do mesmo valor', () {
      final r = montarRevisao([ext('PIX', 5000, DateTime(2026, 12, 9))],
          contaId: 'c1',
          existentes: [lanc('a', 5000, DateTime(2026, 12, 9))],
          codigosJaImportados: {},
          categoriaLembrada: (_) => null);
      expect(r.single.repetidoDe, isNull);
    });

    test('código do banco já importado vem desmarcado', () {
      final r = montarRevisao([ext('X', -100, DateTime(2026, 12, 1), codigo: 'abc')],
          contaId: 'c1', existentes: [], codigosJaImportados: {'abc'}, categoriaLembrada: (_) => null);
      expect(r.single.marcado, isFalse);
      expect(r.single.repetidoDe, 'já importado antes');
    });

    test('categoria lembrada entra e pagamento de fatura fica de fora', () {
      final r = montarRevisao([
        ext('IFOOD *RESTAURANTE 99', -6490, DateTime(2026, 12, 4)),
        ext('Pagamento recebido', 128430, DateTime(2026, 12, 5)),
        ext('LOJA NOVA', -1000, DateTime(2026, 12, 6)),
      ],
          contaId: 'c1',
          existentes: [],
          codigosJaImportados: {},
          categoriaLembrada: (k) => k == 'IFOOD RESTAURANTE' ? 'cat-rest' : null);
      expect(r[0].categoriaId, 'cat-rest');
      expect(r[0].lembrada, isTrue);
      expect(r[0].marcado, isTrue);
      expect(r[1].pareceFatura, isTrue);
      expect(r[1].marcado, isFalse);
      expect(r[2].semCategoria, isTrue);
    });
  });

  group('exportar', () {
    test('valor com vírgula e sinal', () {
      expect(valorParaCsv(-8720), '-87,20');
      expect(valorParaCsv(920000), '9200,00');
      expect(valorParaCsv(5), '0,05');
    });

    test('células: aspas, ponto e vírgula e proteção contra fórmula', () {
      expect(celulaCsv('Mercado'), 'Mercado');
      expect(celulaCsv('a; b'), '"a; b"');
      expect(celulaCsv('diz "oi"'), '"diz ""oi"""');
      expect(celulaCsv('=SOMA(A1)'), "'=SOMA(A1)");
      expect(celulaCsv('linha\nnova'), 'linha nova');
    });

    test('planilha com marca UTF-8, cabeçalho e uma linha por lançamento', () {
      final csv = csvDeLancamentos(
        [
          lanc('a', 8720, DateTime(2026, 12, 10), desc: 'Drogaria; São João'),
          lanc('b', 920000, DateTime(2026, 12, 5), tipo: TipoTransacao.receita),
        ],
        categoria: (id) => 'Saúde',
        conta: (id) => 'Nubank',
        pessoa: (id) => 'Casa',
      );
      expect(csv.startsWith('﻿data;tipo;valor;categoria;descricao;conta;para_quem;parcela;fatura\r\n'), isTrue);
      final linhas = csv.split('\r\n');
      expect(linhas[1], '2026-12-10;despesa;-87,20;;"Drogaria; São João";Nubank;Casa;;');
      expect(linhas[2], '2026-12-05;receita;9200,00;;;Nubank;;;');
      expect(linhas.length, 4, reason: 'cabeçalho, duas linhas e o fim');
    });
  });
}
