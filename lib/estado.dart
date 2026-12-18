/// Estado do app: quem está logado, a família escolhida e os dados do mês.
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/fatura.dart';
import 'core/fila_offline.dart';
import 'core/filtro.dart';
import 'core/mes.dart';
import 'core/orcamento.dart';
import 'core/previsao.dart';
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
  /// Todas, inclusive as arquivadas (para o histórico continuar com nome e ícone).
  List<Categoria> todasCategorias = [];

  /// As que aparecem para lançar e no orçamento.
  List<Categoria> get categorias => todasCategorias.where((c) => !c.arquivada).toList();
  Map<String, int> saldos = {};
  List<Transacao> transacoes = [];
  List<LinhaOrcamento> orcamento = [];
  List<Recorrente> recorrentes = [];

  /// Metas que a pessoa vê. Fica vazia se a tabela ainda não existe no banco ou sem internet.
  List<Meta> metas = [];

  /// Lançamentos com foto de comprovante (para o clipe no extrato). Vazio se a tabela não existe ainda.
  Set<String> comComprovante = {};

  /// Estabelecimento → categoria que o app aprendeu nas importações.
  List<CategoriaLembrada> lembradas = [];

  /// Lançamentos dos meses que ainda não chegaram (parcelas do cartão)
  List<Transacao> futuros = [];

  /// Compras com fatura e transferências (pagamentos de fatura), de todo o histórico
  List<Transacao> deFaturas = [];

  /// Chamado depois de cada recarga (agenda os avisos de vencimento no Android).
  void Function(EstadoApp)? aoRecarregar;

  Mes mes = Mes.atual();
  Visao visao = Visao.familia;

  /// Muda a cada recarga que deu certo (telas que buscam por conta própria sabem quando buscar de novo).
  int versao = 0;
  bool atualizando = false;

  StreamSubscription<AuthState>? _login;
  StreamSubscription<List<ConnectivityResult>>? _rede;

  Map<String, Membro> get membrosPorId => {for (final m in membros) m.id: m};
  Map<String, Conta> get contasPorId => {for (final c in contas) c.id: c};
  Map<String, Categoria> get categoriasPorId => {for (final c in todasCategorias) c.id: c};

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
    todasCategorias = [];
    saldos = {};
    transacoes = [];
    orcamento = [];
    recorrentes = [];
    metas = [];
    comComprovante = {};
    lembradas = [];
    futuros = [];
    deFaturas = [];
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
        repo.recorrentes(f),
        repo.futuros(f, Mes.atual().seguinte.inicio),
        repo.lancamentosDeFaturas(f),
        // As metas não podem derrubar o resto: se falhar, fica o que já estava na tela
        repo.metas(f).then<List<Meta>?>((m) => m).catchError((_) => null),
        repo.lancamentosComComprovante(f).then<Set<String>?>((m) => m).catchError((_) => null),
        repo.categoriasLembradas(f).then<List<CategoriaLembrada>?>((m) => m).catchError((_) => null),
      ]);
      familia = r[0] as Familia;
      membros = r[1] as List<Membro>;
      eu = membros.firstWhere((m) => m.usuarioId == repo.usuario!.id);
      contas = r[2] as List<Conta>;
      todasCategorias = r[3] as List<Categoria>;
      saldos = r[4] as Map<String, int>;
      transacoes = r[5] as List<Transacao>;
      orcamento = r[6] as List<LinhaOrcamento>;
      recorrentes = r[7] as List<Recorrente>;
      futuros = r[8] as List<Transacao>;
      deFaturas = r[9] as List<Transacao>;
      metas = (r[10] as List<Meta>?) ?? metas;
      comComprovante = (r[11] as Set<String>?) ?? comComprovante;
      lembradas = (r[12] as List<CategoriaLembrada>?) ?? lembradas;
      versao++;
      erro = null;
    } on ErroApp catch (e) {
      erro = e.mensagem;
    } finally {
      atualizando = false;
      notifyListeners();
    }
    aoRecarregar?.call(this);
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

  List<Conta> get contasNaVisao => _contasEm(visao);

  List<Conta> _contasEm(Visao v) => eu == null
      ? []
      : contas
          .where((c) => !c.arquivada && contaNaVisao(c, v, membros: membrosPorId, meuMembroId: eu!.id))
          .toList();

  /// Saldo somando o que ainda está na fila.
  int saldoDe(Conta c) {
    final pendente = fila.pendentes
        .where((i) => i.dados['conta_id'] == c.id || i.dados['conta_destino_id'] == c.id)
        .map((i) => Transacao.fromJson({...i.dados, 'familia_id': c.familiaId}, pendente: true))
        .fold(0, (s, t) => s + t.efeitoNa(c.id));
    return (saldos[c.id] ?? c.saldoInicial) + pendente;
  }

  int get saldoNaVisao => contasNaVisao.fold(0, (s, c) => s + saldoDe(c));

  ResumoMes get resumoMes => ResumoMes.de(orcamento);

  /// Parcelas já compradas que caem nos próximos meses, na visão atual.
  List<Transacao> get futurosNaVisao => eu == null
      ? []
      : futuros
          .where((t) => naVisao(t, visao, contas: contasPorId, membros: membrosPorId, meuMembroId: eu!.id))
          .toList();

  int get comprometido => futurosNaVisao.fold(0, (s, t) => s + t.valor);

  /// Quanto já está comprometido no mês que vem.
  int get comprometidoProximoMes {
    final proximo = Mes.atual().seguinte;
    return futurosNaVisao.where((t) => proximo.contem(t.data)).fold(0, (s, t) => s + t.valor);
  }

  /// Gastos fixos ativos que ainda não entraram no mês escolhido.
  List<Recorrente> get recorrentesParaLancar {
    if (eu == null || mes.compareTo(Mes.atual()) > 0) return [];
    final podeLancar = contasParaLancarAgora.map((c) => c.id).toSet();
    final jaLancados = {
      ...transacoes.where((t) => t.recorrenteId != null).map((t) => t.recorrenteId),
      ...fila.pendentes
          .where((i) => i.dados['recorrente_id'] != null && mes.contem(lerDataIso(i.dados['data'])))
          .map((i) => i.dados['recorrente_id']),
    };
    return recorrentes
        .where((r) => r.ativo && podeLancar.contains(r.contaId) && !jaLancados.contains(r.id))
        .toList();
  }

  List<Conta> get contasParaLancarAgora => eu == null ? [] : contasParaLancar(contas, eu!);

  // ---- Contas do mês, previsão e metas ------------------------------------

  /// Todas as metas que a pessoa vê (o banco já esconde as pessoais dos outros).
  List<Meta> get metasVisiveis => metas.where((m) => !m.arquivada).toList();

  /// Quanto está reservado nesta visão. Casa com o saldo: em "Eu" só entram as contas pessoais,
  /// então só vale o que é meu; em "Família", as metas da família.
  int get reservadoEmMetas => metasVisiveis
      .where((m) => visao == Visao.eu ? (!m.daFamilia && m.donoId == eu?.id) : m.daFamilia)
      .fold(0, (s, m) => s + m.guardado);

  /// Quanto cada gasto fixo lançado neste mês custou (inclui o que ainda está na fila).
  Map<String, int> get _fixosLancadosNoMes {
    final r = <String, int>{};
    for (final t in transacoes.where((t) => t.recorrenteId != null)) {
      r[t.recorrenteId!] = t.valor;
    }
    for (final i in fila.pendentes.where((i) => i.dados['recorrente_id'] != null && mes.contem(lerDataIso(i.dados['data'])))) {
      r[i.dados['recorrente_id']] = (i.dados['valor_centavos'] as num).toInt();
    }
    return r;
  }

  /// Gastos fixos desta visão (contas que a pessoa enxerga), só os ativos.
  List<Recorrente> _fixosEm(Visao v) {
    final ids = _contasEm(v).map((c) => c.id).toSet();
    return recorrentes.where((r) => r.ativo && ids.contains(r.contaId)).toList();
  }

  /// Gastos fixos, receitas fixas e faturas de cartão do mês atual (pagos e a pagar). Vazio em outros
  /// meses, porque só o mês atual está carregado por inteiro. [visao] muda de quem são as contas.
  List<ContaDoMes> contasDoMes({DateTime? hoje, Visao? visao}) {
    final v = visao ?? this.visao;
    final h = hoje ?? DateTime.now();
    final atual = Mes.de(h);
    if (eu == null || mes != atual) return [];
    final lancados = _fixosLancadosNoMes;
    final lista = <ContaDoMes>[];
    for (final r in _fixosEm(v)) {
      final pago = lancados.containsKey(r.id);
      final receita = r.tipo == TipoTransacao.receita;
      lista.add(ContaDoMes(
        chave: 'r:${r.id}',
        nome: r.descricao,
        data: r.dataNoMes(atual.ano, atual.mes),
        valor: pago ? lancados[r.id]! : r.valor,
        origem: receita ? OrigemConta.receita : OrigemConta.fixo,
        pago: pago,
        recorrenteId: r.id,
        contaId: r.contaId,
        categoriaId: r.categoriaId,
        noCartao: contasPorId[r.contaId]?.cartao == true,
      ));
    }
    for (final cartao in _contasEm(v).where((c) => c.cartao && c.temFatura)) {
      for (final f in faturasDe(cartao, hoje: h)) {
        final venceNoMes = atual.contem(f.vence);
        final atrasada = f.vence.isBefore(atual.inicio) && f.falta > 0;
        if (!venceNoMes && !atrasada) continue;
        if (f.total == 0 && f.falta == 0) continue;
        final paga = f.total > 0 && f.falta == 0;
        lista.add(ContaDoMes(
          chave: 'f:${cartao.id}:${f.mes.isoInicio}',
          nome: 'Fatura do ${cartao.nome}',
          data: f.vence,
          valor: paga ? f.total : f.falta,
          origem: OrigemConta.fatura,
          pago: paga,
          contaId: cartao.id,
          faturaMes: f.mes.isoInicio,
        ));
      }
    }
    return ordenarContas(lista, h);
  }

  /// Quanto os gastos fixos custam por mês (para separar o dia a dia nas médias).
  int get fixosPorMes =>
      _fixosEm(visao).where((r) => r.tipo == TipoTransacao.despesa).fold(0, (s, r) => s + r.valor);

  /// Dinheiro livre hoje: contas da visão, sem os cartões (a dívida do cartão entra pela fatura).
  int get saldoLivreHoje => contasNaVisao.where((c) => !c.cartao).fold(0, (s, c) => s + saldoDe(c));

  /// A previsão com o que já está combinado. [mediaDia] vem dos relatórios (precisa de internet).
  Previsao previsao({int? mediaDia, DateTime? hoje}) {
    final h = hoje ?? DateTime.now();
    return calcularPrevisao(
      hoje: h,
      saldoHoje: saldoLivreHoje,
      contas: contasDoMes(hoje: h),
      reservado: reservadoEmMetas,
      mediaDia: mediaDia,
    );
  }

  // ---- Cartões e faturas -------------------------------------------------

  /// Tudo que está na fila do celular, de qualquer mês.
  List<Transacao> get _todosPendentes {
    final noServidor = {...transacoes.map((t) => t.id), ...deFaturas.map((t) => t.id)};
    return fila.pendentes
        .map((i) => Transacao.fromJson({...i.dados, 'familia_id': eu?.familiaId, 'autor_id': eu?.id}, pendente: true))
        .where((t) => !noServidor.contains(t.id))
        .toList();
  }

  /// Faturas do cartão, da mais antiga para a mais nova (inclui o que está na fila).
  List<Fatura> faturasDe(Conta cartao, {DateTime? hoje}) =>
      faturasDoCartao(cartao, [...deFaturas, ..._todosPendentes], hoje ?? DateTime.now());

  /// Cartões da visão atual que não estão arquivados.
  List<Conta> get cartoesNaVisao => contasNaVisao.where((c) => c.cartao).toList();

  /// Para o Início: a fatura que importa em cada cartão, urgentes primeiro.
  /// Cartão sem compras e sem nada a pagar não aparece.
  List<(Conta, Fatura)> faturasEmDestaque({DateTime? hoje}) {
    final h = hoje ?? DateTime.now();
    final lista = <(Conta, Fatura)>[];
    for (final c in cartoesNaVisao.where((c) => c.temFatura)) {
      final f = faturaEmDestaque(faturasDe(c, hoje: h), h);
      if (f != null && (f.total > 0 || f.falta > 0)) lista.add((c, f));
    }
    lista.sort((a, b) {
      final ua = a.$2.urgente(h), ub = b.$2.urgente(h);
      if (ua != ub) return ua ? -1 : 1;
      return a.$2.vence.compareTo(b.$2.vence);
    });
    return lista;
  }

  /// Fatura que um pagamento para este cartão quita (a fechada sem pagar, senão a aberta).
  Mes? faturaParaPagar(Conta cartao) {
    if (!cartao.temFatura) return null;
    final h = DateTime.now();
    return faturaEmDestaque(faturasDe(cartao, hoje: h), h)?.mes;
  }

  String nomeDe(String? membroId) => membroId == null ? 'Casa' : (membrosPorId[membroId]?.apelido ?? 'Ex-membro');

  /// "Conta da casa · Casa" para a linha da lista.
  String detalheDe(Transacao t) {
    final conta = contasPorId[t.contaId]?.nome ?? 'Conta privada';
    if (t.tipo == TipoTransacao.ajuste) return conta;
    if (t.tipo == TipoTransacao.transferencia) {
      return '$conta → ${contasPorId[t.contaDestinoId]?.nome ?? 'Conta privada'}';
    }
    final base = '$conta · ${nomeDe(t.paraQuemId)}';
    return t.parcelada ? '$base · parcela ${t.rotuloParcela}' : base;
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

  /// Lança vários de uma vez (parcelas, gastos fixos) e sincroniza no fim.
  Future<bool> lancarVarios(List<Transacao> lista) async {
    for (final t in lista) {
      await fila.adicionar(t.paraInserir());
    }
    await sincronizar();
    final ids = lista.map((t) => t.id).toSet();
    return !fila.pendentes.any((i) => ids.contains(i.id));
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
