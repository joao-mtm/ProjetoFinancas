/// Metas (caixinhas): reservam dinheiro para um objetivo sem tirar do saldo das contas.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../core/mes.dart';
import '../../core/meta.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart' show ErroApp;
import '../../estado.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';

Future<void> abrirMetas(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaMetas()));

Future<void> abrirNovaMeta(BuildContext context) async {
  final msg = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const FormularioMeta()));
  if (msg != null && context.mounted) avisar(context, msg);
}

/// Ícones que dá para escolher; a cor sai da posição na lista.
const iconesDeMeta = <String, IconData>{
  'savings': Icons.savings_outlined,
  'flight': Icons.flight_outlined,
  'shield': Icons.shield_outlined,
  'laptop': Icons.laptop_mac,
  'home': Icons.home_outlined,
  'car': Icons.directions_car_outlined,
  'school': Icons.school_outlined,
  'favorite': Icons.favorite_border,
  'celebration': Icons.celebration_outlined,
  'beach': Icons.beach_access_outlined,
};

IconData iconeDaMeta(String nome) => iconesDeMeta[nome] ?? Icons.savings_outlined;

Color corDaMeta(String nome) {
  final i = iconesDeMeta.keys.toList().indexOf(nome);
  return corDeHex(coresDeCategoria[(i < 0 ? 0 : i) % coresDeCategoria.length]);
}

String rotuloPrazo(DateTime prazo, {DateTime? hoje}) {
  final h = hoje ?? DateTime.now();
  return h.year == prazo.year ? prazo.month == h.month ? 'este mês' : nomesDosMeses[prazo.month - 1] : '${nomesDosMeses[prazo.month - 1]} de ${prazo.year}';
}

String _quemVe(EstadoApp estado, Meta m) => m.daFamilia ? 'da família' : 'só de ${estado.nomeDe(m.donoId)}';

// ---------------------------------------------------------------------------
// Lista
// ---------------------------------------------------------------------------

class PaginaMetas extends StatelessWidget {
  const PaginaMetas({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final metas = estado.metasVisiveis;
    final total = metas.fold(0, (s, m) => s + m.guardado);
    final hoje = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Metas'), actions: [
        IconButton(tooltip: 'Nova meta', icon: const Icon(Icons.add), onPressed: () => abrirNovaMeta(context)),
      ]),
      body: metas.isEmpty
          ? ListView(children: [
              const Vazio('Nenhuma meta ainda. Crie uma caixinha para a viagem, a reserva de emergência ou uma compra grande.'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: FilledButton(onPressed: () => abrirNovaMeta(context), child: const Text('Criar meta')),
              ),
            ])
          : ListView(padding: const EdgeInsets.only(bottom: 32), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('guardado em metas', style: Texto.detalhe.copyWith(color: c.lapis)),
                  Text(formatarReais(total), style: Texto.titulo.copyWith(color: c.tinta, fontSize: 30)),
                ]),
              ),
              for (final m in metas) LinhaMeta(meta: m, hoje: hoje, detalhada: true),
            ]),
    );
  }
}

/// Uma meta na lista, com a barra de progresso.
class LinhaMeta extends StatelessWidget {
  const LinhaMeta({super.key, required this.meta, required this.hoje, this.detalhada = false});

  final Meta meta;
  final DateTime hoje;

