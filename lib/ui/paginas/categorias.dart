import 'package:material_ui/material_ui.dart';

import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../../estado.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';

Future<void> abrirCategorias(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaCategorias()));

/// Criar, renomear e arquivar categorias. Só administradores mexem.
class PaginaCategorias extends StatelessWidget {
  const PaginaCategorias({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final admin = estado.eu!.admin;
    final gastos = estado.categorias.where((k) => !k.receita).toList();
    final entradas = estado.categorias.where((k) => k.receita).toList();

    Widget linha(Categoria k) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: SeloCategoria(categoria: k),
          title: Text(k.nome, style: Texto.corpo.copyWith(color: c.tinta)),
          trailing: admin ? Icon(Icons.edit_outlined, size: 20, color: c.lapis) : null,
          onTap: admin ? () => _editar(context, estado, k, k.receita) : null,
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Categorias')),
      body: ListView(children: [
        if (!admin)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text('Só um administrador da família muda as categorias.',
                style: Texto.detalhe.copyWith(color: c.lapis)),
          ),
        TituloSecao(
          'Gastos',
          acao: admin
              ? TextButton(onPressed: () => _editar(context, estado, null, false), child: const Text('Nova'))
              : null,
        ),
        for (final k in gastos) linha(k),
        TituloSecao(
          'Entradas',
          acao: admin
              ? TextButton(onPressed: () => _editar(context, estado, null, true), child: const Text('Nova'))
              : null,
        ),
        for (final k in entradas) linha(k),
        const SizedBox(height: 40),
      ]),
    );
  }

  Future<void> _editar(BuildContext context, EstadoApp estado, Categoria? k, bool receita) async {
    final msg = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoCategoria(estado: estado, k: k, receita: receita),
    );
    if (msg != null && context.mounted) avisar(context, msg);
  }
}

class _DialogoCategoria extends StatefulWidget {
  const _DialogoCategoria({required this.estado, required this.k, required this.receita});

  final EstadoApp estado;
  final Categoria? k;
  final bool receita;

  @override
  State<_DialogoCategoria> createState() => _DialogoCategoriaState();
}

class _DialogoCategoriaState extends State<_DialogoCategoria> {
  late final _nome = TextEditingController(text: widget.k?.nome ?? '');
  late String _icone = widget.k?.icone ?? 'outros';
  late String _cor = widget.k == null ? coresDeCategoria.first : hexDeCor(widget.k!.cor);
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() => _erro = 'Dê um nome para a categoria.');
      return;
    }
    final e = widget.estado;
    final repetida = e.categorias.any(
        (x) => x.id != widget.k?.id && x.receita == widget.receita && x.nome.toLowerCase() == nome.toLowerCase());
    if (repetida) {
      setState(() => _erro = 'Já existe uma categoria com esse nome.');
      return;
    }
    setState(() => _salvando = true);
    try {
      final ordem = e.todasCategorias.fold(0, (m, x) => x.ordem > m ? x.ordem : m) + 1;
      await e.repo.salvarCategoria(
        id: widget.k?.id,
        familiaId: e.eu!.familiaId,
        nome: nome,
        receita: widget.receita,
        icone: _icone,
        cor: _cor,
        ordem: ordem,
      );
      await e.recarregar();
      if (mounted) Navigator.pop(context, widget.k == null ? 'Categoria criada.' : 'Categoria salva.');
    } on ErroApp catch (x) {
      if (mounted) {
        setState(() {
          _erro = x.mensagem;
          _salvando = false;
        });
      }
    }
  }

  Future<void> _arquivar() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Arquivar ${widget.k!.nome}?'),
        content: const Text(
            'Ela some da lista de lançar e do orçamento. Os lançamentos antigos continuam com ela no extrato.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Arquivar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _salvando = true);
    try {
      await widget.estado.repo.arquivarCategoria(widget.k!.id);
      await widget.estado.recarregar();
      if (mounted) Navigator.pop(context, 'Categoria arquivada.');
    } on ErroApp catch (x) {
      if (mounted) {
        setState(() {
          _erro = x.mensagem;
          _salvando = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final cor = corDeHex(_cor);
    return AlertDialog(
      title: Text(widget.k == null ? (widget.receita ? 'Nova categoria de entrada' : 'Nova categoria de gasto') : 'Categoria'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: cor.withValues(alpha: .14), shape: BoxShape.circle),
              child: Icon(iconeDaCategoria(_icone), color: cor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _nome,
                autofocus: widget.k == null,
                maxLength: 30,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nome', counterText: ''),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          Text('Ícone', style: Texto.detalheForte.copyWith(color: c.lapis)),
          const SizedBox(height: 6),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final i in iconesDeCategoria)
              IconButton(
                tooltip: i,
                isSelected: i == _icone,
                style: IconButton.styleFrom(
                  backgroundColor: i == _icone ? cor.withValues(alpha: .18) : null,
                ),
                icon: Icon(iconeDaCategoria(i), size: 22, color: i == _icone ? cor : c.lapis),
                onPressed: () => setState(() => _icone = i),
              ),
          ]),
          const SizedBox(height: 12),
          Text('Cor', style: Texto.detalheForte.copyWith(color: c.lapis)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final h in coresDeCategoria)
              Semantics(
                button: true,
                selected: h == _cor,
                label: 'Cor $h',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => _cor = h),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: corDeHex(h),
                      shape: BoxShape.circle,
                      border: h == _cor ? Border.all(color: c.tinta, width: 3) : null,
                    ),
                  ),
                ),
              ),
          ]),
          if (_erro != null) ...[
            const SizedBox(height: 10),
            Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
          ],
        ]),
      ),
      actions: [
        if (widget.k != null)
          TextButton(
            onPressed: _salvando ? null : _arquivar,
            child: Text('Arquivar', style: TextStyle(color: c.vermelho)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        TextButton(onPressed: _salvando ? null : _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
