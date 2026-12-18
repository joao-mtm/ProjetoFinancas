/// Leitura de extratos do banco (OFX e CSV). Sem tela e sem rede: só texto entrando e linhas saindo.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Um lançamento lido do arquivo. [valor] em centavos: negativo é saída.
class LinhaExtrato {
  final DateTime data;
  final String descricao;
  final int valor;

  /// Código único do banco (FITID do OFX). Importar o mesmo arquivo de novo não repete.
  final String? codigo;

  const LinhaExtrato({required this.data, required this.descricao, required this.valor, this.codigo});

  LinhaExtrato invertida() => LinhaExtrato(data: data, descricao: descricao, valor: -valor, codigo: codigo);
}

/// Texto do arquivo: UTF-8, ou Latin-1 quando o banco exporta no padrão antigo do Windows.
String decodificarArquivo(Uint8List bytes) {
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) b = b.sublist(3);
  try {
    return utf8.decode(b);
  } on FormatException {
    return latin1.decode(b);
  }
}

// ---------------------------------------------------------------------------
// Números e datas
// ---------------------------------------------------------------------------

/// "1.234,56", "-1234.56", "R$ 12,00", "(45,90)" e "45,90-" viram centavos. Nulo se não for número.
int? centavosDeTexto(String bruto) {
  var t = bruto.trim().replaceAll(RegExp(r'R\$|\s| '), '');
  if (t.isEmpty) return null;
  var negativo = false;
  if (t.startsWith('(') && t.endsWith(')')) {
    negativo = true;
    t = t.substring(1, t.length - 1);
  }
  if (t.startsWith('-') || t.startsWith('−')) {
    negativo = !negativo;
    t = t.substring(1);
  } else if (t.startsWith('+')) {
    t = t.substring(1);
  }
  if (t.endsWith('-')) {
    negativo = !negativo;
    t = t.substring(0, t.length - 1);
  }
  if (t.isEmpty || !RegExp(r'^[\d.,]+$').hasMatch(t)) return null;

  final ultimaVirgula = t.lastIndexOf(',');
  final ultimoPonto = t.lastIndexOf('.');
  String inteiro, frac = '';
  if (ultimaVirgula >= 0 && ultimoPonto >= 0) {
    // Os dois aparecem: o que vem por último é o decimal
    final sep = ultimaVirgula > ultimoPonto ? ultimaVirgula : ultimoPonto;
    inteiro = t.substring(0, sep);
    frac = t.substring(sep + 1);
  } else if (ultimaVirgula >= 0 || ultimoPonto >= 0) {
    final sep = ultimaVirgula >= 0 ? ultimaVirgula : ultimoPonto;
    final depois = t.substring(sep + 1);
    final repetido = (ultimaVirgula >= 0 ? ',' : '.').allMatches(t).length > 1;
    // "1.234" tem 3 dígitos depois: milhar. "12,5", "12,50" e "12.50": decimal.
    if (!repetido && depois.length <= 2) {
      inteiro = t.substring(0, sep);
      frac = depois;
    } else if (!repetido && depois.length != 3) {
      return null;
    } else {
      inteiro = t;
    }
  } else {
    inteiro = t;
  }
  inteiro = inteiro.replaceAll(RegExp(r'[.,]'), '');
  if (inteiro.isEmpty) inteiro = '0';
  if (frac.length > 2 || !RegExp(r'^\d*$').hasMatch(frac) || !RegExp(r'^\d+$').hasMatch(inteiro)) return null;
  final centavos = int.parse(inteiro) * 100 + int.parse(frac.padRight(2, '0'));
  return negativo ? -centavos : centavos;
}

/// "03/12/2026", "03/12/26", "2026-12-03", "03-12-2026" (com hora ou sem). Nulo se não for data.
DateTime? lerDataFlexivel(String bruto) {
  final t = bruto.trim();
  var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(t);
  if (m != null) return _data(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  m = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4}|\d{2})(?!\d)').firstMatch(t);
  if (m != null) {
    var ano = int.parse(m[3]!);
    if (ano < 100) ano += 2000;
    return _data(ano, int.parse(m[2]!), int.parse(m[1]!));
  }
  m = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(t);
  if (m != null) return _data(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  return null;
}

