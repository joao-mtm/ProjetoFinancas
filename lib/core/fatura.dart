/// Fatura do cartão de crédito.
///
/// A fatura tem o nome do mês em que vence, como nos bancos: com fechamento no
/// dia 28 e vencimento no dia 5, compras de 29/nov a 28/dez são a "fatura de
/// janeiro". O orçamento do mês continua contando pela data da compra.
library;

import '../data/modelos.dart';
import 'mes.dart';

int _diaNoMes(int ano, int mes, int dia) {
  final ultimo = DateTime(ano, mes + 1, 0).day;
  return dia > ultimo ? ultimo : dia;
}

DateTime _semHora(DateTime d) => DateTime(d.year, d.month, d.day);

/// Fatura de uma compra feita em [data]. Mesma conta que o banco faz em
/// `fatura_da_compra`: fecha no dia [fechamento] (ou no último dia dos meses
/// curtos); comprou depois do fechamento, vai para o ciclo seguinte. Vence no
/// mesmo mês do fechamento se o vencimento vier depois dele, senão no seguinte.
Mes faturaDaCompra(DateTime data, int fechamento, int vencimento) {
  final fechaNoMes = _diaNoMes(data.year, data.month, fechamento);
  final mesQueFecha = data.day <= fechaNoMes ? Mes.de(data) : Mes.de(data).seguinte;
  return vencimento > fechamento ? mesQueFecha : mesQueFecha.seguinte;
}

/// Dia em que a [fatura] fecha (depois dele, compras vão para a próxima).
DateTime fechamentoDa(Mes fatura, int fechamento, int vencimento) {
  final mes = vencimento > fechamento ? fatura : fatura.anterior;
  return DateTime(mes.ano, mes.mes, _diaNoMes(mes.ano, mes.mes, fechamento));
}

/// Dia em que a [fatura] vence.
DateTime vencimentoDa(Mes fatura, int vencimento) =>
    DateTime(fatura.ano, fatura.mes, _diaNoMes(fatura.ano, fatura.mes, vencimento));

/// "janeiro", ou "janeiro de 2028" quando está longe de hoje.
String rotuloFatura(Mes fatura, {DateTime? hoje}) {
  final h = Mes.de(hoje ?? DateTime.now());
  final distancia = (fatura.ano - h.ano) * 12 + fatura.mes - h.mes;
  return distancia.abs() <= 6 ? fatura.nome : '${fatura.nome} de ${fatura.ano}';
}

