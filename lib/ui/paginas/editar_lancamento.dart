import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../core/filtro.dart';
import '../../core/mes.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'comprovantes.dart';

Future<void> abrirLancamento(BuildContext context, Transacao t) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PaginaEditarLancamento(t: t)));

/// Ver e editar um lançamento. Só quem lançou ou um administrador edita.
class PaginaEditarLancamento extends StatefulWidget {
  const PaginaEditarLancamento({super.key, required this.t});

  final Transacao t;

  @override
  State<PaginaEditarLancamento> createState() => _PaginaEditarLancamentoState();
}

class _PaginaEditarLancamentoState extends State<PaginaEditarLancamento> {
  late final _valor = TextEditingController(text: formatarReais(widget.t.valor.abs(), comSimbolo: false));
  late final _descricao = TextEditingController(text: widget.t.descricao ?? '');
  late String? _categoria = widget.t.categoriaId;
  late String? _paraQuem = widget.t.paraQuemId;
  late DateTime _data = widget.t.data;
  late bool _daFamilia = widget.t.daFamilia;
  bool _salvando = false;

  @override
  void dispose() {
    _valor.dispose();
    _descricao.dispose();
    super.dispose();
  }

  Transacao _montar(int versao) => Transacao(
        id: widget.t.id,
        familiaId: widget.t.familiaId,
        contaId: widget.t.contaId,
        categoriaId: _categoria,
        autorId: widget.t.autorId,
        paraQuemId: _paraQuem,
        tipo: widget.t.tipo,
        valor: centavosDoTexto(_valor.text),
        data: _data,
        descricao: _descricao.text.trim().isEmpty ? null : _descricao.text.trim(),
        daFamilia: _daFamilia,
        versao: versao,
        contaDestinoId: widget.t.contaDestinoId,
        parcelaGrupo: widget.t.parcelaGrupo,
        parcelaNum: widget.t.parcelaNum,
        parcelaTotal: widget.t.parcelaTotal,
        recorrenteId: widget.t.recorrenteId,
        // Pagamento de fatura ainda na fila: não perde a fatura ao editar
        fatura: widget.t.fatura,
      );

