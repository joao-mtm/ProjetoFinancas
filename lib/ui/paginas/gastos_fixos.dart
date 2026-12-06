import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../core/filtro.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../../estado.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';

Future<void> abrirGastosFixos(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaGastosFixos()));

/// Aluguel, internet, assinaturas: cadastrados uma vez, lançados todo mês com um toque no Início.
class PaginaGastosFixos extends StatelessWidget {
  const PaginaGastosFixos({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final podeLancar = estado.contasParaLancarAgora.map((k) => k.id).toSet();
    final lista = [...estado.recorrentes]..sort((a, b) => a.dia.compareTo(b.dia));

    return Scaffold(
      appBar: AppBar(title: const Text('Gastos fixos')),
      floatingActionButton: estado.contasParaLancarAgora.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _editar(context, estado, null),
              icon: const Icon(Icons.add),
              label: const Text('Novo gasto fixo'),
            ),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Text(
            'Cadastre o que se repete todo mês. No começo do mês o Início mostra o que falta lançar.',
            style: Texto.detalhe.copyWith(color: c.lapis),
          ),
        ),
        if (lista.isEmpty) const Vazio('Nenhum gasto fixo ainda. Toque em "Novo gasto fixo" para cadastrar o aluguel, a internet ou uma assinatura.'),
        for (final r in lista)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: SeloCategoria(categoria: estado.categoriasPorId[r.categoriaId]),
            title: Text(
              r.descricao,
              style: Texto.corpo.copyWith(color: r.ativo ? c.tinta : c.lapis),
            ),
            subtitle: Text(
              [
                'todo dia ${r.dia}',
                estado.contasPorId[r.contaId]?.nome ?? 'Conta privada',
                if (!r.ativo) 'pausado',
              ].join(' · '),
              style: Texto.detalhe.copyWith(color: c.lapis),
            ),
            trailing: Text(
              formatarReais(r.tipo == TipoTransacao.receita ? r.valor : -r.valor),
              style: Texto.corpoForte.copyWith(color: r.tipo == TipoTransacao.receita ? c.receita : c.tinta),
            ),
            onTap: podeLancar.contains(r.contaId) ? () => _editar(context, estado, r) : null,
          ),
        const SizedBox(height: 100),
      ]),
    );
  }

  Future<void> _editar(BuildContext context, EstadoApp estado, Recorrente? r) async {
    final msg = await showDialog<String>(context: context, builder: (_) => _DialogoGastoFixo(estado: estado, r: r));
    if (msg != null && context.mounted) avisar(context, msg);
  }
}

class _DialogoGastoFixo extends StatefulWidget {
  const _DialogoGastoFixo({required this.estado, this.r});

  final EstadoApp estado;
  final Recorrente? r;

  @override
  State<_DialogoGastoFixo> createState() => _DialogoGastoFixoState();
}