/// "05/01"
String diaMes(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

enum SituacaoFatura { aberta, fechada, vencida, paga }

class Fatura {
  final String contaId;
  final Mes mes;
  final DateTime fecha;
  final DateTime vence;

  /// Compras e estornos que entram nesta fatura (ajuste de saldo não entra)
  final List<Transacao> compras;

  /// Quanto dos pagamentos do cartão foi abatido nesta fatura
  final int pago;

  /// Pagamentos que abateram esta fatura (inteiros ou em parte)
  final List<Transacao> pagamentos;

  const Fatura({
    required this.contaId,
    required this.mes,
    required this.fecha,
    required this.vence,
    this.compras = const [],
    this.pago = 0,
    this.pagamentos = const [],
  });

  /// Quanto a fatura soma: compras menos estornos.
  int get total => compras.fold(0, (s, t) => s - t.efeitoNa(contaId));

  /// Quanto ainda falta pagar (nunca negativo).
  int get falta => total - pago > 0 ? total - pago : 0;

  SituacaoFatura situacao(DateTime hoje) {
    final h = _semHora(hoje);
    if (!h.isAfter(fecha)) return SituacaoFatura.aberta;
    if (falta == 0) return SituacaoFatura.paga;
    if (h.isAfter(vence)) return SituacaoFatura.vencida;
    return SituacaoFatura.fechada;
  }

  /// Dias até o vencimento (0 = vence hoje, negativo = já venceu).
  int diasParaVencer(DateTime hoje) => (vence.difference(_semHora(hoje)).inHours / 24).round();

  /// Fechada e vencendo em até 5 dias, ou já vencida sem pagar.
  bool urgente(DateTime hoje) {
    final s = situacao(hoje);
    return s == SituacaoFatura.vencida || (s == SituacaoFatura.fechada && diasParaVencer(hoje) <= 5);
  }

  /// Último dia de pagamento que abateu esta fatura (para "paga em 10/12").
  DateTime? get pagaEm => pagamentos.isEmpty
      ? null
      : pagamentos.map((t) => t.data).reduce((a, b) => a.isAfter(b) ? a : b);
}

/// Transferência que entra no cartão: pagamento de fatura.
bool ehPagamentoDoCartao(Transacao t, Conta cartao) =>
    t.tipo == TipoTransacao.transferencia && t.contaDestinoId == cartao.id;

/// Em qual fatura do [cartao] a compra entra. null = não é compra deste cartão
/// (outra conta, pagamento ou ajuste de saldo).
/// O banco grava a fatura; lançamentos que ainda estão só no celular são calculados
/// aqui, igual ao banco: a parcela N vai para a fatura da parcela 1 mais N-1 meses.
/// [primeiraParcela] dá a fatura da parcela 1 de cada grupo, quando se sabe.
Mes? faturaDaCompraNoCartao(Transacao t, Conta cartao, {Map<String, Mes> primeiraParcela = const {}}) {
  if (!cartao.temFatura || t.contaId != cartao.id) return null;
  if (t.tipo == TipoTransacao.ajuste || ehPagamentoDoCartao(t, cartao)) return null;
  if (t.fatura != null) return t.fatura;
  final p1 = t.parcelaGrupo == null ? null : primeiraParcela[t.parcelaGrupo];
  if (p1 != null && (t.parcelaNum ?? 1) > 1) return p1.mais(t.parcelaNum! - 1);
  return faturaDaCompra(t.data, cartao.diaFechamento!, cartao.diaVencimento!);
}

/// Uma fatura vazia, para meses sem lançamento.
Fatura faturaVazia(Conta cartao, Mes mes) => Fatura(
      contaId: cartao.id,
      mes: mes,
      fecha: fechamentoDa(mes, cartao.diaFechamento!, cartao.diaVencimento!),
      vence: vencimentoDa(mes, cartao.diaVencimento!),
    );

/// Faturas do [cartao] montadas a partir dos [lancamentos], da mais antiga para a mais nova.
/// Inclui sempre a fatura aberta de [hoje], mesmo vazia.
///
/// Os pagamentos são abatidos da fatura mais antiga para a mais nova, como o banco faz:
/// pagar a mais vira crédito para as próximas, e um estorno maior que a fatura também.
List<Fatura> faturasDoCartao(Conta cartao, Iterable<Transacao> lancamentos, DateTime hoje) {
  if (!cartao.temFatura) return [];
  final lista = lancamentos.toList();

  // Fatura da parcela 1 de cada compra parcelada
  final primeira = <String, Mes>{};
  for (final t in lista) {
    if (t.contaId == cartao.id && t.parcelaGrupo != null && t.parcelaNum == 1) {
      primeira[t.parcelaGrupo!] = faturaDaCompraNoCartao(t, cartao)!;
    }
  }

  final compras = <Mes, List<Transacao>>{};
  final pagamentos = <Transacao>[];
  for (final t in lista) {
    if (ehPagamentoDoCartao(t, cartao)) {
      pagamentos.add(t);
      continue;
    }
    final mes = faturaDaCompraNoCartao(t, cartao, primeiraParcela: primeira);
    if (mes != null) compras.putIfAbsent(mes, () => []).add(t);
  }

  final atual = faturaDaCompra(hoje, cartao.diaFechamento!, cartao.diaVencimento!);
  final meses = {...compras.keys, atual}.toList()..sort();
  final semPagar = [
    for (final m in meses)
      Fatura(
        contaId: cartao.id,
        mes: m,
        fecha: fechamentoDa(m, cartao.diaFechamento!, cartao.diaVencimento!),
        vence: vencimentoDa(m, cartao.diaVencimento!),
        compras: (compras[m] ?? [])..sort((a, b) => b.data.compareTo(a.data)),
      ),
  ];

  // Abate: crédito de estornos e pagamentos, por ordem de data, da fatura mais antiga para a mais nova
  pagamentos.sort((a, b) => a.data != b.data ? a.data.compareTo(b.data) : a.id.compareTo(b.id));
  var credito = semPagar.fold(0, (s, f) => s + (f.total < 0 ? -f.total : 0));
  var p = 0;
  var restoDoPagamento = pagamentos.isEmpty ? 0 : pagamentos.first.valor;
  return [
    for (final f in semPagar)
      () {
        var devido = f.total > 0 ? f.total : 0;
        final usouCredito = devido < credito ? devido : credito;
        credito -= usouCredito;
        devido -= usouCredito;
        var pago = usouCredito;
        final usados = <Transacao>[];
        while (devido > 0 && p < pagamentos.length) {
          final abate = devido < restoDoPagamento ? devido : restoDoPagamento;
          pago += abate;
          devido -= abate;
          restoDoPagamento -= abate;
          if (abate > 0) usados.add(pagamentos[p]);
          if (restoDoPagamento == 0) {
            p++;
            restoDoPagamento = p < pagamentos.length ? pagamentos[p].valor : 0;
          }
        }
        return Fatura(
          contaId: f.contaId,
          mes: f.mes,
          fecha: f.fecha,
          vence: f.vence,
          compras: f.compras,
          pago: pago,
          pagamentos: usados,
        );
      }(),
  ];
}

/// A fatura que importa agora: a mais antiga já fechada e sem pagar; se não houver, a aberta.
Fatura? faturaEmDestaque(List<Fatura> faturas, DateTime hoje) {
  for (final f in faturas) {
    final s = f.situacao(hoje);
    if (s == SituacaoFatura.fechada || s == SituacaoFatura.vencida) return f;
  }
  for (final f in faturas) {
    if (f.situacao(hoje) == SituacaoFatura.aberta) return f;
  }
  return null;
}

/// Limite que sobra: o limite menos tudo o que ainda deve no cartão (inclusive parcelas futuras).
/// [saldo] é o saldo da conta do cartão, negativo quando há dívida.
int limiteLivre(int limite, int saldo) => limite - (saldo < 0 ? -saldo : 0);

/// Quanto do limite está usado.
int limiteUsado(int saldo) => saldo < 0 ? -saldo : 0;
