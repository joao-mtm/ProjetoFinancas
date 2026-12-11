import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/dinheiro.dart';
import '../../core/filtro.dart';
import '../../core/mes.dart';
import '../../core/relatorio.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../../estado.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'editar_lancamento.dart';
import 'pagina_orcamento.dart';

enum ParteRelatorio { orcamento, gastos, meses }

/// Como contar os gastos (tela 5 do protótipo). Fica guardado no celular.
class OpcoesRelatorio {
  final bool pelaFatura;

  /// null = todas as contas
  final Set<String>? soContas;

  const OpcoesRelatorio({this.pelaFatura = false, this.soContas});

  static const _chave = 'relatorio_pela_fatura';

  static Future<bool> lerPelaFatura() async => (await SharedPreferences.getInstance()).getBool(_chave) ?? false;
  static Future<void> gravarPelaFatura(bool v) async => (await SharedPreferences.getInstance()).setBool(_chave, v);
}

/// Aba Relatórios: Orçamento, Gastos do mês e 12 meses.
class PaginaRelatorios extends StatefulWidget {
  const PaginaRelatorios({super.key, required this.parte});

  /// Qual parte está aberta. O Início muda para Orçamento antes de abrir a aba.
  final ValueNotifier<ParteRelatorio> parte;

  @override
  State<PaginaRelatorios> createState() => _PaginaRelatoriosState();
}

class _PaginaRelatoriosState extends State<PaginaRelatorios> {
  Mes? _mesProprio;
  Mes _fim12 = Mes.atual();
  OpcoesRelatorio _opcoes = const OpcoesRelatorio();

  ParteRelatorio get _parte => widget.parte.value;

  /// Gastos começa no mês escolhido no resto do app; depois anda sozinho.
  Mes get _mes => _mesProprio ?? Escopo.ler(context).mes;

  void _mudouParte() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.parte.addListener(_mudouParte);
    OpcoesRelatorio.lerPelaFatura().then((v) {
      if (mounted && v) setState(() => _opcoes = OpcoesRelatorio(pelaFatura: v, soContas: _opcoes.soContas));
    });
  }

  @override
  void dispose() {
    widget.parte.removeListener(_mudouParte);
    super.dispose();
  }

  Future<void> _mudarOpcoes() async {
    final r = await showModalBottomSheet<OpcoesRelatorio>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FolhaOpcoes(inicial: _opcoes, estado: Escopo.ler(context)),
    );
    if (r == null || !mounted) return;
    await OpcoesRelatorio.gravarPelaFatura(r.pelaFatura);
    setState(() {
      _opcoes = r;
      // Sem a visão pela fatura não há mês depois do atual
      if (!r.pelaFatura && _mes.compareTo(Mes.atual()) > 0) _mesProprio = Mes.atual();
    });
  }

  @override
  Widget build(BuildContext context) {
    final estado = Escopo.de(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Relatórios'),
        actions: [
          if (_parte == ParteRelatorio.orcamento)
            SeletorMes(mes: estado.mes, onMudar: estado.mudarMes)
          else
            IconButton(
              tooltip: 'Como contar os gastos',
              onPressed: _mudarOpcoes,
              icon: Badge(
                isLabelVisible: _opcoes.pelaFatura || _opcoes.soContas != null,
                smallSize: 8,
                child: const Icon(Icons.tune),
              ),
            ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<ParteRelatorio>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ParteRelatorio.orcamento, label: Text('Orçamento')),
                ButtonSegment(value: ParteRelatorio.gastos, label: Text('Gastos')),
                ButtonSegment(value: ParteRelatorio.meses, label: Text('12 meses')),
              ],
              selected: {_parte},
              onSelectionChanged: (s) => widget.parte.value = s.first,
            ),
          ),
        ),
        Expanded(
          child: switch (_parte) {
            ParteRelatorio.orcamento => const CorpoOrcamento(),
            ParteRelatorio.gastos => _AbaGastos(
                mes: _mes,
                opcoes: _opcoes,
                onMudarMes: (m) => setState(() => _mesProprio = m),
              ),
            ParteRelatorio.meses => _AbaMeses(
                fim: _fim12,
                opcoes: _opcoes,
                onMudarFim: (m) => setState(() => _fim12 = m),
              ),
          },
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Peças comuns
// ---------------------------------------------------------------------------

/// Filtro Eu / Família (escondido para dependentes, que só veem o que é deles).
class _FiltroVisao extends StatelessWidget {
  const _FiltroVisao();

  @override
  Widget build(BuildContext context) {
    final estado = Escopo.de(context);
    if (estado.eu?.papel == Papel.dependente) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: SegmentedButton<Visao>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: Visao.eu, label: Text('Eu')),
          ButtonSegment(value: Visao.familia, label: Text('Família')),
        ],
        selected: {estado.visao},
        onSelectionChanged: (s) => estado.mudarVisao(s.first),
      ),
    );
  }
}