class _DialogoGastoFixoState extends State<_DialogoGastoFixo> {
  late final _descricao = TextEditingController(text: widget.r?.descricao ?? '');
  late final _valor = TextEditingController(text: widget.r == null ? '' : formatarReais(widget.r!.valor, comSimbolo: false));
  late TipoTransacao _tipo = widget.r?.tipo ?? TipoTransacao.despesa;
  late String _conta = widget.r?.contaId ?? widget.estado.contasParaLancarAgora.first.id;
  late String? _categoria = widget.r?.categoriaId;
  late String? _paraQuem = widget.r == null
      ? paraQuemPadrao(widget.estado.contasParaLancarAgora.first)
      : widget.r!.paraQuemId;
  late int _dia = widget.r?.dia ?? DateTime.now().day;
  late bool _ativo = widget.r?.ativo ?? true;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _descricao.dispose();
    _valor.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    if (_descricao.text.trim().isEmpty) {
      setState(() => _erro = 'Dê um nome, por exemplo "Aluguel".');
      return;
    }
    if (centavosDoTexto(_valor.text) == 0) {
      setState(() => _erro = 'O valor precisa ser maior que zero.');
      return;
    }
    setState(() => _salvando = true);
    final e = widget.estado;
    try {
      await e.repo.salvarRecorrente(
        id: widget.r?.id,
        contaId: _conta,
        categoriaId: _categoria,
        paraQuemId: _paraQuem,
        tipo: _tipo,
        valor: centavosDoTexto(_valor.text),
        dia: _dia,
        descricao: _descricao.text,
        ativo: _ativo,
      );
      await e.recarregar();
      if (mounted) Navigator.pop(context, widget.r == null ? 'Gasto fixo criado.' : 'Gasto fixo salvo.');
    } on ErroApp catch (x) {
      if (mounted) {
        setState(() {
          _erro = x.mensagem;
          _salvando = false;
        });
      }
    }
  }

  Future<void> _apagar() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apagar este gasto fixo?'),
        content: const Text('Os lançamentos que ele já fez continuam no extrato.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _salvando = true);
    try {
      await widget.estado.repo.apagarRecorrente(widget.r!.id);
      await widget.estado.recarregar();
      if (mounted) Navigator.pop(context, 'Gasto fixo apagado.');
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
    final e = widget.estado;
    final contas = e.contasParaLancarAgora;
    final categorias = e.categorias.where((k) => k.receita == (_tipo == TipoTransacao.receita)).toList();
    return AlertDialog(
      title: Text(widget.r == null ? 'Novo gasto fixo' : 'Gasto fixo'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SegmentedButton<TipoTransacao>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: TipoTransacao.despesa, label: Text('Gasto')),
              ButtonSegment(value: TipoTransacao.receita, label: Text('Entrada')),
            ],
            selected: {_tipo},
            onSelectionChanged: (s) => setState(() {
              _tipo = s.first;
              _categoria = null;
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descricao,
            autofocus: widget.r == null,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nome', hintText: 'Aluguel, internet, academia', counterText: ''),
          ),
          const SizedBox(height: 12),
          CampoValor(controller: _valor, rotulo: 'Valor'),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _dia,
            decoration: const InputDecoration(labelText: 'Dia do mês'),
            items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('Dia $d'))],
            onChanged: (v) => setState(() => _dia = v ?? 1),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: contas.any((k) => k.id == _conta) ? _conta : null,
            decoration: const InputDecoration(labelText: 'Conta'),
            items: [for (final k in contas) DropdownMenuItem(value: k.id, child: Text(k.nome))],
            onChanged: (id) => setState(() {
              _conta = id!;
              _paraQuem = paraQuemPadrao(contas.firstWhere((k) => k.id == id));
            }),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: categorias.any((k) => k.id == _categoria) ? _categoria : null,
            decoration: const InputDecoration(labelText: 'Categoria'),
            items: [for (final k in categorias) DropdownMenuItem(value: k.id, child: Text(k.nome))],
            onChanged: (v) => setState(() => _categoria = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: _paraQuem,
            decoration: const InputDecoration(labelText: 'Para quem'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Casa (todos)')),
              for (final m in e.membros) DropdownMenuItem(value: m.id, child: Text(m.apelido)),
            ],
            onChanged: e.eu!.papel == Papel.dependente ? null : (v) => setState(() => _paraQuem = v),
          ),
          if (widget.r != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _ativo,
              onChanged: (v) => setState(() => _ativo = v),
              title: const Text('Ativo'),
              subtitle: const Text('Desligue para pausar sem apagar'),
            ),
          if (_erro != null) ...[
            const SizedBox(height: 10),
            Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
          ],
        ]),
      ),
      actions: [
        if (widget.r != null)
          TextButton(
            onPressed: _salvando ? null : _apagar,
            child: Text('Apagar', style: TextStyle(color: c.vermelho)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        TextButton(onPressed: _salvando ? null : _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
