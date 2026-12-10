import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/dinheiro.dart';
import '../../core/fatura.dart';
import '../../core/mes.dart';
import '../../data/modelos.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'editar_conta.dart';
import 'editar_lancamento.dart';

Future<void> abrirFatura(BuildContext context, Conta cartao, {Mes? mes}) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => PaginaFatura(cartao: cartao, mesInicial: mes)));

/// "5 de janeiro"
String diaPorExtenso(DateTime d) => '${d.day} de ${nomesDosMeses[d.month - 1]}';

/// Texto da situação: "aberta · fecha 28/12", "vence em 3 dias", "paga em 10/12".
String rotuloSituacao(Fatura f, DateTime hoje, {bool curto = false}) {
  final dias = f.diasParaVencer(hoje);
  final quando = switch (dias) {
    0 => 'vence hoje',
    1 => 'vence amanhã',
    _ => 'vence em $dias dias',
  };
  return switch (f.situacao(hoje)) {
    SituacaoFatura.aberta => curto ? 'aberta' : 'aberta · fecha ${diaMes(f.fecha)}',
    SituacaoFatura.fechada => curto ? quando : 'fechada · $quando',
    SituacaoFatura.vencida => dias == -1 ? 'venceu ontem' : 'venceu há ${-dias} dias',
    SituacaoFatura.paga => f.total <= 0
        ? 'nada a pagar'
        : (f.pagaEm == null ? 'paga' : 'paga em ${diaMes(f.pagaEm!)}'),
  };
}

/// Etiqueta colorida da situação da fatura.
class ChipFatura extends StatelessWidget {
  const ChipFatura({super.key, required this.fatura, required this.hoje, this.curto = false});

  final Fatura fatura;
  final DateTime hoje;
  final bool curto;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final cor = switch (fatura.situacao(hoje)) {
      SituacaoFatura.aberta => c.caneta,
      SituacaoFatura.paga => c.receita,
      _ => c.vermelho,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: cor.withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
      child: Text(rotuloSituacao(fatura, hoje, curto: curto),
          style: Texto.detalheForte.copyWith(color: cor, fontSize: 12)),
    );
  }
}

/// A fatura do cartão: total, situação, limite, pagar e as compras.
class PaginaFatura extends StatefulWidget {
  const PaginaFatura({super.key, required this.cartao, this.mesInicial});

  final Conta cartao;
  final Mes? mesInicial;

  @override
  State<PaginaFatura> createState() => _PaginaFaturaState();
}

class _PaginaFaturaState extends State<PaginaFatura> {
  Mes? _mes;
  bool _porCategoria = false;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final eu = estado.eu!;
    // A conta pode ter mudado (dias, limite, nome) desde que a tela abriu
    final cartao = estado.contasPorId[widget.cartao.id] ?? widget.cartao;
    final hoje = DateTime.now();