/// Busca algo do servidor e mostra carregando, erro com "Tentar de novo" ou o resultado.
/// Busca de novo quando [chave] muda.
class _Carregar<T> extends StatefulWidget {
  const _Carregar({super.key, required this.chave, required this.versao, required this.buscar, required this.mostrar});

  /// O que está sendo pedido (mês, opções). Mudou: não mostra os dados antigos.
  final String chave;

  /// Versão dos dados do app. Mudou: busca de novo, mas mostra os antigos enquanto isso.
  final int versao;
  final Future<T> Function() buscar;
  final Widget Function(T dados) mostrar;

  @override
  State<_Carregar<T>> createState() => _CarregarState<T>();
}

class _CarregarState<T> extends State<_Carregar<T>> {
  late Future<T> _futuro;
  (String, T)? _ultimo;

  @override
  void initState() {
    super.initState();
    _futuro = widget.buscar();
  }

  @override
  void didUpdateWidget(_Carregar<T> antigo) {
    super.didUpdateWidget(antigo);
    if (antigo.chave != widget.chave || antigo.versao != widget.versao) _futuro = widget.buscar();
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return FutureBuilder<T>(
      future: _futuro,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.done && snap.hasData) {
          _ultimo = (widget.chave, snap.data as T);
          return widget.mostrar(snap.data as T);
        }
        if (snap.connectionState == ConnectionState.done && snap.hasError) {
          final msg = snap.error is ErroApp ? (snap.error as ErroApp).mensagem : 'Não deu para carregar.';
          return ListView(padding: const EdgeInsets.all(20), children: [
            Text(msg, style: Texto.corpo.copyWith(color: c.lapis)),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: () => setState(() => _futuro = widget.buscar()),
                child: const Text('Tentar de novo'),
              ),
            ),
          ]);
        }
        // Enquanto busca de novo, mostra o que já tinha (sem piscar a tela)
        final u = _ultimo;
        if (u != null && u.$1 == widget.chave) return widget.mostrar(u.$2);
        return const Center(child: CircularProgressIndicator());
      },
    );
  }
}


List<LinhaRelatorio> _naVisao(EstadoApp e, List<LinhaRelatorio> linhas, OpcoesRelatorio o) => filtrarRelatorio(
      linhas,
      visao: e.visao,
      contas: e.contasPorId,
      membros: e.membrosPorId,
      meuMembroId: e.eu!.id,
      soContas: o.soContas,
    );

/// Cinza mais claro que o de "Sem categoria", para as duas fatias não se confundirem.
const _corOutras = Color(0xFFB4BDB9);

String _nomeCategoria(EstadoApp e, String? id) => id == null ? 'Sem categoria' : (e.categoriasPorId[id]?.nome ?? 'Categoria apagada');

/// "↑ 18%" em vermelho (gastou mais), "↓ 15%" em verde, "igual" em lápis.
class _Variacao extends StatelessWidget {
  const _Variacao(this.pct);

  final int? pct;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final base = Texto.detalheForte;
    final p = pct;
    if (p == null) return const SizedBox.shrink();
    if (p == 0) return Text('igual', style: base.copyWith(color: c.lapis, fontWeight: FontWeight.w400));
    final sobe = p > 0;
    final cor = sobe ? c.vermelho : c.receita;
    return Semantics(
      label: sobe ? '$p por cento a mais' : '${-p} por cento a menos',
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(sobe ? Icons.arrow_upward : Icons.arrow_downward, size: (base.fontSize ?? 14) + 1, color: cor),
        Text('${p.abs()}%', style: base.copyWith(color: cor)),
      ]),
    );
  }
}

/// Barra fina de proporção.
class _Barrinha extends StatelessWidget {
  const _Barrinha(this.fracao, this.cor);

  final double fracao;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: Stack(children: [
          Positioned.fill(child: ColoredBox(color: c.linha)),
          FractionallySizedBox(widthFactor: fracao.clamp(0.0, 1.0), child: ColoredBox(color: cor)),
        ]),
      ),
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: c.marcaTexto.withValues(alpha: .35), borderRadius: BorderRadius.circular(10)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline, size: 18, color: c.tinta),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: Texto.detalhe.copyWith(color: c.tinta))),
      ]),
    );
  }
}

String _textoOpcoes(EstadoApp e, OpcoesRelatorio o) {
  final partes = <String>[
    if (o.pelaFatura) 'Contando o cartão no mês em que a fatura vence.',
    if (o.soContas != null) 'Só ${o.soContas!.map((id) => e.contasPorId[id]?.nome ?? 'conta').join(', ')}.',
  ];
  return partes.join(' ');
}

// ---------------------------------------------------------------------------
// Gastos do mês (telas 1 e 3)
// ---------------------------------------------------------------------------

class _AbaGastos extends StatelessWidget {
  const _AbaGastos({required this.mes, required this.opcoes, required this.onMudarMes});

  final Mes mes;
  final OpcoesRelatorio opcoes;
  final ValueChanged<Mes> onMudarMes;

