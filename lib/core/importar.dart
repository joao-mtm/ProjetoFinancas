/// Revisão de um extrato antes de gravar: repetidos, pagamento de fatura e categoria lembrada.
library;

import '../data/modelos.dart';
import 'extrato.dart';

/// "IFOOD *RESTAURANTE 4412" e "Ifood Restaurante" são o mesmo estabelecimento.
/// Tira acento, números, códigos e símbolos, e fica com as três primeiras palavras.
String chaveEstabelecimento(String descricao) {
  var t = descricao.toUpperCase();
  const de = 'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ';
  const para = 'AAAAAEEEEIIIIOOOOOUUUUC';
  for (var i = 0; i < de.length; i++) {
    t = t.replaceAll(de[i], para[i]);
  }
  final palavras = t
      .replaceAll(RegExp(r'[^A-Z ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((p) => p.length >= 2)
      .where((p) => !_ruido.contains(p))
      .take(3);
  final chave = palavras.join(' ');
  return chave.length > 80 ? chave.substring(0, 80).trim() : chave;
}

const _ruido = {'COMPRA', 'DEBITO', 'CREDITO', 'CARTAO', 'PARC', 'PARCELA', 'EM', 'NO', 'NA', 'DE', 'DA', 'DO', 'BR', 'SP', 'RJ'};

/// Pagamento da fatura do próprio cartão: entra como pagamento, não como gasto nem entrada.
bool pareceFaturaPaga(String descricao) => RegExp(
      r'PAGAMENTO\s+(DE\s+)?FATURA|PGTO\s+(DE\s+)?FATURA|PAGTO\s+(DE\s+)?FATURA|PAGAMENTO\s+RECEBIDO|PAGAMENTO\s+EFETUADO|FATURA\s+PAGA',
      caseSensitive: false,
    ).hasMatch(descricao.replaceAll(RegExp(r'\s+'), ' '));

/// Uma linha na tela de revisão.
class ItemRevisao {
  final LinhaExtrato linha;
  final String? categoriaId;

  /// A categoria veio da memória do app (e não de uma escolha de agora).
  final bool lembrada;
  final bool marcado;

  /// Descrição do lançamento que parece ser o mesmo (já existe no app).
  final String? repetidoDe;
  final bool pareceFatura;

  const ItemRevisao({
    required this.linha,
    this.categoriaId,
    this.lembrada = false,
    this.marcado = true,
    this.repetidoDe,
    this.pareceFatura = false,
  });

  ItemRevisao copiar({String? categoriaId, bool? lembrada, bool? marcado}) => ItemRevisao(
        linha: linha,
        categoriaId: categoriaId ?? this.categoriaId,
        lembrada: lembrada ?? this.lembrada,
        marcado: marcado ?? this.marcado,
        repetidoDe: repetidoDe,
        pareceFatura: pareceFatura,
      );

  bool get entrada => linha.valor > 0;

  /// Falta categoria (entradas e saídas precisam de uma para entrar).
  bool get semCategoria => categoriaId == null;
}

/// Monta a lista da revisão.
/// - [existentes]: lançamentos que já estão no app nessa conta (um intervalo em volta das datas do arquivo).
/// - [codigosJaImportados]: códigos do banco (FITID) que já entraram nessa conta.
/// - [categoriaLembrada]: categoria guardada para a chave do estabelecimento, se houver.
List<ItemRevisao> montarRevisao(
  List<LinhaExtrato> linhas, {
  required String contaId,
  required List<Transacao> existentes,
  required Set<String> codigosJaImportados,
  required String? Function(String chave) categoriaLembrada,
}) {
  final usados = <String>{};
  return [
    for (final l in linhas)
      () {
        final repetidaPorCodigo = l.codigo != null && codigosJaImportados.contains(l.codigo);
        final igual = repetidaPorCodigo ? null : _procurarIgual(l, contaId, existentes, usados);
        if (igual != null) usados.add(igual.id);
        final fatura = pareceFaturaPaga(l.descricao);
        final repetido = repetidaPorCodigo
            ? 'já importado antes'
            : igual == null
                ? null
                : 'já lançado em ${igual.data.day}/${igual.data.month}';
        final cat = fatura ? null : categoriaLembrada(chaveEstabelecimento(l.descricao));
        return ItemRevisao(
          linha: l,
          categoriaId: cat,
          lembrada: cat != null,
          marcado: repetido == null && !fatura,
          repetidoDe: repetido,
          pareceFatura: fatura,
        );
      }(),
  ];
}

/// Mesmo valor, mesma conta, mesma direção e data a até 2 dias de diferença. Cada lançamento
/// existente "cobre" uma linha só (duas compras iguais no mesmo dia não somem juntas).
Transacao? _procurarIgual(LinhaExtrato l, String contaId, List<Transacao> existentes, Set<String> usados) {
  final saida = l.valor < 0;
  final tipo = saida ? TipoTransacao.despesa : TipoTransacao.receita;
  for (final t in existentes) {
    if (usados.contains(t.id)) continue;
    if (t.tipo == TipoTransacao.transferencia) {
      // Transferência já lançada: sai desta conta (saída) ou entra nela (entrada)
      final bate = saida ? t.contaId == contaId : t.contaDestinoId == contaId;
      if (!bate || t.valor != l.valor.abs() || t.data.difference(l.data).inDays.abs() > 2) continue;
      return t;
    }
    if (t.contaId != contaId || t.tipo != tipo) continue;
    if (t.valor != l.valor.abs()) continue;
    if (t.data.difference(l.data).inDays.abs() <= 2) return t;
  }
  return null;
}