    if (!cartao.temFatura) {
      return Scaffold(
        appBar: AppBar(title: Text(cartao.nome)),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Text('Falta dizer quando a fatura fecha e vence.', style: Texto.corpo.copyWith(color: c.tinta)),
          const SizedBox(height: 6),
          Text('Com os dias preenchidos, as compras já lançadas entram nas faturas certas.',
              style: Texto.detalhe.copyWith(color: c.lapis)),
          const SizedBox(height: 20),
          if (podeEditarConta(cartao, eu))
            FilledButton(onPressed: () => abrirEditarConta(context, cartao), child: const Text('Preencher os dias')),
        ]),
      );
    }

    final faturas = estado.faturasDe(cartao, hoje: hoje);
    final padrao = faturaEmDestaque(faturas, hoje)!.mes;
    var i = faturas.indexWhere((f) => f.mes == (_mes ?? widget.mesInicial ?? padrao));
    if (i < 0) i = faturas.indexWhere((f) => f.mes == padrao);
    final f = faturas[i];
    final situacao = f.situacao(hoje);
    final atual = faturaDaCompra(hoje, cartao.diaFechamento!, cartao.diaVencimento!);
    final futuras = faturas.where((x) => x.mes.compareTo(atual) > 0).fold(0, (s, x) => s + x.total);
    final saldo = estado.saldoDe(cartao);
    final podePagar = podeLancarNaConta(cartao, eu) && f.falta > 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(cartao.nome),
        actions: [
          if (podeEditarConta(cartao, eu))
            IconButton(tooltip: 'Editar cartão', icon: const Icon(Icons.edit_outlined), onPressed: () => abrirEditarConta(context, cartao)),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(children: [
        // ‹ fatura de janeiro ›
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
            tooltip: 'Fatura anterior',
            onPressed: i == 0 ? null : () => setState(() => _mes = faturas[i - 1].mes),
            icon: Icon(Icons.chevron_left, color: i == 0 ? c.linha : c.tinta),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 170),
            child: Text('fatura de ${rotuloFatura(f.mes, hoje: hoje)}',
                textAlign: TextAlign.center, style: Texto.corpoForte.copyWith(color: c.tinta)),
          ),
          IconButton(
            tooltip: 'Próxima fatura',
            onPressed: i == faturas.length - 1 ? null : () => setState(() => _mes = faturas[i + 1].mes),
            icon: Icon(Icons.chevron_right, color: i == faturas.length - 1 ? c.linha : c.tinta),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ChipFatura(fatura: f, hoje: hoje),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(formatarReais(f.total), style: Texto.valor.copyWith(color: c.tinta)),
            ),
            const SizedBox(height: 2),
            Text(
              situacao == SituacaoFatura.aberta
                  ? 'vence ${diaPorExtenso(f.vence)} · ainda pode entrar compra'
                  : 'vence ${diaPorExtenso(f.vence)}',
              style: Texto.detalhe.copyWith(color: c.lapis),
            ),
            if (f.pago > 0 && f.falta > 0)
              Text('pago ${formatarReais(f.pago)} · falta ${formatarReais(f.falta)}',
                  style: Texto.detalheForte.copyWith(color: c.tinta)),
            if (cartao.limite != null) ...[
              const SizedBox(height: 18),
              Text('Limite', style: Texto.detalheForte.copyWith(color: c.tinta)),
              const SizedBox(height: 6),
              MarcaTexto(gasto: limiteUsado(saldo), limite: cartao.limite),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: Text('usado ${formatarReais(limiteUsado(saldo))}', style: Texto.detalhe.copyWith(color: c.lapis)),
                ),
                Text('livre ${formatarReais(limiteLivre(cartao.limite!, saldo))}',
                    style: Texto.detalheForte.copyWith(color: limiteLivre(cartao.limite!, saldo) < 0 ? c.vermelho : c.tinta)),
              ]),
              if (futuras > 0)
                Text('inclui ${formatarReais(futuras)} de parcelas das próximas faturas',
                    style: Texto.detalhe.copyWith(color: c.lapis)),
            ],
            if (podePagar) ...[
              const SizedBox(height: 18),
              situacao == SituacaoFatura.aberta
                  ? OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      onPressed: () => _pagar(cartao, f),
                      child: const Text('Pagar fatura'),
                    )
                  : FilledButton(onPressed: () => _pagar(cartao, f), child: const Text('Pagar fatura')),
            ],
          ]),
        ),
        TituloSecao(
          f.compras.length == 1 ? '1 compra' : '${f.compras.length} compras',
          acao: f.compras.isEmpty
              ? null
              : TextButton(
                  onPressed: () => setState(() => _porCategoria = !_porCategoria),
                  child: Text(_porCategoria ? 'Por dia' : 'Por categoria'),
                ),
        ),
        if (f.compras.isEmpty) const Vazio('Nenhuma compra nesta fatura.'),
        if (_porCategoria) ..._porCategoriaLista(f) else ..._porDia(f),
        if (f.pagamentos.isNotEmpty) ...[
          const TituloSecao('Pagamentos'),
          for (final t in f.pagamentos)
            LinhaLancamento(
              t: t,
              categoria: null,
              detalhe: '${rotuloDia(t.data)} · de ${estado.contasPorId[t.contaId]?.nome ?? 'conta privada'}',
              onTap: () => abrirLancamento(context, t),
            ),
        ],
        const SizedBox(height: 40),
      ]),
    );
  }

  List<Widget> _porDia(Fatura f) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final itens = <Widget>[];
    DateTime? ultimo;
    for (final t in f.compras) {
      if (ultimo == null || t.data != ultimo) {
        ultimo = t.data;
        itens.add(Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
          child: Text(rotuloDia(t.data).toUpperCase(),
              style: Texto.detalheForte.copyWith(color: c.lapis, fontSize: 13, letterSpacing: .4)),
        ));
      }
      itens.add(LinhaLancamento(
        t: t,
        categoria: estado.categoriasPorId[t.categoriaId],
        detalhe: [
          if (t.parcelada) 'parcela ${t.parcelaNum} de ${t.parcelaTotal}',
          if (t.recorrenteId != null) 'gasto fixo',
          estado.nomeDe(t.paraQuemId),
        ].join(' · '),
        onTap: () => abrirLancamento(context, t),
      ));
    }
    return itens;
  }

  List<Widget> _porCategoriaLista(Fatura f) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final somas = <String?, (int, int)>{};
    for (final t in f.compras) {
      final s = somas[t.categoriaId] ?? (0, 0);
      somas[t.categoriaId] = (s.$1 - t.efeitoNa(f.contaId), s.$2 + 1);
    }
    final ordem = somas.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    return [
      for (final e in ordem)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(children: [
            SeloCategoria(categoria: estado.categoriasPorId[e.key]),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(estado.categoriasPorId[e.key]?.nome ?? 'Sem categoria', style: Texto.corpo.copyWith(color: c.tinta)),
                Text(e.value.$2 == 1 ? '1 compra' : '${e.value.$2} compras', style: Texto.detalhe.copyWith(color: c.lapis)),
              ]),
            ),
            Text(formatarReais(e.value.$1), style: Texto.corpoForte.copyWith(color: c.tinta)),
          ]),
        ),
    ];
  }

  Future<void> _pagar(Conta cartao, Fatura f) async {
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FolhaPagar(cartao: cartao, fatura: f),
    );
    if (msg != null && mounted) avisar(context, msg);
  }
}