  @override
  Widget build(BuildContext context) {
    final estado = Escopo.de(context);
    final hoje = DateTime.now();
    final atual = Mes.atual();
    // No mês que ainda não acabou, compara com o anterior até o mesmo dia.
    // Pela fatura o mês atual mistura cartão (fatura fechada) com o resto pela metade: não compara.
    final ateODia = mes == atual && !opcoes.pelaFatura;
    final comparar = !(opcoes.pelaFatura && mes.compareTo(atual) >= 0);
    return _Carregar<List<LinhaRelatorio>>(
      chave: '${mes.isoInicio}-${opcoes.pelaFatura}-${dataIso(hoje)}',
      versao: estado.versao,
      buscar: () => estado.repo.relatorio(
        estado.eu!.familiaId,
        mes.anterior,
        mes,
        dia: ateODia ? hoje.day : null,
        pelaFatura: opcoes.pelaFatura,
      ),
      mostrar: (linhas) {
        final r = relatorioDoMes(_naVisao(estado, linhas, opcoes), mes, ateODia: ateODia, comparar: comparar);
        return RefreshIndicator(
          onRefresh: estado.recarregar,
          child: ListView(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 0, 0),
              child: Row(children: [
                const Spacer(),
                SeletorMes(mes: mes, onMudar: onMudarMes, ultimo: opcoes.pelaFatura ? atual.seguinte : atual),
              ]),
            ),
            const _FiltroVisao(),
            if (opcoes.pelaFatura || opcoes.soContas != null) _Nota(_textoOpcoes(estado, opcoes)),
            _Resumo(r: r, dia: hoje.day, comparar: comparar),
            if (r.categorias.isEmpty)
              Vazio('Nenhum gasto em ${mes.rotulo()}.')
            else ...[
              TituloSecao('Por categoria',
                  acao: !comparar
                      ? null
                      : Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text('vs. ${nomesDosMeses[mes.anterior.mes - 1].substring(0, 3)}',
                        style: Texto.detalhe.copyWith(color: Cores.de(context).lapis)),
                  )),
              for (final k in r.categorias)
                _LinhaCategoriaRel(
                  total: k,
                  maior: r.categorias.first.total,
                  totalMes: r.total,
                  onTap: () => abrirCategoriaRelatorio(context, k.categoriaId, mes, opcoes, ateODia: ateODia, comparar: comparar),
                ),
            ],
            if (estado.visao == Visao.familia && r.pessoas.isNotEmpty) ...[
              const TituloSecao('Por pessoa'),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text('Para quem foi o gasto. "Casa" são os gastos de todos.',
                    style: Texto.detalhe.copyWith(color: Cores.de(context).lapis)),
              ),
              for (final p in r.pessoas) _LinhaPessoa(p: p, maior: r.pessoas.first.total),
            ],
            const SizedBox(height: 40),
          ]),
        );
      },
    );
  }
}

class _Resumo extends StatelessWidget {
  const _Resumo({required this.r, required this.dia, required this.comparar});

  final RelatorioMes r;
  final int dia;
  final bool comparar;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final anterior = r.mes.anterior.nome;
    final fatias = fatiasDaRosca(r.categorias);
    final diferenca = r.diferenca;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Row(children: [
        _Rosca(
          fatias: [
            for (final f in fatias)
              (f.$3 ? _corOutras : Color(estado.categoriasPorId[f.$1]?.cor ?? c.lapis.toARGB32()), f.$2),
          ],
          centro: formatarReaisCurto(r.total),
          descricao: [
            'Gastos de ${r.mes.nome}: ${formatarReais(r.total)}.',
            for (final f in fatias)
              '${f.$3 ? 'Outras' : _nomeCategoria(estado, f.$1)}: ${r.total == 0 ? 0 : (f.$2 * 100 / r.total).round()} por cento.',
          ].join(' '),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('em ${r.mes.nome}', style: Texto.detalhe.copyWith(color: c.lapis)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(formatarReais(r.total), style: Texto.titulo.copyWith(color: c.tinta)),
            ),
            const SizedBox(height: 6),
            if (r.variacaoPct != null) ...[
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                _Variacao(r.variacaoPct),
                Text(' que $anterior${r.comparadoAteODia ? ', comparando até o dia $dia' : ''}',
                    style: Texto.detalhe.copyWith(color: c.tinta)),
              ]),
              const SizedBox(height: 4),
              Text(
                diferenca == 0
                    ? 'o mesmo valor'
                    : '${formatarReais(diferenca.abs())} a ${diferenca > 0 ? 'mais' : 'menos'}',
                style: Texto.detalhe.copyWith(color: c.lapis),
              ),
            ] else if (!comparar)
              Text('O mês ainda não acabou: sem comparação contando pela fatura.',
                  style: Texto.detalhe.copyWith(color: c.lapis))
            else if (r.total > 0)
              Text('Sem gastos em $anterior para comparar.', style: Texto.detalhe.copyWith(color: c.lapis)),
          ]),
        ),
      ]),
    );
  }
}

