/// Estado do app: quem está logado, a família escolhida e os dados do mês.
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/fila_offline.dart';
import 'core/filtro.dart';
import 'core/mes.dart';
import 'core/orcamento.dart';
import 'data/modelos.dart';
import 'data/repositorio.dart';

enum Fase { carregando, semLogin, semFamilia, pronto }

class ArmazemPreferencias implements ArmazemFila {
  static const _chave = 'fila_offline_v1';
  @override
  Future<String?> ler() async => (await SharedPreferences.getInstance()).getString(_chave);
  @override
  Future<void> gravar(String c) async => (await SharedPreferences.getInstance()).setString(_chave, c);
}

class EstadoApp extends ChangeNotifier {
  EstadoApp(this.repo, this.fila) {
    fila.addListener(notifyListeners);
  }

  final Repositorio repo;
  final FilaOffline fila;

  Fase fase = Fase.carregando;
  String? erro;

  Familia? familia;
  Membro? eu;
  List<Membro> membros = [];
  List<Conta> contas = [];
  List<Categoria> categorias = [];
  Map<String, int> saldos = {};
  List<Transacao> transacoes = [];
  List<LinhaOrcamento> orcamento = [];

  Mes mes = Mes.atual();
  Visao visao = Visao.familia;
  bool atualizando = false;

  StreamSubscription<AuthState>? _login;
  StreamSubscription<List<ConnectivityResult>>? _rede;

  Map<String, Membro> get membrosPorId => {for (final m in membros) m.id: m};
  Map<String, Conta> get contasPorId => {for (final c in contas) c.id: c};
  Map<String, Categoria> get categoriasPorId => {for (final c in categorias) c.id: c};

  Future<void> iniciar() async {
    await fila.carregar();
    _login = repo.mudancasDeLogin.listen((e) {
      if (e.event == AuthChangeEvent.signedIn || e.event == AuthChangeEvent.signedOut) {
        _aposLogin();
      }
    });
    _rede = Connectivity().onConnectivityChanged.listen((r) {
      if (!r.contains(ConnectivityResult.none)) sincronizar();
    });
    await _aposLogin();
  }

  @override
  void dispose() {
    _login?.cancel();
    _rede?.cancel();
    super.dispose();
  }