/// Pagar a fatura: total ou outro valor, com qual conta e em que dia.
/// Vira uma transferência da conta para o cartão (não conta de novo como gasto).
class _FolhaPagar extends StatefulWidget {
  const _FolhaPagar({required this.cartao, required this.fatura});

  final Conta cartao;
  final Fatura fatura;

  @override
  State<_FolhaPagar> createState() => _FolhaPagarState();
}

class _FolhaPagarState extends State<_FolhaPagar> {
  bool _total = true;
  final _outro = TextEditingController();
  String? _origemId;
  DateTime _data = DateTime.now();
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    final origens = _origens();
    _origemId = origens.isEmpty ? null : origens.first.id;
    _outro.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _outro.dispose();
    super.dispose();
  }

  List<Conta> _origens() =>
      Escopo.ler(context).contasParaLancarAgora.where((k) => !k.cartao && k.id != widget.cartao.id).toList();

  int get _valor => _total ? widget.fatura.falta : centavosDoTexto(_outro.text);

  Future<void> _escolherData() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(_data.year - 1),
      lastDate: DateTime.now().add(const Duration(days: 60)),
    );
    if (d != null) setState(() => _data = d);
  }

  Future<void> _pagar() async {
    if (_valor <= 0) {
      setState(() => _erro = 'Digite o valor do pagamento.');
      return;
    }
    final origem = Escopo.ler(context).contasPorId[_origemId];
    if (origem == null || _salvando) return;
    setState(() => _salvando = true);
    final estado = Escopo.ler(context);
    final rotulo = rotuloFatura(widget.fatura.mes);
    final t = Transacao(
      id: const Uuid().v4(),
      familiaId: estado.eu!.familiaId,
      contaId: origem.id,
      categoriaId: null,
      autorId: estado.eu!.id,
      paraQuemId: null,
      tipo: TipoTransacao.transferencia,
      valor: _valor,
      data: DateTime(_data.year, _data.month, _data.day),
      descricao: 'Fatura de $rotulo',
      daFamilia: false,
      versao: 1,
      contaDestinoId: widget.cartao.id,
      fatura: widget.fatura.mes,
    );
    final enviado = await estado.lancar(t);
    if (!mounted) return;
    Navigator.pop(
        context,
        enviado
            ? 'Fatura de $rotulo: ${formatarReais(_valor)} pago com ${origem.nome}.'
            : 'Salvo no celular. Envia sozinho quando a internet voltar.');
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final origens = _origens();
    final hoje = DateTime.now();
    final ehHoje = _data.year == hoje.year && _data.month == hoje.month && _data.day == hoje.day;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Pagar fatura de ${rotuloFatura(widget.fatura.mes)}', style: Texto.titulo.copyWith(color: c.tinta)),
          const SizedBox(height: 6),
          if (origens.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Crie uma conta corrente em Ajustes para pagar a fatura por aqui.',
                  style: Texto.corpo.copyWith(color: c.lapis)),
            )
          else ...[
            RadioGroup<bool>(
              groupValue: _total,
              onChanged: (v) => setState(() => _total = v ?? true),
              child: Column(children: [
                RadioListTile<bool>(
                  contentPadding: EdgeInsets.zero,
                  value: true,
                  title: Text(widget.fatura.pago > 0 ? 'O que falta' : 'Valor total'),
                  secondary: Text(formatarReais(widget.fatura.falta), style: Texto.corpoForte.copyWith(color: c.tinta)),
                ),
                RadioListTile<bool>(
                  contentPadding: EdgeInsets.zero,
                  value: false,
                  title: const Text('Outro valor'),
                ),
              ]),
            ),
            if (!_total) ...[
              CampoValor(controller: _outro, rotulo: 'Valor do pagamento', autofocus: true),
              const SizedBox(height: 12),
            ],
            DropdownButtonFormField<String>(
              initialValue: _origemId,
              decoration: const InputDecoration(labelText: 'Pagar com'),
              items: [
                for (final k in origens)
                  DropdownMenuItem(value: k.id, child: Text('${k.nome} · ${formatarReais(estado.saldoDe(k))}')),
              ],
              onChanged: (id) => setState(() => _origemId = id),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _escolherData,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text('Data: ${ehHoje ? 'hoje, ${diaMes(_data)}' : rotuloDia(_data)}'),
              ),
            ),
            Text('Vira uma transferência da conta para o cartão. Não conta de novo como gasto.',
                style: Texto.detalhe.copyWith(color: c.lapis, fontSize: 13)),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _salvando || _valor <= 0 ? null : _pagar,
              child: Text(_valor > 0 ? 'Pagar ${formatarReais(_valor)}' : 'Pagar'),
            ),
          ],
        ]),
      ),
    );
  }
}