class _LinhaCategoriaRel extends StatelessWidget {
  const _LinhaCategoriaRel({required this.total, required this.maior, required this.totalMes, required this.onTap});

  final TotalCategoria total;
  final int maior;
  final int totalMes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final cat = estado.categoriasPorId[total.categoriaId];
    final cor = cat == null ? c.lapis : Color(cat.cor);
    final parte = totalMes == 0 ? 0 : (total.total * 100 / totalMes).round();
    final nome = _nomeCategoria(estado, total.categoriaId);
    final v = total.variacaoPct;
    // Um nó só para a acessibilidade: "Mercado, R$ 812,40, 32% do mês, 18% a mais"
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: [
        nome,
        formatarReais(total.total),
        '$parte% do mês',
        if (v != null && v != 0) '${v.abs()}% a ${v > 0 ? 'mais' : 'menos'}',
      ].join(', '),
      onTap: onTap,
      child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
        child: Row(children: [
          SeloCategoria(categoria: cat),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_nomeCategoria(estado, total.categoriaId),
                  style: Texto.corpo.copyWith(color: c.tinta), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              _Barrinha(maior == 0 ? 0 : total.total / maior, cor),
            ]),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(formatarReais(total.total), style: Texto.corpoForte.copyWith(color: c.tinta)),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text('$parte%', style: Texto.detalhe.copyWith(color: c.lapis)),
              if (total.variacaoPct != null) ...[
                Text(' · ', style: Texto.detalhe.copyWith(color: c.lapis)),
                _Variacao(total.variacaoPct),
              ],
            ]),
          ]),
        ]),
      ),
    ),
    );
  }
}

class _LinhaPessoa extends StatelessWidget {
  const _LinhaPessoa({required this.p, required this.maior});

  final TotalPessoa p;
  final int maior;

