import 'package:material_ui/material_ui.dart';

import '../../core/busca.dart';
import '../../core/dinheiro.dart';
import '../../core/mes.dart';
import '../../data/modelos.dart';
import '../../estado.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'editar_lancamento.dart';

/// Lançamentos do mês, agrupados por dia, com busca e filtros.
class PaginaLancamentos extends StatefulWidget {
  const PaginaLancamentos({super.key});

  @override
  State<PaginaLancamentos> createState() => _PaginaLancamentosState();
}

/// Tipos do filtro: gastos, entradas ou transferências.
enum _Tipo { gastos, entradas, transferencias }

class _PaginaLancamentosState extends State<PaginaLancamentos> {
  final _busca = TextEditingController();
  _Tipo? _tipo;
  String? _categoria;
  // '' = Casa (todos); null = qualquer pessoa
  String? _pessoa;
  bool _buscando = false;

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  bool get _filtrando => _busca.text.trim().isNotEmpty || _tipo != null || _categoria != null || _pessoa != null;

  void _limpar() => setState(() {
        _busca.clear();
        _tipo = null;
        _categoria = null;
        _pessoa = null;
      });

  bool _passa(Transacao t, EstadoApp estado) {
    switch (_tipo) {
      case _Tipo.gastos:
        if (t.tipo != TipoTransacao.despesa) return false;
      case _Tipo.entradas:
        if (t.tipo != TipoTransacao.receita) return false;
      case _Tipo.transferencias:
        if (t.tipo != TipoTransacao.transferencia) return false;
      case null:
        break;
    }
    if (_categoria != null && t.categoriaId != _categoria) return false;
    if (_pessoa != null && (t.paraQuemId ?? '') != _pessoa) return false;
    return combinaBusca(_busca.text, [
      t.descricao,
      estado.categoriasPorId[t.categoriaId]?.nome,
      estado.detalheDe(t),
      formatarReais(t.valor),
      if (t.tipo == TipoTransacao.transferencia) 'transferência',
      if (t.tipo == TipoTransacao.ajuste) 'ajuste de saldo',
    ]);
  }

  Future<void> _escolherCategoria(EstadoApp estado) async {
    final c = Cores.de(context);
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
          child: ListView(shrinkWrap: true, children: [
            ListTile(
              leading: const Icon(Icons.clear_all),
              title: const Text('Todas as categorias'),
              onTap: () => Navigator.pop(ctx, ''),
            ),
            for (final k in estado.todasCategorias.where((k) => !k.arquivada || k.id == _categoria))
              ListTile(
                leading: SeloCategoria(categoria: k, tamanho: 32),
                title: Text(k.nome, style: Texto.corpo.copyWith(color: c.tinta)),
                subtitle: k.receita ? Text('entrada', style: Texto.detalhe.copyWith(color: c.lapis)) : null,
                selected: k.id == _categoria,
                onTap: () => Navigator.pop(ctx, k.id),
              ),
          ]),
        ),
      ),
    );
    if (r == null) return;
    setState(() => _categoria = r.isEmpty ? null : r);
  }

  Future<void> _escolherPessoa(EstadoApp estado) async {
    final r = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: const Text('Qualquer pessoa'), onTap: () => Navigator.pop(ctx, '*')),
          ListTile(title: const Text('Casa (todos)'), selected: _pessoa == '', onTap: () => Navigator.pop(ctx, '')),
          for (final m in estado.membros)
            ListTile(title: Text(m.apelido), selected: _pessoa == m.id, onTap: () => Navigator.pop(ctx, m.id)),
        ]),
      ),
    );
    if (r == null) return;
    setState(() => _pessoa = r == '*' ? null : r);
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final todos = estado.lancamentosVisiveis;
    final lista = _filtrando ? todos.where((t) => _passa(t, estado)).toList() : todos;

    final grupos = <DateTime, List<Transacao>>{};
    for (final t in lista) {
      grupos.putIfAbsent(t.data, () => []).add(t);
    }
    final gastos = lista.where((t) => t.tipo == TipoTransacao.despesa).fold(0, (s, t) => s + t.valor);
    final entradas = lista.where((t) => t.tipo == TipoTransacao.receita).fold(0, (s, t) => s + t.valor);
    final nomeCategoria = estado.categoriasPorId[_categoria]?.nome;
    final nomePessoa = _pessoa == null ? null : (_pessoa!.isEmpty ? 'Casa' : estado.nomeDe(_pessoa));

    return Scaffold(
      appBar: AppBar(
        title: _buscando
            ? TextField(
                controller: _busca,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Buscar no extrato',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                ),
              )
            : const Text('Extrato'),
        actions: [
          IconButton(
            tooltip: _buscando ? 'Fechar busca' : 'Buscar',
            icon: Icon(_buscando ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              if (_buscando) _busca.clear();
              _buscando = !_buscando;
            }),
          ),
          if (!_buscando) SeletorMes(mes: estado.mes, onMudar: estado.mudarMes),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: estado.recarregar,
        child: ListView(children: [
          // Filtros rápidos
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              for (final (tipo, rotulo) in const [
                (_Tipo.gastos, 'Gastos'),
                (_Tipo.entradas, 'Entradas'),
                (_Tipo.transferencias, 'Transferências'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(rotulo),
                    selected: _tipo == tipo,
                    onSelected: (v) => setState(() => _tipo = v ? tipo : null),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  avatar: nomeCategoria == null ? const Icon(Icons.category_outlined, size: 18) : null,
                  label: Text(nomeCategoria ?? 'Categoria'),
                  selected: _categoria != null,
                  onSelected: (_) => _escolherCategoria(estado),
                ),
              ),
              if (estado.membros.length > 1)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    avatar: nomePessoa == null ? const Icon(Icons.person_outline, size: 18) : null,
                    label: Text(nomePessoa == null ? 'Pessoa' : 'Para $nomePessoa'),
                    selected: _pessoa != null,
                    onSelected: (_) => _escolherPessoa(estado),
                  ),
                ),
            ]),
          ),
          if (_filtrando)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(children: [
                Expanded(
                  child: Text(
                    [
                      lista.length == 1 ? '1 lançamento' : '${lista.length} lançamentos',
                      if (gastos > 0) 'gastos ${formatarReais(gastos)}',
                      if (entradas > 0) 'entradas ${formatarReais(entradas)}',
                    ].join(' · '),
                    style: Texto.detalhe.copyWith(color: c.lapis),
                  ),
                ),
                TextButton(onPressed: _limpar, child: const Text('Limpar filtros')),
              ]),
            ),
          if (todos.isEmpty)
            Vazio('Nada lançado em ${estado.mes.rotulo()}. Toque no + para lançar o primeiro gasto.')
          else if (lista.isEmpty)
            Vazio('Nenhum lançamento de ${estado.mes.rotulo()} com esses filtros.'),
          for (final e in grupos.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
              child: Text(rotuloDia(e.key), style: Texto.detalheForte.copyWith(color: c.lapis)),
            ),
            for (final t in e.value)
              LinhaLancamento(
                t: t,
                categoria: estado.categoriasPorId[t.categoriaId],
                detalhe: estado.detalheDe(t),
                comAnexo: estado.comComprovante.contains(t.id),
                onTap: () => abrirLancamento(context, t),
              ),
          ],
          const SizedBox(height: 120),
        ]),
      ),
    );
  }
}