  Future<void> _aposLogin() async {
    if (repo.usuario == null) {
      _limpar();
      fase = Fase.semLogin;
      notifyListeners();
      return;
    }
    fase = Fase.carregando;
    notifyListeners();
    try {
      final participacoes = await repo.minhasParticipacoes();
      if (participacoes.isEmpty) {
        fase = Fase.semFamilia;
        notifyListeners();
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final escolhida = prefs.getString('familia_escolhida');
      eu = participacoes.firstWhere((m) => m.familiaId == escolhida, orElse: () => participacoes.first);
      visao = eu!.papel == Papel.dependente ? Visao.eu : Visao.familia;
      await recarregar();
      fase = Fase.pronto;
      erro = null;
      unawaited(sincronizar());
    } on ErroApp catch (e) {
      erro = e.mensagem;
      // Sem internet ao abrir: mostra o que der e deixa lançar na fila
      fase = eu == null ? Fase.carregando : Fase.pronto;
    }
    notifyListeners();
  }

  void _limpar() {
    familia = null;
    eu = null;
    membros = [];
    contas = [];
    categorias = [];
    saldos = {};
    transacoes = [];
    orcamento = [];
  }

  /// Busca tudo da família e do mês escolhido.
  Future<void> recarregar() async {
    final f = eu!.familiaId;
    atualizando = true;
    notifyListeners();
    try {
      final r = await Future.wait([
        repo.familia(f),
        repo.membros(f),
        repo.contas(f),
        repo.categorias(f),
        repo.saldos(),
        repo.transacoesDoMes(f, mes),
        repo.resumoOrcamento(f, mes),
      ]);
      familia = r[0] as Familia;
      membros = r[1] as List<Membro>;
      eu = membros.firstWhere((m) => m.usuarioId == repo.usuario!.id);
      contas = r[2] as List<Conta>;
      categorias = r[3] as List<Categoria>;
      saldos = r[4] as Map<String, int>;
      transacoes = r[5] as List<Transacao>;
      orcamento = r[6] as List<LinhaOrcamento>;
      erro = null;
    } on ErroApp catch (e) {
      erro = e.mensagem;
    } finally {
      atualizando = false;
      notifyListeners();
    }
  }

  Future<void> mudarMes(Mes m) async {
    mes = m;
    notifyListeners();
    await recarregar();
  }

  void mudarVisao(Visao v) {
    visao = v;
    notifyListeners();
  }

  // ---- Leituras prontas para as telas ------------------------------------

  /// Lançamentos do mês (servidor + fila do celular), na visão atual.
  List<Transacao> get lancamentosVisiveis {
    final daFila = fila.pendentes
        .map((i) => Transacao.fromJson({...i.dados, 'familia_id': eu?.familiaId, 'autor_id': eu?.id}, pendente: true))
        .where((t) => mes.contem(t.data));
    final idsServidor = transacoes.map((t) => t.id).toSet();
    final todas = [...daFila.where((t) => !idsServidor.contains(t.id)), ...transacoes]
      ..sort((a, b) => b.data.compareTo(a.data));
    if (eu == null) return todas;
    return todas
        .where((t) => naVisao(t, visao, contas: contasPorId, membros: membrosPorId, meuMembroId: eu!.id))
        .toList();
  }

  int get gastoNaVisao => lancamentosVisiveis
      .where((t) => t.tipo == TipoTransacao.despesa)
      .fold(0, (s, t) => s + t.valor);

  int get receitaNaVisao => lancamentosVisiveis
      .where((t) => t.tipo == TipoTransacao.receita)
      .fold(0, (s, t) => s + t.valor);

  List<Conta> get contasNaVisao => eu == null
      ? []
      : contas
          .where((c) => !c.arquivada && contaNaVisao(c, visao, membros: membrosPorId, meuMembroId: eu!.id))
          .toList();

  /// Saldo somando o que ainda está na fila.
  int saldoDe(Conta c) {
    final pendente = fila.pendentes
        .where((i) => i.dados['conta_id'] == c.id)
        .map((i) => Transacao.fromJson({...i.dados, 'familia_id': c.familiaId}, pendente: true))
        .fold(0, (s, t) => s + t.efeito);
    return (saldos[c.id] ?? c.saldoInicial) + pendente;
  }

  int get saldoNaVisao => contasNaVisao.fold(0, (s, c) => s + saldoDe(c));

  ResumoMes get resumoMes => ResumoMes.de(orcamento);

  List<Conta> get contasParaLancarAgora => eu == null ? [] : contasParaLancar(contas, eu!);

  String nomeDe(String? membroId) => membroId == null ? 'Casa' : (membrosPorId[membroId]?.apelido ?? 'Ex-membro');

  /// "Conta da casa · Casa" para a linha da lista.
  String detalheDe(Transacao t) {
    final conta = contasPorId[t.contaId]?.nome ?? 'Conta privada';
    if (t.tipo == TipoTransacao.ajuste) return conta;
    return '$conta · ${nomeDe(t.paraQuemId)}';
  }

  // ---- Ações --------------------------------------------------------------

  Future<void> escolherFamilia(String familiaId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('familia_escolhida', familiaId);
    await _aposLogin();
  }

  /// Lança pela fila: grava no celular primeiro, depois tenta subir.
  /// Devolve true se já chegou ao servidor.
  Future<bool> lancar(Transacao t) async {
    await fila.adicionar(t.paraInserir());
    final enviados = await sincronizar();
    return enviados > 0 && !fila.pendentes.any((i) => i.id == t.id);
  }

  Future<int> sincronizar() async {
    if (fila.pendentes.isEmpty || repo.usuario == null) return 0;
    final n = await fila.enviarPendentes(repo.enviarLancamento);
    if (n > 0 && eu != null) await recarregar();
    return n;
  }

  /// Edita um lançamento da fila (ainda só no celular) sem falar com o servidor.
  Future<void> editarNaFila(Transacao t) => fila.editar(t.id, t.paraInserir());

  Future<void> sairDaConta() async {
    await repo.sair();
  }
}