  static const _cores = [Color(0xFF9C4FA0), Color(0xFF4A6FA5), Color(0xFFD08A1E), Color(0xFFC24E7E), Color(0xFF2E7D4F)];

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final casa = p.pessoaId == null;
    final indice = estado.membros.indexWhere((m) => m.id == p.pessoaId);
    final cor = casa ? const Color(0xFF3B7F8C) : _cores[math.max(indice, 0) % _cores.length];
    final nome = estado.nomeDe(p.pessoaId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: cor.withValues(alpha: .16), shape: BoxShape.circle),
          child: casa
              ? Icon(Icons.home_outlined, size: 19, color: cor)
              : Text(nome.characters.first.toUpperCase(), style: Texto.corpoForte.copyWith(color: cor)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(nome, style: Texto.corpo.copyWith(color: c.tinta))),
              Text(formatarReais(p.total), style: Texto.corpoForte.copyWith(color: c.tinta)),
            ]),
            const SizedBox(height: 6),
            _Barrinha(maior == 0 ? 0 : p.total / maior, cor),
            const SizedBox(height: 5),
            Row(children: [
              Expanded(
                child: Text(
                  p.categorias.map((k) => _nomeCategoria(estado, k)).join(', '),
                  style: Texto.detalhe.copyWith(color: c.lapis),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _Variacao(p.variacaoPct),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Uma categoria (tela 2)
// ---------------------------------------------------------------------------

Future<void> abrirCategoriaRelatorio(BuildContext context, String? categoriaId, Mes mes, OpcoesRelatorio opcoes,
        {required bool ateODia, required bool comparar}) =>
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PaginaCategoriaRel(
          categoriaId: categoriaId, mes: mes, opcoes: opcoes, ateODia: ateODia, comparar: comparar),
    ));

class _DadosCategoria {
  final TotalCategoria total;
  final Map<Mes, int> porMes;
  final List<Transacao> lancamentos;

  const _DadosCategoria(this.total, this.porMes, this.lancamentos);
}

class _PaginaCategoriaRel extends StatelessWidget {
  const _PaginaCategoriaRel({
    required this.categoriaId,
    required this.mes,
    required this.opcoes,
    required this.ateODia,
    required this.comparar,
  });

  final String? categoriaId;
  final Mes mes;
  final OpcoesRelatorio opcoes;
  final bool ateODia;
  final bool comparar;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final cat = estado.categoriasPorId[categoriaId];
    final cor = cat == null ? c.lapis : Color(cat.cor);
    final meses = [for (var i = 5; i >= 0; i--) mes.mais(-i)];
    final atual = Mes.atual();
    final hoje = DateTime.now();

    Future<_DadosCategoria> buscar() async {
      final f = estado.eu!.familiaId;
      final r = await Future.wait([
        estado.repo.relatorio(f, meses.first, mes, dia: ateODia ? hoje.day : null, pelaFatura: opcoes.pelaFatura),
        estado.repo.gastosDaCategoria(f, categoriaId, mes, pelaFatura: opcoes.pelaFatura),
      ]);
      final linhas = _naVisao(estado, r[0] as List<LinhaRelatorio>, opcoes);
      final lancamentos = (r[1] as List<Transacao>)
          .where((t) => opcoes.soContas == null || opcoes.soContas!.contains(t.contaId))
          .where((t) => naVisao(t, estado.visao,
              contas: estado.contasPorId, membros: estado.membrosPorId, meuMembroId: estado.eu!.id))
          .toList();
      // O topo sai das linhas que acabaram de chegar (muda se um lançamento for editado ou apagado)
      final doMes = relatorioDoMes(linhas, mes, ateODia: ateODia, comparar: comparar);
      final total = doMes.categorias.firstWhere((k) => k.categoriaId == categoriaId,
          orElse: () => TotalCategoria(categoriaId, 0, 0, 0));
      return _DadosCategoria(total, gastoPorMes(linhas, categoriaId), lancamentos);
    }

    return Scaffold(
      appBar: AppBar(title: Text(_nomeCategoria(estado, categoriaId))),
      body: _Carregar<_DadosCategoria>(
        chave: '${dataIso(hoje)}-${estado.visao.name}',
        versao: estado.versao,
        buscar: buscar,
        mostrar: (d) {
          final total = d.total;
          final diferenca = total.comparavel - total.antes;
          final media = mediaDosFechados(d.porMes, meses, atual);
          final porDia = <DateTime, List<Transacao>>{};
          for (final t in d.lancamentos) {
            porDia.putIfAbsent(DateTime(t.data.year, t.data.month, t.data.day), () => []).add(t);
          }
          return ListView(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(mes.rotulo(), style: Texto.detalhe.copyWith(color: c.lapis)),
                const SizedBox(height: 4),
                Text(formatarReais(total.total), style: Texto.valor.copyWith(color: c.tinta)),
                const SizedBox(height: 4),
                if (total.variacaoPct != null)
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                    _Variacao(total.variacaoPct),
                    Text(
                      ' que ${mes.anterior.nome}${ateODia ? ', comparando até o dia ${hoje.day}' : ''}'
                      '${diferenca == 0 ? '' : ' · ${formatarReais(diferenca.abs())} a ${diferenca > 0 ? 'mais' : 'menos'}'}',
                      style: Texto.detalhe.copyWith(color: c.tinta),
                    ),
                  ]),
              ]),
            ),
            const TituloSecao('Últimos 6 meses'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: _BarrasCategoria(
                barras: [
                  for (final m in meses) (nomesDosMeses[m.mes - 1].substring(0, 3), d.porMes[m] ?? 0, m.compareTo(atual) >= 0),
                ],
                media: media,
                cor: cor,
              ),
            ),
            if (meses.any((m) => m.compareTo(atual) >= 0))
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Text('O mês atual fica tracejado porque ainda não acabou. A linha é a média dos meses fechados.',
                    style: Texto.detalhe.copyWith(color: c.lapis)),
              ),
            TituloSecao(d.lancamentos.length == 1 ? '1 lançamento' : '${d.lancamentos.length} lançamentos'),
            if (d.lancamentos.isEmpty) Vazio('Nenhum gasto em ${mes.rotulo()} nesta categoria.'),
            for (final e in porDia.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
                child: Text(rotuloDia(e.key).toUpperCase(),
                    style: Texto.detalheForte.copyWith(color: c.lapis, fontSize: 13, letterSpacing: .4)),
              ),
              for (final t in e.value)
                LinhaLancamento(
                  t: t,
                  categoria: cat,
                  detalhe: estado.detalheDe(t),
                  onTap: () => abrirLancamento(context, t),
                ),
            ],
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 12 meses (tela 4)
// ---------------------------------------------------------------------------

class _AbaMeses extends StatelessWidget {
  const _AbaMeses({required this.fim, required this.opcoes, required this.onMudarFim});

  final Mes fim;
  final OpcoesRelatorio opcoes;
  final ValueChanged<Mes> onMudarFim;