DateTime? _data(int a, int m, int d) {
  if (a < 1990 || a > 2100 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  final r = DateTime(a, m, d);
  return r.month == m ? r : null; // 31/02 não existe
}

// ---------------------------------------------------------------------------
// OFX
// ---------------------------------------------------------------------------

String? _tag(String bloco, String nome) {
  final m = RegExp('<$nome>([^<\\r\\n]*)', caseSensitive: false).firstMatch(bloco);
  final v = m?[1]?.trim();
  return v == null || v.isEmpty ? null : v;
}

bool pareceOfx(String texto) => RegExp(r'<STMTTRN>', caseSensitive: false).hasMatch(texto);

/// Lê os lançamentos de um OFX (conta corrente ou cartão). Ignora o que não der para entender.
List<LinhaExtrato> lerOfx(String texto) {
  final blocos = RegExp(r'<STMTTRN>([\s\S]*?)(?=</STMTTRN>|<STMTTRN>|</BANKTRANLIST>|</CCSTMTTRNRS>|</STMTRS>|$)',
          caseSensitive: false)
      .allMatches(texto);
  final linhas = <LinhaExtrato>[];
  final vistos = <String, int>{};
  for (final b in blocos) {
    final bloco = b[1]!;
    final data = lerDataFlexivel(_tag(bloco, 'DTPOSTED') ?? '');
    final valor = centavosDeTexto(_tag(bloco, 'TRNAMT') ?? '');
    if (data == null || valor == null || valor == 0) continue;
    final memo = _tag(bloco, 'MEMO');
    final nome = _tag(bloco, 'NAME');
    final descricao = _limparTexto(memo ?? nome ?? 'Sem descrição');
    // Alguns bancos repetem o código em lançamentos diferentes: o segundo ganha um sufixo
    var codigo = _tag(bloco, 'FITID');
    if (codigo != null) {
      final n = (vistos[codigo] ?? 0) + 1;
      vistos[codigo] = n;
      if (n > 1) codigo = '$codigo#$n';
    }
    linhas.add(LinhaExtrato(data: data, descricao: descricao, valor: valor, codigo: codigo));
  }
  return linhas;
}

String _limparTexto(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

// ---------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------

/// Separa as linhas e colunas. Descobre sozinho se o separador é ; , ou tab.
List<List<String>> lerCsv(String texto) {
  final t = texto.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final primeira = t.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final sep = [';', '\t', ','].reduce((a, b) => _contar(primeira, a) >= _contar(primeira, b) ? a : b);
  final linhas = <List<String>>[];
  var campo = StringBuffer();
  var linha = <String>[];
  var aspas = false;
  for (var i = 0; i < t.length; i++) {
    final c = t[i];
    if (aspas) {
      if (c == '"') {
        if (i + 1 < t.length && t[i + 1] == '"') {
          campo.write('"');
          i++;
        } else {
          aspas = false;
        }
      } else {
        campo.write(c);
      }
    } else if (c == '"') {
      aspas = true;
    } else if (c == sep) {
      linha.add(campo.toString().trim());
      campo = StringBuffer();
    } else if (c == '\n') {
      linha.add(campo.toString().trim());
      campo = StringBuffer();
      if (linha.any((x) => x.isNotEmpty)) linhas.add(linha);
      linha = <String>[];
    } else {
      campo.write(c);
    }
  }
  linha.add(campo.toString().trim());
  if (linha.any((x) => x.isNotEmpty)) linhas.add(linha);
  return linhas;
}

int _contar(String s, String c) => c.allMatches(s).length;

/// O que cada coluna do CSV é. Índices começam em 0.
class MapaCsv {
  final int data;
  final int descricao;

  /// Coluna de valor com sinal. Nula quando o banco separa débito e crédito.
  final int? valor;
  final int? debito;
  final int? credito;

  /// O valor positivo é saída (comum em fatura de cartão).
  final bool saidaPositiva;

  const MapaCsv({
    required this.data,
    required this.descricao,
    this.valor,
    this.debito,
    this.credito,
    this.saidaPositiva = false,
  });

  MapaCsv copiar({int? data, int? descricao, int? valor, int? debito, int? credito, bool? saidaPositiva, bool semValor = false, bool semDebitoCredito = false}) =>
      MapaCsv(
        data: data ?? this.data,
        descricao: descricao ?? this.descricao,
        valor: semValor ? null : (valor ?? this.valor),
        debito: semDebitoCredito ? null : (debito ?? this.debito),
        credito: semDebitoCredito ? null : (credito ?? this.credito),
        saidaPositiva: saidaPositiva ?? this.saidaPositiva,
      );
}

String _sem(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[áàâã]'), 'a')
    .replaceAll(RegExp('[éê]'), 'e')
    .replaceAll('í', 'i')
    .replaceAll(RegExp('[óôõ]'), 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c');

/// Tenta descobrir as colunas pelo nome do cabeçalho e, se faltar, pelo conteúdo das linhas.
/// Nulo se não achar data, descrição e valor.
MapaCsv? adivinharColunas(List<String> cabecalho, List<List<String>> amostra) {
  int? acha(bool Function(String) f) {
    final i = cabecalho.indexWhere((c) => f(_sem(c)));
    return i < 0 ? null : i;
  }

  var data = acha((c) => c.contains('data') || c == 'date' || c.contains('dt.'));
  var descricao = acha((c) =>
      c.contains('descri') || c.contains('histor') || c.contains('estabelec') || c == 'title' || c == 'name' || c.contains('memo') || c.contains('detalhe'));
  // "Lançamento" só serve se não for a coluna da data ("Data Lançamento")
  descricao ??= acha((c) => c.contains('lancamento') && !c.contains('data'));
  var valor = acha((c) => c.contains('valor') || c == 'amount' || c.contains('quantia'));
  final debito = acha((c) => c.contains('debito') || c == 'saida' || c == 'saidas');
  final credito = acha((c) => c.contains('credito') || c == 'entrada' || c == 'entradas');

  // Pelo conteúdo: coluna cujas células quase todas são datas, e a que tem números
  if (data == null && amostra.isNotEmpty) {
    for (var i = 0; i < amostra.first.length; i++) {
      final cel = amostra.map((l) => i < l.length ? l[i] : '').toList();
      if (cel.where((x) => lerDataFlexivel(x) != null).length >= cel.length * .8) {
        data = i;
        break;
      }
    }
  }
  if (valor == null && debito == null && amostra.isNotEmpty) {
    for (var i = cabecalho.length - 1; i >= 0; i--) {
      if (i == data) continue;
      final cel = amostra.map((l) => i < l.length ? l[i] : '').toList();
      if (cel.where((x) => centavosDeTexto(x) != null).length >= cel.length * .8) {
        valor = i;
        break;
      }
    }
  }
  if (descricao == null && amostra.isNotEmpty) {
    for (var i = 0; i < cabecalho.length; i++) {
      if (i == data || i == valor || i == debito || i == credito) continue;
      descricao = i;
      break;
    }
  }
  if (data == null || descricao == null || (valor == null && debito == null && credito == null)) return null;
  return MapaCsv(
    data: data,
    descricao: descricao,
    valor: valor,
    debito: valor == null ? debito : null,
    credito: valor == null ? credito : null,
  );
}

/// Aplica o mapa às linhas de dados (sem o cabeçalho). Linhas que não dão para ler são puladas.
List<LinhaExtrato> aplicarMapa(List<List<String>> linhas, MapaCsv mapa) {
  String cel(List<String> l, int? i) => i == null || i >= l.length ? '' : l[i];
  final lista = <LinhaExtrato>[];
  for (final l in linhas) {
    final data = lerDataFlexivel(cel(l, mapa.data));
    if (data == null) continue;
    int? valor;
    if (mapa.valor != null) {
      valor = centavosDeTexto(cel(l, mapa.valor));
      if (valor != null && mapa.saidaPositiva) valor = -valor;
    } else {
      final d = centavosDeTexto(cel(l, mapa.debito));
      final c = centavosDeTexto(cel(l, mapa.credito));
      if (d != null && d != 0) {
        valor = -d.abs();
      } else if (c != null && c != 0) {
        valor = c.abs();
      }
    }
    if (valor == null || valor == 0) continue;
    final desc = _limparTexto(cel(l, mapa.descricao));
    lista.add(LinhaExtrato(data: data, descricao: desc.isEmpty ? 'Sem descrição' : desc, valor: valor));
  }
  return lista;
}

/// Em cartão, a maioria dos arquivos traz a compra como valor positivo.
/// Devolve true se o arquivo parece ter o sinal ao contrário do esperado para o tipo de conta.
bool sinalPareceInvertido(List<LinhaExtrato> linhas) {
  if (linhas.length < 3) return false;
  final negativas = linhas.where((l) => l.valor < 0).length;
  final fracao = negativas / linhas.length;
  // Com "saída é negativa", extrato de conta e fatura de cartão têm mais saídas que entradas
  return fracao <= .25;
}