  /// Na tela de metas: prazo e sugestão por mês. No Início: só o essencial.
  final bool detalhada;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final p = ProgressoMeta(meta.alvo, meta.guardado);
    final cor = corDaMeta(meta.icone);
    final sugestao = sugestaoPorMes(alvo: meta.alvo, guardado: meta.guardado, prazo: meta.prazo, hoje: hoje);
    final passou = prazoPassou(alvo: meta.alvo, guardado: meta.guardado, prazo: meta.prazo, hoje: hoje);
    final prazo = meta.prazo == null ? 'sem prazo' : 'até ${rotuloPrazo(meta.prazo!, hoje: hoje)}';
    return Semantics(
      button: true,
      label: '${meta.nome}, ${p.percentual}%',
      excludeSemantics: true,
      onTap: () => abrirMeta(context, meta.id),
      child: InkWell(
        onTap: () => abrirMeta(context, meta.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: cor.withValues(alpha: .14), shape: BoxShape.circle),
                child: Icon(iconeDaMeta(meta.icone), size: 19, color: cor),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(meta.nome, style: Texto.corpo.copyWith(color: c.tinta), overflow: TextOverflow.ellipsis),
                  Text(
                    detalhada
                        ? p.concluida
                            ? 'concluída'
                            : '$prazo${meta.daFamilia ? '' : ' · ${_quemVe(estado, meta)}'}'
                        : '${formatarReaisCurto(meta.guardado)} de ${formatarReaisCurto(meta.alvo)}',
                    style: Texto.detalhe.copyWith(color: passou ? c.vermelho : c.lapis),
                  ),
                ]),
              ),
              Text('${p.percentual}%', style: Texto.corpoForte.copyWith(color: c.tinta)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(value: p.fracao, minHeight: 10, color: cor, backgroundColor: c.linha),
            ),
            if (detalhada) ...[
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: Text('${formatarReais(meta.guardado)} de ${formatarReais(meta.alvo)}',
                      style: Texto.detalhe.copyWith(color: c.lapis)),
                ),
                if (passou)
                  Text('prazo passou', style: Texto.detalheForte.copyWith(color: c.vermelho))
                else if (sugestao != null)
                  Text('${formatarReaisCurto(sugestao)} por mês', style: Texto.detalheForte.copyWith(color: c.tinta))
                else if (p.concluida)
                  Text('conseguiram', style: Texto.detalheForte.copyWith(color: c.receita)),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Bloco do Início: as duas metas mais atrasadas (menor progresso primeiro) e o atalho para criar.
class BlocoMetasNoInicio extends StatelessWidget {
  const BlocoMetasNoInicio({super.key});

  @override
  Widget build(BuildContext context) {
    final estado = Escopo.de(context);
    final hoje = DateTime.now();
    final metas = estado.metasVisiveis.where((m) => m.guardado < m.alvo).toList()
      ..sort((a, b) => (a.guardado / a.alvo).compareTo(b.guardado / b.alvo));
    final todas = estado.metasVisiveis;
    if (todas.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TituloSecao('Metas', acao: TextButton(onPressed: () => abrirNovaMeta(context), child: const Text('Criar meta'))),
        const Vazio('Guarde para uma viagem, a reserva de emergência ou uma compra grande.'),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TituloSecao('Metas', acao: TextButton(onPressed: () => abrirMetas(context), child: const Text('Ver todas'))),
      for (final m in (metas.isEmpty ? todas : metas).take(2)) LinhaMeta(meta: m, hoje: hoje),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Uma meta
// ---------------------------------------------------------------------------

Future<void> abrirMeta(BuildContext context, String id) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PaginaMeta(metaId: id)));

class PaginaMeta extends StatefulWidget {
  const PaginaMeta({super.key, required this.metaId});

  final String metaId;

  @override
  State<PaginaMeta> createState() => _PaginaMetaState();
}

class _PaginaMetaState extends State<PaginaMeta> {
  Future<List<MovimentoMeta>>? _movimentos;
  int? _versao;

  Future<void> _mover(Meta meta, {required bool retirar}) async {
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FolhaMovimento(meta: meta, retirar: retirar),
    );
    if (msg != null && mounted) avisar(context, msg);
  }

