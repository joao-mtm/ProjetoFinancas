/// Planilha CSV dos lançamentos, no formato que o Excel e o Google Planilhas brasileiros abrem direto:
/// separador ponto e vírgula, vírgula nos decimais e acentos certos (UTF-8 com marca no começo).
library;

import '../data/modelos.dart';
import 'mes.dart';

const _cabecalho = ['data', 'tipo', 'valor', 'categoria', 'descricao', 'conta', 'para_quem', 'parcela', 'fatura'];

/// "12,34" ou "-12,34", sem separador de milhar (o Excel entende como número).
String valorParaCsv(int centavos) {
  final negativo = centavos < 0;
  final c = centavos.abs();
  final texto = '${c ~/ 100},${(c % 100).toString().padLeft(2, '0')}';
  return negativo ? '-$texto' : texto;
}

/// Texto de célula: aspas quando precisa e uma aspa simples na frente de "=", "+", "-" e "@"
/// (o Excel trataria como fórmula).
String celulaCsv(String texto) {
  var t = texto.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  if (t.isNotEmpty && '=+-@'.contains(t[0])) t = "'$t";
  if (t.contains(';') || t.contains('"')) t = '"${t.replaceAll('"', '""')}"';
  return t;
}

/// [lancamentos] já na ordem desejada. Os três rótulos recebem o id e devolvem o nome.
String csvDeLancamentos(
  Iterable<Transacao> lancamentos, {
  required String Function(String? id) categoria,
  required String Function(String id) conta,
  required String Function(String? id) pessoa,
}) {
  final linhas = <String>[_cabecalho.join(';')];
  for (final t in lancamentos) {
    final valor = switch (t.tipo) {
      TipoTransacao.despesa => -t.valor,
      _ => t.valor,
    };
    final nomeConta = t.tipo == TipoTransacao.transferencia
        ? '${conta(t.contaId)} > ${conta(t.contaDestinoId ?? '')}'
        : conta(t.contaId);
    linhas.add([
      dataIso(t.data),
      t.tipo.name,
      valorParaCsv(valor),
      t.categoriaId == null ? '' : celulaCsv(categoria(t.categoriaId)),
      celulaCsv(t.descricao ?? ''),
      celulaCsv(nomeConta),
      t.tipo == TipoTransacao.despesa ? celulaCsv(pessoa(t.paraQuemId)) : '',
      t.rotuloParcela ?? '',
      t.fatura == null ? '' : dataIso(t.fatura!.inicio).substring(0, 7),
    ].join(';'));
  }
  // ﻿: o Excel só reconhece UTF-8 com essa marca no começo
  return '﻿${linhas.join('\r\n')}\r\n';
}
