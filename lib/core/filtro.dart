/// Filtro "Eu / Família" e padrões do lançamento rápido.
library;

import '../data/modelos.dart';

enum Visao { eu, familia }

/// A conta conta como "da família"? (compartilhada, ou de adulto visível a todos)
bool contaDaFamilia(Conta c, Map<String, Membro> membros) {
  if (c.donoId == null) return true;
  final dono = membros[c.donoId];
  return c.visivelPara == Visibilidade.familia && dono?.papel != Papel.dependente;
}

bool contaMinha(Conta c, String meuMembroId) => c.donoId == meuMembroId;

/// Lançamento aparece na visão escolhida?
/// Conta ausente do mapa = conta que não posso ver; o lançamento só chegou
/// até aqui porque está marcado como da família.
bool naVisao(
  Transacao t,
  Visao visao, {
  required Map<String, Conta> contas,
  required Map<String, Membro> membros,
  required String meuMembroId,
}) {
  final conta = contas[t.contaId];
  final destino = t.contaDestinoId == null ? null : contas[t.contaDestinoId];
  switch (visao) {
    case Visao.eu:
      return (conta != null && contaMinha(conta, meuMembroId)) ||
          (destino != null && contaMinha(destino, meuMembroId)) ||
          t.paraQuemId == meuMembroId;
    case Visao.familia:
      return conta == null || contaDaFamilia(conta, membros) || t.daFamilia ||
          (destino != null && contaDaFamilia(destino, membros));
  }
}

bool contaNaVisao(Conta c, Visao visao, {required Map<String, Membro> membros, required String meuMembroId}) =>
    switch (visao) {
      Visao.eu => contaMinha(c, meuMembroId),
      Visao.familia => contaDaFamilia(c, membros),
    };

/// "Para quem" padrão: conta da família = Casa (null); conta pessoal = o dono.
String? paraQuemPadrao(Conta c) => c.donoId;

/// Contas em que a pessoa pode lançar (espelha pode_lancar_conta no banco).
List<Conta> contasParaLancar(Iterable<Conta> contas, Membro eu) => contas
    .where((c) => !c.arquivada && (c.donoId == eu.id || (c.donoId == null && eu.papel != Papel.dependente)))
    .toList();

/// Só quem lançou ou um administrador edita.
bool podeEditar(Transacao t, Membro eu) => t.autorId == eu.id || eu.admin;