  Future<void> _apagar(Meta meta) async {
    final estado = Escopo.ler(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Apagar "${meta.nome}"?'),
        content: Text(meta.guardado > 0
            ? 'Os ${formatarReais(meta.guardado)} guardados voltam a contar como livres. Isso não pode ser desfeito.'
            : 'Isso não pode ser desfeito.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await estado.repo.apagarMeta(meta.id);
      await estado.recarregar();
      if (mounted) Navigator.pop(context);
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final meta = estado.metas.where((m) => m.id == widget.metaId).firstOrNull;
    if (meta == null) {
      return Scaffold(appBar: AppBar(), body: const Vazio('Esta meta não existe mais.'));
    }
    if (_versao != estado.versao) {
      _versao = estado.versao;
      _movimentos = estado.repo.movimentosDaMeta(meta.id);
    }
    final hoje = DateTime.now();
    final p = ProgressoMeta(meta.alvo, meta.guardado);
    final cor = corDaMeta(meta.icone);
    final sugestao = sugestaoPorMes(alvo: meta.alvo, guardado: meta.guardado, prazo: meta.prazo, hoje: hoje);
    final passou = prazoPassou(alvo: meta.alvo, guardado: meta.guardado, prazo: meta.prazo, hoje: hoje);
    final eu = estado.eu!;
    final podeMexer = meta.criadoPor == eu.id || meta.donoId == eu.id || eu.admin;

    return Scaffold(
      appBar: AppBar(title: Text(meta.nome, overflow: TextOverflow.ellipsis), actions: [
        if (podeMexer)
          PopupMenuButton<String>(
            tooltip: 'Mais opções',
            onSelected: (v) async {
              if (v == 'editar') {
                final msg = await Navigator.of(context)
                    .push<String>(MaterialPageRoute(builder: (_) => FormularioMeta(meta: meta)));
                if (msg != null && context.mounted) avisar(context, msg);
              } else {
                await _apagar(meta);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'editar', child: Text('Editar')),
              PopupMenuItem(value: 'apagar', child: Text('Apagar')),
            ],
          ),
      ]),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('guardado', style: Texto.detalhe.copyWith(color: c.lapis)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(formatarReais(meta.guardado), style: Texto.valor.copyWith(color: c.tinta)),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(value: p.fracao, minHeight: 10, color: cor, backgroundColor: c.linha),
            ),
            const SizedBox(height: 6),
            Text(
              p.concluida
                  ? 'Meta de ${formatarReais(meta.alvo)} concluída!'
                  : '${p.percentual}% de ${formatarReais(meta.alvo)} · faltam ${formatarReais(p.falta)}'
                      '${meta.prazo == null ? '' : ' · até ${rotuloPrazo(meta.prazo!, hoje: hoje)}'}',
              style: Texto.detalhe.copyWith(color: passou ? c.vermelho : c.lapis),
            ),
            Text(_quemVe(estado, meta), style: Texto.detalhe.copyWith(color: c.lapis)),
          ]),
        ),
        if (sugestao != null)
          FutureBuilder<List<MovimentoMeta>>(
            future: _movimentos,
            builder: (context, snap) {
              final esteMes = (snap.data ?? const <MovimentoMeta>[])
                  .where((m) => Mes.atual().contem(m.data))
                  .fold(0, (s, m) => s + m.valor);
              return Container(
                margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: c.caneta.withValues(alpha: .06), borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Guarde ${formatarReaisCurto(sugestao)} por mês', style: Texto.corpoForte.copyWith(color: c.tinta)),
                  const SizedBox(height: 4),
                  Text(
                    'Faltam ${mesesParaGuardar(meta.prazo!, hoje)} ${mesesParaGuardar(meta.prazo!, hoje) == 1 ? 'mês' : 'meses'}. '
                    '${snap.hasData ? (esteMes > 0 ? 'Este mês você já guardou ${formatarReaisCurto(esteMes)}.' : 'Neste ritmo você chega no prazo.') : ''}',
                    style: Texto.detalhe.copyWith(color: c.lapis),
                  ),
                ]),
              );
            },
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Row(children: [
            Expanded(child: FilledButton(onPressed: () => _mover(meta, retirar: false), child: const Text('Guardar'))),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: meta.guardado > 0 ? () => _mover(meta, retirar: true) : null,
                child: const Text('Retirar'),
              ),
            ),
          ]),
        ),
        const TituloSecao('Movimentos'),
        FutureBuilder<List<MovimentoMeta>>(
          future: _movimentos,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text('Não deu para carregar os movimentos.', style: Texto.corpo.copyWith(color: c.lapis)),
              );
            }
            final lista = snap.data!;
            if (lista.isEmpty) return const Vazio('Ninguém guardou nada ainda. Toque em "Guardar".');
            return Column(children: [
              for (final m in lista)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: Icon(m.valor > 0 ? Icons.savings_outlined : Icons.undo, color: m.valor > 0 ? c.receita : c.lapis),
                  title: Text(m.valor > 0 ? 'Guardei' : 'Retirei', style: Texto.corpo.copyWith(color: c.tinta)),
                  subtitle: Text('${rotuloDia(m.data)} · ${estado.nomeDe(m.membroId)}',
                      style: Texto.detalhe.copyWith(color: c.lapis)),
                  trailing: Text(
                    '${m.valor > 0 ? '+ ' : '− '}${formatarReais(m.valor.abs())}',
                    style: Texto.corpoForte.copyWith(color: m.valor > 0 ? c.receita : c.tinta),
                  ),
                ),
            ]);
          },
        ),
      ]),
    );
  }
}