  String _periodo(Mes de, Mes ate) {
    String curto(Mes m) => nomesDosMeses[m.mes - 1].substring(0, 3);
    return de.ano == ate.ano ? '${curto(de)} a ${curto(ate)} de ${ate.ano}' : '${curto(de)} de ${de.ano} a ${curto(ate)} de ${ate.ano}';
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final atual = Mes.atual();
    final inicio = fim.mais(-11);
    return _Carregar<List<LinhaRelatorio>>(
      chave: '${fim.isoInicio}-${opcoes.pelaFatura}-${atual.isoInicio}',
      versao: estado.versao,
      buscar: () => estado.repo.relatorio(estado.eu!.familiaId, inicio, fim,
          pelaFatura: opcoes.pelaFatura, porCategoria: false),
      mostrar: (linhas) {
        final meses = evolucao(_naVisao(estado, linhas, opcoes), fim, atual: atual);
        final sobra = sobraDoPeriodo(meses);
        final fechados = meses.where((m) => !m.emAndamento).toList();
        return RefreshIndicator(
          onRefresh: estado.recarregar,
          child: ListView(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Row(children: [
                IconButton(
                  tooltip: '12 meses antes',
                  onPressed: () => onMudarFim(fim.mais(-12)),
                  icon: Icon(Icons.chevron_left, color: c.tinta),
                ),
                Expanded(
                  child: Text(_periodo(inicio, fim),
                      textAlign: TextAlign.center, style: Texto.corpoForte.copyWith(color: c.tinta)),
                ),
                IconButton(
                  tooltip: '12 meses depois',
                  onPressed: fim.compareTo(atual) >= 0
                      ? null
                      : () => onMudarFim(fim.mais(12).compareTo(atual) > 0 ? atual : fim.mais(12)),
                  icon: Icon(Icons.chevron_right, color: fim.compareTo(atual) >= 0 ? c.linha : c.tinta),
                ),
              ]),
            ),
            const _FiltroVisao(),
            if (opcoes.pelaFatura || opcoes.soContas != null) _Nota(_textoOpcoes(estado, opcoes)),
            if (meses.isEmpty)
              const Vazio('Nada lançado nesses meses.')
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (fechados.isEmpty)
                    Text('O primeiro mês ainda não acabou.', style: Texto.corpo.copyWith(color: c.lapis))
                  else ...[
                    Text(
                      fechados.length == 1
                          ? '${sobra.total >= 0 ? 'sobrou' : 'faltou'} em ${fechados.first.mes.nome}'
                          : '${sobra.total >= 0 ? 'sobrou' : 'faltou'} de ${fechados.first.mes.nome} a ${fechados.last.mes.nome}',
                      style: Texto.detalhe.copyWith(color: c.lapis),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(formatarReais(sobra.total.abs()),
                          style: Texto.valor.copyWith(color: sobra.total >= 0 ? c.receita : c.vermelho)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (sobra.meses > 1) 'média de ${formatarReais(sobra.media)} por mês',
                        switch (sobra.noVermelho.length) {
                          0 => 'nenhum mês no vermelho',
                          1 => '1 mês no vermelho (${sobra.noVermelho.first.nome})',
                          final n => '$n meses no vermelho',
                        },
                      ].join(' · '),
                      style: Texto.detalhe.copyWith(color: c.lapis),
                    ),
                  ],
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: Row(children: [
                  _Legenda(cor: c.receita, texto: 'sobrou'),
                  const SizedBox(width: 16),
                  _Legenda(cor: c.vermelho, texto: 'faltou'),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                child: _BarrasSobra(meses: meses),
              ),
              const TituloSecao('Mês a mês'),
              for (final m in meses.reversed) _LinhaMes(m: m),
            ],
            const SizedBox(height: 40),
          ]),
        );
      },
    );
  }
}

class _Legenda extends StatelessWidget {
  const _Legenda({required this.cor, required this.texto});

  final Color cor;
  final String texto;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 6),
        Text(texto, style: Texto.detalhe.copyWith(color: Cores.de(context).lapis)),
      ]);
}

class _LinhaMes extends StatelessWidget {
  const _LinhaMes({required this.m});

  final MesResumo m;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final cor = m.emAndamento ? c.lapis : (m.sobrou >= 0 ? c.receita : c.vermelho);
    return Container(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.linha))),
      padding: const EdgeInsets.fromLTRB(20, 11, 20, 11),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: m.mes.rotulo(), style: Texto.corpo.copyWith(color: c.tinta)),
              if (m.emAndamento) TextSpan(text: '  ainda não acabou', style: Texto.detalhe.copyWith(color: c.lapis)),
            ])),
            Text('entrou ${formatarReaisCurto(m.entrou)} · saiu ${formatarReaisCurto(m.saiu)}',
                style: Texto.detalhe.copyWith(color: c.lapis)),
          ]),
        ),
        Text(
          m.emAndamento ? '—' : '${m.sobrou >= 0 ? '+' : '−'}${formatarReais(m.sobrou.abs())}',
          style: Texto.corpoForte.copyWith(color: cor),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Opções (tela 5)
// ---------------------------------------------------------------------------

class _FolhaOpcoes extends StatefulWidget {
  const _FolhaOpcoes({required this.inicial, required this.estado});

  final OpcoesRelatorio inicial;
  final EstadoApp estado;

  @override
  State<_FolhaOpcoes> createState() => _FolhaOpcoesState();
}

class _FolhaOpcoesState extends State<_FolhaOpcoes> {
  late bool _pelaFatura = widget.inicial.pelaFatura;
  late Set<String>? _contas = widget.inicial.soContas == null ? null : {...widget.inicial.soContas!};

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final contas = widget.estado.contasNaVisao;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Como contar os gastos', style: Texto.titulo.copyWith(color: c.tinta, fontSize: 22)),
          const SizedBox(height: 8),
          RadioGroup<bool>(
            groupValue: _pelaFatura,
            onChanged: (v) => setState(() => _pelaFatura = v ?? _pelaFatura),
            child: const Column(children: [
              RadioListTile<bool>(
                contentPadding: EdgeInsets.zero,
                value: false,
                title: Text('Pela data da compra'),
                subtitle: Text('Um jantar de 10/12 conta em dezembro. É como o orçamento conta.'),
              ),
              RadioListTile<bool>(
                contentPadding: EdgeInsets.zero,
                value: true,
                title: Text('Pelo mês em que é pago'),
                subtitle: Text('Compras no cartão contam no mês em que a fatura vence. Mostra o que sai da conta de verdade.'),
              ),
            ]),
          ),
          Divider(color: c.linha, height: 20),
          Text('Só destes cartões ou contas', style: Texto.detalheForte.copyWith(color: c.lapis)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            FilterChip(
              label: const Text('Todas'),
              selected: _contas == null,
              onSelected: (_) => setState(() => _contas = null),
            ),
            for (final k in contas)
              FilterChip(
                label: Text(k.nome),
                selected: _contas?.contains(k.id) ?? false,
                onSelected: (v) => setState(() {
                  final novo = {...?_contas};
                  v ? novo.add(k.id) : novo.remove(k.id);
                  _contas = novo.isEmpty ? null : novo;
                }),
              ),
          ]),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, OpcoesRelatorio(pelaFatura: _pelaFatura, soContas: _contas)),
              child: const Text('Usar'),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Gráficos