  Future<void> _salvar() async {
    if (centavosDoTexto(_valor.text) == 0) {
      avisar(context, 'O valor precisa ser maior que zero.');
      return;
    }
    setState(() => _salvando = true);
    final estado = Escopo.ler(context);
    try {
      if (widget.t.pendente) {
        await estado.editarNaFila(_montar(1));
        if (mounted) Navigator.pop(context);
        return;
      }
      var r = await estado.repo.editarLancamento(_montar(widget.t.versao));
      if (!r.ok && mounted) {
        // Outra pessoa salvou antes: perguntar qual manter
        final manterMinha = await _perguntarConflito(r.atual);
        if (manterMinha == true) r = await estado.repo.editarLancamento(_montar(r.atual.versao));
      }
      await estado.recarregar();
      if (!mounted) return;
      Navigator.pop(context);
      avisar(context, r.ok ? 'Lançamento salvo.' : 'Ficou a versão que já estava salva.');
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<bool?> _perguntarConflito(Transacao salva) {
    final estado = Escopo.ler(context);
    final minha = _montar(salva.versao);
    String resumo(Transacao t) => [
          formatarReais(t.valor),
          estado.categoriasPorId[t.categoriaId]?.nome ?? 'Sem categoria',
          rotuloDia(t.data),
          estado.nomeDe(t.paraQuemId),
          if (t.descricao?.isNotEmpty == true) t.descricao!,
        ].join(' · ');
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final c = Cores.de(ctx);
        return AlertDialog(
          title: const Text('Alguém mudou este lançamento'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Enquanto você editava, outra pessoa da família salvou uma versão diferente.',
                style: Texto.corpo.copyWith(color: c.lapis)),
            const SizedBox(height: 16),
            Text('A sua', style: Texto.detalheForte.copyWith(color: c.tinta)),
            Text(resumo(minha), style: Texto.corpo.copyWith(color: c.caneta)),
            const SizedBox(height: 12),
            Text('A que está salva', style: Texto.detalheForte.copyWith(color: c.tinta)),
            Text(resumo(salva), style: Texto.corpo.copyWith(color: c.tinta)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Manter a salva')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Manter a minha')),
          ],
        );
      },
    );
  }

  Future<void> _apagar() async {
    final t = widget.t;
    final parcelas = t.parcelada && !t.pendente;
    // 1 = só este, 2 = todas as parcelas da compra
    final escolha = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(parcelas ? 'Apagar a parcela ou a compra toda?' : 'Apagar este lançamento?'),
        content: Text(parcelas
            ? 'Esta é a parcela ${t.rotuloParcela}. Apagar a compra toda tira todas as parcelas, dos meses passados e dos próximos. Não dá para desfazer.'
            : 'Ele sai do saldo e do orçamento. Não dá para desfazer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 0), child: const Text('Voltar')),
          if (parcelas) TextButton(onPressed: () => Navigator.pop(ctx, 2), child: Text('Todas as ${t.parcelaTotal} parcelas')),
          TextButton(onPressed: () => Navigator.pop(ctx, 1), child: Text(parcelas ? 'Só esta parcela' : 'Apagar')),
        ],
      ),
    );
    if (escolha == null || escolha == 0 || !mounted) return;
    final estado = Escopo.ler(context);
    try {
      if (t.pendente) {
        await estado.fila.remover(t.id);
      } else if (escolha == 2) {
        await estado.repo.apagarParcelas(t.parcelaGrupo!);
        await estado.recarregar();
      } else {
        await estado.repo.apagarLancamento(t.id);
        await estado.recarregar();
      }
      if (!mounted) return;
      Navigator.pop(context);
      avisar(context, escolha == 2 ? 'Compra parcelada apagada.' : 'Lançamento apagado.');
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final t = widget.t;
    final pode = estado.eu != null && podeEditar(t, estado.eu!);
    final ajuste = t.tipo == TipoTransacao.ajuste;
    final transf = t.tipo == TipoTransacao.transferencia;
    final simples = ajuste || transf;
    final editavel = pode && !ajuste;
    final categorias = estado.categorias.where((k) => k.receita == (t.tipo == TipoTransacao.receita)).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(ajuste ? 'Ajuste de saldo' : transf ? 'Transferência' : 'Lançamento'),
        actions: [
          if (pode) IconButton(tooltip: 'Apagar', icon: Icon(Icons.delete_outline, color: c.vermelho), onPressed: _apagar),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        Text(
          [
            if (transf)
              '${estado.contasPorId[t.contaId]?.nome ?? 'Conta privada'} → ${estado.contasPorId[t.contaDestinoId]?.nome ?? 'Conta privada'}'
            else
              estado.contasPorId[t.contaId]?.nome ?? 'Conta privada',
            if (t.parcelada) 'parcela ${t.rotuloParcela}',
            if (t.recorrenteId != null) 'gasto fixo',
            'lançado por ${estado.nomeDe(t.autorId)}',
            if (t.pendente) 'esperando internet',
          ].join(' · '),
          style: Texto.detalhe.copyWith(color: c.lapis),
        ),
        const SizedBox(height: 16),
        if (!editavel) ...[
          Valor(t, estilo: Texto.valor),
          const SizedBox(height: 12),
          Text(
            [
              if (!simples) estado.categoriasPorId[t.categoriaId]?.nome ?? 'Sem categoria',
              rotuloDia(t.data),
              if (!simples) 'para ${estado.nomeDe(t.paraQuemId)}',
            ].join(' · '),
            style: Texto.corpo.copyWith(color: c.tinta),
          ),
          if (t.descricao?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text(t.descricao!, style: Texto.corpo.copyWith(color: c.lapis)),
          ],
          if (!pode) ...[
            const SizedBox(height: 24),
            Text('Só quem lançou ou um administrador pode mudar.', style: Texto.detalhe.copyWith(color: c.lapis)),
          ],
        ] else ...[
          CampoValor(controller: _valor, rotulo: 'Valor'),
          if (!transf) ...[
          const SizedBox(height: 14),
          DropdownButtonFormField<String?>(
            initialValue: categorias.any((k) => k.id == _categoria) ? _categoria : null,
            decoration: const InputDecoration(labelText: 'Categoria'),
            items: [for (final k in categorias) DropdownMenuItem(value: k.id, child: Text(k.nome))],
            onChanged: (v) => setState(() => _categoria = v),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String?>(
            initialValue: _paraQuem,
            decoration: const InputDecoration(labelText: 'Para quem foi'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Casa (todos)')),
              for (final m in estado.membros) DropdownMenuItem(value: m.id, child: Text(m.apelido)),
            ],
            onChanged: estado.eu!.papel == Papel.dependente ? null : (v) => setState(() => _paraQuem = v),
          ),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), alignment: Alignment.centerLeft),
            icon: const Icon(Icons.event_outlined),
            label: Text('Data: ${rotuloDia(_data)}'),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _data,
                firstDate: DateTime(2020),
                lastDate: DateTime.now().add(const Duration(days: 366)),
              );
              if (d != null) setState(() => _data = d);
            },
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _descricao,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Descrição (opcional)'),
          ),
          if (!transf && estado.contasPorId[t.contaId]?.daFamilia == false)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _daFamilia,
              onChanged: (v) => setState(() => _daFamilia = v),
              title: const Text('Gasto da casa'),
              subtitle: const Text('Entra no orçamento da família'),
            ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _salvando ? null : _salvar, child: const Text('Salvar')),
        ],
        if (!simples) SecaoComprovantes(t: t, podeMexer: pode),
      ]),
    );
  }
}