/// Guardar ou retirar dinheiro da meta.
class _FolhaMovimento extends StatefulWidget {
  const _FolhaMovimento({required this.meta, required this.retirar});

  final Meta meta;
  final bool retirar;

  @override
  State<_FolhaMovimento> createState() => _FolhaMovimentoState();
}

class _FolhaMovimentoState extends State<_FolhaMovimento> {
  final _valor = TextEditingController();
  String? _conta;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _valor.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    final centavos = centavosDoTexto(_valor.text);
    if (centavos <= 0) {
      setState(() => _erro = 'Digite um valor maior que zero.');
      return;
    }
    if (widget.retirar && centavos > widget.meta.guardado) {
      setState(() => _erro = 'A meta só tem ${formatarReais(widget.meta.guardado)} guardados.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    final estado = Escopo.ler(context);
    try {
      await estado.repo.moverNaMeta(widget.meta.id, widget.retirar ? -centavos : centavos, contaId: _conta);
      await estado.recarregar();
      if (mounted) {
        Navigator.pop(context, widget.retirar ? '${formatarReais(centavos)} retirados da meta.' : '${formatarReais(centavos)} guardados na meta.');
      }
    } on ErroApp catch (e) {
      if (mounted) {
        setState(() {
          _salvando = false;
          _erro = e.mensagem;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final contas = estado.contasNaVisao.where((k) => !k.cartao).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.retirar ? 'Retirar da meta' : 'Guardar na meta', style: Texto.titulo.copyWith(color: c.tinta, fontSize: 22)),
          const SizedBox(height: 14),
          CampoValor(controller: _valor, rotulo: 'Valor', autofocus: true),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: _conta,
            decoration: InputDecoration(labelText: widget.retirar ? 'Volta para (opcional)' : 'Sai de (opcional)'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Nenhuma conta')),
              for (final k in contas) DropdownMenuItem(value: k.id, child: Text(k.nome)),
            ],
            onChanged: (v) => setState(() => _conta = v),
          ),
          const SizedBox(height: 6),
          Text(
            'O dinheiro continua na conta. A meta só separa esse valor: ele deixa de contar como livre na previsão do mês.',
            style: Texto.detalhe.copyWith(color: c.lapis),
          ),
          if (_erro != null) ...[
            const SizedBox(height: 8),
            Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _salvando ? null : _salvar,
            child: Text(widget.retirar ? 'Confirmar retirada' : 'Confirmar'),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Nova meta / editar
// ---------------------------------------------------------------------------

class FormularioMeta extends StatefulWidget {
  const FormularioMeta({super.key, this.meta});

  final Meta? meta;

  @override
  State<FormularioMeta> createState() => _FormularioMetaState();
}

class _FormularioMetaState extends State<FormularioMeta> {
  late final _nome = TextEditingController(text: widget.meta?.nome ?? '');
  late final _alvo = TextEditingController(
      text: widget.meta == null ? '' : formatarReais(widget.meta!.alvo, comSimbolo: false));
  late DateTime? _prazo = widget.meta?.prazo;
  late String _icone = widget.meta?.icone ?? 'savings';
  late bool _daFamilia = widget.meta?.daFamilia ?? true;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _nome.dispose();
    _alvo.dispose();
    super.dispose();
  }

  Future<void> _escolherPrazo() async {
    final hoje = DateTime.now();
    final hojeSemHora = DateTime(hoje.year, hoje.month, hoje.day);
    final sugerida = _prazo ?? DateTime(hoje.year, hoje.month + 6, 1);
    final d = await showDatePicker(
      context: context,
      // Meta com prazo vencido: o calendário abre em hoje
      initialDate: sugerida.isBefore(hojeSemHora) ? hojeSemHora : sugerida,
      firstDate: hojeSemHora,
      lastDate: DateTime(hoje.year + 30),
      helpText: 'Até quando?',
    );
    if (d != null) setState(() => _prazo = DateTime(d.year, d.month, d.day));
  }

  Future<void> _salvar() async {
    final nome = _nome.text.trim();
    final alvo = centavosDoTexto(_alvo.text);
    if (nome.isEmpty) {
      setState(() => _erro = 'Dê um nome para a meta.');
      return;
    }
    if (alvo <= 0) {
      setState(() => _erro = 'O valor da meta precisa ser maior que zero.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    final estado = Escopo.ler(context);
    try {
      await estado.repo.salvarMeta(
        id: widget.meta?.id,
        familiaId: estado.eu!.familiaId,
        nome: nome,
        alvo: alvo,
        prazo: _prazo,
        icone: _icone,
        daFamilia: _daFamilia,
      );
      await estado.recarregar();
      if (mounted) Navigator.pop(context, widget.meta == null ? 'Meta criada.' : 'Meta salva.');
    } on ErroApp catch (e) {
      if (mounted) {
        setState(() {
          _salvando = false;
          _erro = e.mensagem;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final hoje = DateTime.now();
    final alvo = centavosDoTexto(_alvo.text);
    final sugestao = sugestaoPorMes(alvo: alvo, guardado: widget.meta?.guardado ?? 0, prazo: _prazo, hoje: hoje);
    final editando = widget.meta != null;
    return Scaffold(
      appBar: AppBar(title: Text(editando ? 'Editar meta' : 'Nova meta')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        TextField(
          controller: _nome,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Nome', counterText: ''),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _alvo,
          keyboardType: TextInputType.number,
          inputFormatters: [FormatadorCentavos()],
          onChanged: (_) => setState(() {}),
          style: Texto.titulo.copyWith(color: c.caneta),
          decoration: const InputDecoration(labelText: 'Quanto você quer juntar', prefixText: 'R\$ ', hintText: '0,00'),
        ),
        const SizedBox(height: 14),
        InkWell(
          onTap: _escolherPrazo,
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: 'Até quando (opcional)',
              suffixIcon: _prazo == null
                  ? const Icon(Icons.calendar_month_outlined)
                  : IconButton(
                      tooltip: 'Tirar o prazo',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _prazo = null),
                    ),
            ),
            child: Text(_prazo == null ? 'Sem prazo' : rotuloPrazo(_prazo!, hoje: hoje), style: Texto.corpo.copyWith(color: c.tinta)),
          ),
        ),
        const SizedBox(height: 20),
        Text('Ícone', style: Texto.detalheForte.copyWith(color: c.lapis)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in iconesDeMeta.entries)
            IconButton(
              tooltip: e.key,
              isSelected: _icone == e.key,
              style: IconButton.styleFrom(
                backgroundColor: _icone == e.key ? corDaMeta(e.key).withValues(alpha: .18) : null,
                side: BorderSide(color: _icone == e.key ? c.caneta : c.linha, width: _icone == e.key ? 2 : 1.5),
              ),
              icon: Icon(e.value, color: corDaMeta(e.key)),
              onPressed: () => setState(() => _icone = e.key),
            ),
        ]),
        if (!editando) ...[
          const SizedBox(height: 20),
          Text('De quem é', style: Texto.detalheForte.copyWith(color: c.lapis)),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: true, label: Text('Da família')),
              ButtonSegment(value: false, label: Text('Só minha')),
            ],
            selected: {_daFamilia},
            onSelectionChanged: (s) => setState(() => _daFamilia = s.first),
          ),
          const SizedBox(height: 6),
          Text('Da família: todos veem e podem guardar. Só minha: só você vê.',
              style: Texto.detalhe.copyWith(color: c.lapis)),
        ],
        if (sugestao != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: c.caneta.withValues(alpha: .06), borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Para chegar lá', style: Texto.detalhe.copyWith(color: c.lapis)),
              Text('guarde ${formatarReaisCurto(sugestao)} por mês', style: Texto.corpoForte.copyWith(color: c.tinta)),
              Text(
                '${mesesParaGuardar(_prazo!, hoje)} ${mesesParaGuardar(_prazo!, hoje) == 1 ? 'mês' : 'meses'} até ${rotuloPrazo(_prazo!, hoje: hoje)}',
                style: Texto.detalhe.copyWith(color: c.lapis),
              ),
            ]),
          ),
        ],
        if (_erro != null) ...[
          const SizedBox(height: 12),
          Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _salvando ? null : _salvar,
          child: Text(editando ? 'Salvar' : 'Criar meta'),
        ),
      ]),
    );
  }
}