// ---------------------------------------------------------------------------

/// Rosca com o total no meio.
class _Rosca extends StatelessWidget {
  const _Rosca({required this.fatias, required this.centro, required this.descricao});

  final List<(Color, int)> fatias;
  final String centro;
  final String descricao;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Semantics(
      label: descricao,
      excludeSemantics: true,
      child: SizedBox(
        width: 132,
        height: 132,
        child: CustomPaint(
          painter: _PintorRosca(fatias, c.linha),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('gastou', style: Texto.detalhe.copyWith(color: c.lapis, fontSize: 12)),
              Text(centro, style: Texto.corpoForte.copyWith(color: c.tinta, fontSize: 15)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PintorRosca extends CustomPainter {
  _PintorRosca(this.fatias, this.vazio);

  final List<(Color, int)> fatias;
  final Color vazio;

  @override
  void paint(Canvas canvas, Size size) {
    const espessura = 20.0;
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: size.shortestSide / 2 - espessura / 2);
    final total = fatias.fold(0, (s, f) => s + f.$2);
    final pincel = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = espessura;
    if (total <= 0) {
      canvas.drawArc(r, 0, 2 * math.pi, false, pincel..color = vazio);
      return;
    }
    final folga = fatias.length > 1 ? 0.035 : 0.0; // respiro entre as fatias
    var inicio = -math.pi / 2;
    for (final (cor, valor) in fatias) {
      final ang = 2 * math.pi * valor / total;
      canvas.drawArc(r, inicio + folga / 2, math.max(ang - folga, 0.01), false, pincel..color = cor);
      inicio += ang;
    }
  }

  @override
  bool shouldRepaint(_PintorRosca o) => o.fatias != fatias;
}

/// Barras de uma categoria nos últimos meses, com a linha da média.
class _BarrasCategoria extends StatelessWidget {
  const _BarrasCategoria({required this.barras, required this.media, required this.cor});

  /// (rótulo, valor, em andamento)
  final List<(String, int, bool)> barras;
  final int media;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final descricao = [
      for (final b in barras) '${b.$1}: ${formatarReais(b.$2)}${b.$3 ? ' até agora' : ''}.',
      if (media > 0) 'Média: ${formatarReais(media)}.',
    ].join(' ');
    return Semantics(
      label: descricao,
      excludeSemantics: true,
      child: SizedBox(
        height: 160,
        width: double.infinity,
        child: CustomPaint(painter: _PintorBarras(barras, media, cor, c)),
      ),
    );
  }
}

class _PintorBarras extends CustomPainter {
  _PintorBarras(this.barras, this.media, this.cor, this.c);

  final List<(String, int, bool)> barras;
  final int media;
  final Color cor;
  final Cores c;

  @override
  void paint(Canvas canvas, Size size) {
    const rodape = 24.0, topo = 18.0;
    final base = size.height - rodape;
    final maior = [...barras.map((b) => b.$2), media].fold(1, math.max);
    double y(int v) => base - (base - topo) * v / maior;
    final passo = size.width / barras.length;
    final larg = math.min(34.0, passo * .6);

    canvas.drawLine(Offset(0, base), Offset(size.width, base), Paint()
      ..color = c.linha
      ..strokeWidth = 2);
    for (var i = 0; i < barras.length; i++) {
      final (rotulo, valor, parcial) = barras[i];
      final x = i * passo + (passo - larg) / 2;
      final ret = RRect.fromRectAndCorners(Rect.fromLTRB(x, y(valor), x + larg, base),
          topLeft: const Radius.circular(4), topRight: const Radius.circular(4));
      if (parcial && valor > 0) {
        canvas.drawRRect(ret, Paint()..color = cor.withValues(alpha: .15));
        _tracejar(canvas, ret.outerRect, cor);
      } else if (valor > 0) {
        canvas.drawRRect(ret, Paint()..color = cor);
      }
      _texto(canvas, rotulo, Offset(i * passo + passo / 2, base + 5),
          Texto.detalhe.copyWith(fontSize: 12, color: parcial ? c.tinta : c.lapis, fontWeight: parcial ? FontWeight.w600 : null));
    }
    if (media > 0) {
      final ym = y(media);
      final tinta = Paint()
        ..color = c.tinta
        ..strokeWidth = 1.2;
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, ym), Offset(math.min(x + 4, size.width), ym), tinta);
      }
      _texto(canvas, 'média ${formatarReaisCurto(media)}', Offset(0, ym - 17), Texto.detalhe.copyWith(fontSize: 11, color: c.tinta),
          centro: false);
    }
  }

  void _tracejar(Canvas canvas, Rect r, Color cor) {
    final p = Paint()
      ..color = cor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.clipRect(r);
    for (var d = -r.height; d < r.width; d += 7) {
      canvas.drawLine(Offset(r.left + d, r.bottom), Offset(r.left + d + r.height, r.top), p..color = cor.withValues(alpha: .45));
    }
    canvas.restore();
    canvas.drawRect(r.deflate(.75), p..color = cor);
  }

  @override
  bool shouldRepaint(_PintorBarras o) => o.barras != barras || o.media != media || o.cor != cor;
}

/// Barras do que sobrou (para cima, verde) ou faltou (para baixo, vermelho) em cada mês.
class _BarrasSobra extends StatelessWidget {
  const _BarrasSobra({required this.meses});

  final List<MesResumo> meses;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final descricao = [
      for (final m in meses)
        m.emAndamento
            ? '${m.mes.nome}: ainda não acabou.'
            : '${m.mes.nome}: ${m.sobrou >= 0 ? 'sobrou' : 'faltou'} ${formatarReais(m.sobrou.abs())}.',
    ].join(' ');
    return Semantics(
      label: descricao,
      excludeSemantics: true,
      child: SizedBox(height: 170, width: double.infinity, child: CustomPaint(painter: _PintorSobra(meses, c))),
    );
  }
}

class _PintorSobra extends CustomPainter {
  _PintorSobra(this.meses, this.c);

  final List<MesResumo> meses;
  final Cores c;

  @override
  void paint(Canvas canvas, Size size) {
    const rodape = 22.0, topo = 10.0;
    final fechados = meses.where((m) => !m.emAndamento);
    final maior = fechados.fold(1, (s, m) => math.max(s, m.sobrou));
    final menor = fechados.fold(0, (s, m) => math.min(s, m.sobrou));
    final altura = size.height - rodape - topo;
    final escala = altura / (maior - menor);
    final zero = topo + maior * escala;
    double y(int v) => zero - v * escala;

    canvas.drawLine(Offset(0, zero), Offset(size.width, zero), Paint()
      ..color = c.linha
      ..strokeWidth = 2);
    final passo = size.width / math.max(meses.length, 6);
    final larg = math.min(18.0, passo * .6);
    for (var i = 0; i < meses.length; i++) {
      final m = meses[i];
      final x = i * passo + (passo - larg) / 2;
      if (m.emAndamento) {
        final alturaCaixa = math.min(24.0, math.max(zero - 2, 8.0));
        final r = Rect.fromLTWH(x, math.max(zero - alturaCaixa, 0), larg, alturaCaixa);
        final p = Paint()
          ..color = c.lapis
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1;
        for (var yy = r.top; yy < r.bottom; yy += 6) {
          canvas.drawLine(Offset(r.left, yy), Offset(r.left, math.min(yy + 3, r.bottom)), p);
          canvas.drawLine(Offset(r.right, yy), Offset(r.right, math.min(yy + 3, r.bottom)), p);
        }
        canvas.drawLine(r.topLeft, Offset(r.left + 3, r.top), p);
        canvas.drawLine(Offset(r.right - 3, r.top), r.topRight, p);
      } else if (m.sobrou != 0) {
        final topoBarra = math.min(y(m.sobrou), zero), fundo = math.max(y(m.sobrou), zero);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTRB(x, topoBarra, x + larg, fundo), const Radius.circular(3)),
          Paint()..color = m.sobrou >= 0 ? c.receita : c.vermelho,
        );
      }
      _texto(canvas, nomesDosMeses[m.mes.mes - 1].substring(0, 3), Offset(i * passo + passo / 2, size.height - rodape + 5),
          Texto.detalhe.copyWith(fontSize: 11, color: m.emAndamento ? c.tinta : c.lapis,
              fontWeight: m.emAndamento ? FontWeight.w600 : null));
    }
  }

  @override
  bool shouldRepaint(_PintorSobra o) => o.meses != meses;
}

void _texto(Canvas canvas, String texto, Offset ponto, TextStyle estilo, {bool centro = true}) {
  final tp = TextPainter(text: TextSpan(text: texto, style: estilo), textDirection: TextDirection.ltr)..layout();
  tp.paint(canvas, centro ? Offset(ponto.dx - tp.width / 2, ponto.dy) : ponto);
}
