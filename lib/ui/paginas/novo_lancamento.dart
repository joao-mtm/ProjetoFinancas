import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/dinheiro.dart';
import '../../core/fatura.dart';
import '../../core/filtro.dart';
import '../../core/mes.dart';
import '../../core/parcelas.dart';
import '../../data/modelos.dart';
import '../../estado.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';

const _chaveUltimaConta = 'ultima_conta';

Future<void> abrirNovoLancamento(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => PaginaNovoLancamento(ultimaConta: prefs.getString(_chaveUltimaConta)),
    ),
  );
}

/// Lançar em dois toques: o valor no teclado, depois a categoria.
class PaginaNovoLancamento extends StatefulWidget {
  const PaginaNovoLancamento({super.key, this.ultimaConta});

  final String? ultimaConta;

  @override
  State<PaginaNovoLancamento> createState() => _PaginaNovoLancamentoState();
}

class _PaginaNovoLancamentoState extends State<PaginaNovoLancamento> {
  final _teclado = TecladoValor();
  TipoTransacao _tipo = TipoTransacao.despesa;
  late Conta _conta;
  late String? _paraQuem;
  DateTime _data = DateTime.now();
  String _descricao = '';
  bool _daFamilia = false;
  int _parcelas = 1;
  bool _salvando = false;

  bool get _transferindo => _tipo == TipoTransacao.transferencia;

  @override
  void initState() {
    super.initState();
    final contas = Escopo.ler(context).contasParaLancarAgora;
    _conta = contas.firstWhere((c) => c.id == widget.ultimaConta, orElse: () => contas.first);
    _paraQuem = paraQuemPadrao(_conta);
  }

  void _tecla(String t) => setState(() {
    if (t == '⌫') {
      _teclado.apagar();
    } else {
      _teclado.digitar(t);
    }
  });

  Future<void> _salvar(Categoria cat) async {
    if (_teclado.vazio) {
      avisar(context, 'Digite o valor antes de escolher a categoria.');
      return;
    }
    if (_salvando) return;
    setState(() => _salvando = true);
    final estado = Escopo.ler(context);
    final t = Transacao(
      id: const Uuid().v4(),
      familiaId: estado.eu!.familiaId,
      contaId: _conta.id,
      categoriaId: cat.id,
      autorId: estado.eu!.id,
      paraQuemId: _paraQuem,
      tipo: _tipo,
      valor: _teclado.centavos,
      data: DateTime(_data.year, _data.month, _data.day),
      descricao: _descricao.trim().isEmpty ? null : _descricao.trim(),
      daFamilia: _daFamilia,
      versao: 1,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_chaveUltimaConta, _conta.id);

    if (_parcelas > 1 && _tipo == TipoTransacao.despesa) {
      // Compra parcelada: uma parcela por mês, a partir da data da compra
      final grupo = const Uuid().v4();
      final valores = dividirEmParcelas(t.valor, _parcelas);
      final lista = [
        for (var i = 0; i < _parcelas; i++)
          Transacao(
            id: const Uuid().v4(),
            familiaId: t.familiaId,
            contaId: t.contaId,
            categoriaId: t.categoriaId,
            autorId: t.autorId,
            paraQuemId: t.paraQuemId,
            tipo: t.tipo,
            valor: valores[i],
            data: somarMeses(t.data, i),
            descricao: t.descricao,
            daFamilia: t.daFamilia,
            versao: 1,
            parcelaGrupo: grupo,
            parcelaNum: i + 1,
            parcelaTotal: _parcelas,
          ),
      ];
      final enviado = await estado.lancarVarios(lista);
      _fechar(enviado
          ? '${cat.nome}: ${_parcelas}x de ${formatarReais(valores.last)} lançado.'
          : 'Salvo no celular. Envia sozinho quando a internet voltar.');
      return;
    }

    final enviado = await estado.lancar(t);
    _fechar(enviado
        ? '${cat.nome}: ${formatarReais(t.valor)} lançado.'
        : 'Salvo no celular. Envia sozinho quando a internet voltar.');
  }

  /// Transferência: o valor sai da conta escolhida e entra no destino tocado.
  Future<void> _transferir(Conta destino) async {
    if (_teclado.vazio) {
      avisar(context, 'Digite o valor antes de escolher a conta de destino.');
      return;
    }
    if (_salvando) return;
    setState(() => _salvando = true);
    final estado = Escopo.ler(context);
    // Transferir para um cartão é pagar a fatura que importa agora
    final fatura = destino.cartao ? estado.faturaParaPagar(destino) : null;
    final descricao = _descricao.trim().isNotEmpty
        ? _descricao.trim()
        : (fatura == null ? null : 'Fatura de ${rotuloFatura(fatura)}');
    final t = Transacao(
      id: const Uuid().v4(),
      familiaId: estado.eu!.familiaId,
      contaId: _conta.id,
      categoriaId: null,
      autorId: estado.eu!.id,
      paraQuemId: null,
      tipo: TipoTransacao.transferencia,
      valor: _teclado.centavos,
      data: DateTime(_data.year, _data.month, _data.day),
      descricao: descricao,
      daFamilia: false,
      versao: 1,
      contaDestinoId: destino.id,
      fatura: fatura,
    );
    final enviado = await estado.lancar(t);
    _fechar(enviado
        ? '${formatarReais(t.valor)} de ${_conta.nome} para ${destino.nome}.'
        : 'Salvo no celular. Envia sozinho quando a internet voltar.');
  }

  void _fechar(String mensagem) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(mensagem)));
  }

  Future<void> _maisOpcoes() async {
    final r = await showModalBottomSheet<_Opcoes>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FolhaOpcoes(
        inicial: _Opcoes(_conta, _paraQuem, _data, _descricao, _daFamilia, _parcelas),
        estado: Escopo.ler(context),
        tipo: _tipo,
      ),
    );
    if (r == null) return;
    setState(() {
      _conta = r.conta;
      _paraQuem = r.paraQuem;
      _data = r.data;
      _descricao = r.descricao;
      _daFamilia = r.daFamilia;
      _parcelas = r.parcelas;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final categorias = estado.categorias.where((k) => k.receita == (_tipo == TipoTransacao.receita)).toList();
    // Cartão não paga cartão: o banco recusa
    final destinos = estado.contasParaLancarAgora
        .where((k) => k.id != _conta.id && !(_conta.cartao && k.cartao))
        .toList();
    final podeTransferir = estado.contasParaLancarAgora.length >= 2;
    final parcelado = _parcelas > 1 && _tipo == TipoTransacao.despesa;
    final resumo = [
      _transferindo ? 'De ${_conta.nome}' : _conta.nome,
      rotuloDia(_data),
      if (!_transferindo) estado.nomeDe(_paraQuem),
      if (parcelado)
        _teclado.vazio
            ? '${_parcelas}x'
            : '${_parcelas}x de ${formatarReais(dividirEmParcelas(_teclado.centavos, _parcelas).last)}',
      if (_descricao.trim().isNotEmpty) _descricao.trim(),
    ].join(' · ');

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(tooltip: 'Fechar', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        title: SegmentedButton<TipoTransacao>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(value: TipoTransacao.despesa, label: Text('Gasto')),
            const ButtonSegment(value: TipoTransacao.receita, label: Text('Entrada')),
            if (podeTransferir) const ButtonSegment(value: TipoTransacao.transferencia, label: Text('Transferir')),
          ],
          selected: {_tipo},
          onSelectionChanged: (s) => setState(() => _tipo = s.first),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            // O valor, escrito à caneta
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Semantics(
                liveRegion: true,
                label: 'Valor ${formatarReais(_teclado.centavos)}',
                child: FittedBox(
                  child: Text(
                    formatarReais(_teclado.centavos),
                    style: Texto.valor.copyWith(
                      fontSize: 52,
                      color: _teclado.vazio ? c.linha : (_tipo == TipoTransacao.receita ? c.receita : c.caneta),
                    ),
                  ),
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _maisOpcoes,
              icon: const Icon(Icons.tune, size: 18),
              label: Text(resumo, maxLines: 1, overflow: TextOverflow.ellipsis, style: Texto.detalheForte),
            ),
            if (!_transferindo && _conta.temFatura) _FaixaFatura(conta: _conta, data: _data, parcelas: parcelado ? _parcelas : 1),
            const Divider(),
            if (_transferindo)
              Expanded(
                child: ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                      child: Text('Para qual conta?', style: Texto.detalheForte.copyWith(color: c.lapis)),
                    ),
                    for (final d in destinos)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                        leading: Icon(Icons.account_balance_wallet_outlined, color: c.caneta),
                        title: Text(d.nome, style: Texto.corpo.copyWith(color: c.tinta)),
                        subtitle: Text(rotuloTipoConta(d.tipo), style: Texto.detalhe.copyWith(color: c.lapis)),
                        onTap: _salvando ? null : () => _transferir(d),
                      ),
                  ],
                ),
              )
            else
            // Categorias: tocar já salva
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 96,
                  mainAxisExtent: 96,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                itemCount: categorias.length,
                itemBuilder: (_, i) {
                  final k = categorias[i];
                  return Semantics(
                    button: true,
                    label: k.nome,
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _salvando ? null : () => _salvar(k),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SeloCategoria(categoria: k, tamanho: 42),
                          const SizedBox(height: 6),
                          Text(
                            k.nome,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: Texto.detalhe.copyWith(color: c.tinta, fontSize: 12, height: 1.15),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const Divider(),
            _Teclado(aoTocar: _tecla, aoLimpar: () => setState(_teclado.limpar)),
          ],
        ),
      ),
    );
  }
}

class _Teclado extends StatelessWidget {
  const _Teclado({required this.aoTocar, required this.aoLimpar});

  final ValueChanged<String> aoTocar;
  final VoidCallback aoLimpar;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    const linhas = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['00', '0', '⌫'],
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Column(
        children: [
          for (final l in linhas)
            Row(
              children: [
                for (final t in l)
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: t == '⌫'
                          ? GestureDetector(
                              onLongPress: aoLimpar,
                              child: TextButton(
                                onPressed: () => aoTocar(t),
                                child: Icon(Icons.backspace_outlined, color: c.tinta, semanticLabel: 'Apagar'),
                              ),
                            )
                          : TextButton(
                              onPressed: () {
                                for (final d in t.split('')) {
                                  aoTocar(d);
                                }
                              },
                              child: Text(t, style: Texto.titulo.copyWith(color: c.tinta)),
                            ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Opcoes {
  final Conta conta;
  final String? paraQuem;
  final DateTime data;
  final String descricao;
  final bool daFamilia;
  final int parcelas;
  const _Opcoes(this.conta, this.paraQuem, this.data, this.descricao, this.daFamilia, this.parcelas);
}

class _FolhaOpcoes extends StatefulWidget {
  const _FolhaOpcoes({required this.inicial, required this.estado, required this.tipo});

  final _Opcoes inicial;
  final EstadoApp estado;
  final TipoTransacao tipo;

  @override
  State<_FolhaOpcoes> createState() => _FolhaOpcoesState();
}

class _FolhaOpcoesState extends State<_FolhaOpcoes> {
  late Conta _conta = widget.inicial.conta;
  late String? _paraQuem = widget.inicial.paraQuem;
  late DateTime _data = widget.inicial.data;
  late final _descricao = TextEditingController(text: widget.inicial.descricao);
  late bool _daFamilia = widget.inicial.daFamilia;
  late int _parcelas = widget.inicial.parcelas;

  bool get _transferencia => widget.tipo == TipoTransacao.transferencia;

  @override
  void dispose() {
    _descricao.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final contas = widget.estado.contasParaLancarAgora;
    final membros = widget.estado.membros;
    final eu = widget.estado.eu!;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Mais opções', style: Texto.titulo.copyWith(color: c.tinta)),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _conta.id,
              decoration: InputDecoration(labelText: _transferencia ? 'Sai da conta' : 'Conta'),
              items: [for (final k in contas) DropdownMenuItem(value: k.id, child: Text(k.nome))],
              onChanged: (id) => setState(() {
                _conta = contas.firstWhere((k) => k.id == id);
                _paraQuem = paraQuemPadrao(_conta);
              }),
            ),
            if (!_transferencia) ...[
            const SizedBox(height: 14),
            DropdownButtonFormField<String?>(
              initialValue: _paraQuem,
              decoration: const InputDecoration(labelText: 'Para quem foi'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Casa (todos)')),
                for (final m in membros) DropdownMenuItem(value: m.id, child: Text(m.apelido)),
              ],
              onChanged: eu.papel == Papel.dependente ? null : (v) => setState(() => _paraQuem = v),
            ),
            ],
            if (widget.tipo == TipoTransacao.despesa) ...[
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                initialValue: _parcelas,
                decoration: const InputDecoration(labelText: 'Parcelas', helperText: 'Compra no cartão: uma parcela entra em cada mês'),
                items: [
                  for (var n = 1; n <= 24; n++) DropdownMenuItem(value: n, child: Text(n == 1 ? 'À vista' : '${n}x')),
                ],
                onChanged: (v) => setState(() => _parcelas = v ?? 1),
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
              decoration: const InputDecoration(labelText: 'Descrição (opcional)', hintText: 'Feira do sábado'),
            ),
            if (!_transferencia && !_conta.daFamilia && eu.papel != Papel.dependente)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _daFamilia,
                onChanged: (v) => setState(() => _daFamilia = v),
                title: const Text('Gasto da casa'),
                subtitle: const Text('Paguei com a minha conta, mas entra no orçamento da família'),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                _Opcoes(_conta, _paraQuem, _data, _descricao.text, _conta.daFamilia ? false : _daFamilia, _parcelas),
              ),
              child: const Text('Usar estas opções'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Faixa amarela no cartão: em qual fatura a compra cai.
class _FaixaFatura extends StatelessWidget {
  const _FaixaFatura({required this.conta, required this.data, required this.parcelas});

  final Conta conta;
  final DateTime data;
  final int parcelas;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final fecha = conta.diaFechamento!, vence = conta.diaVencimento!;
    final primeira = faturaDaCompra(data, fecha, vence);
    final venceEm = diaMes(vencimentoDa(primeira, vence));
    final texto = parcelas > 1
        ? 'Parcelas de ${rotuloFatura(primeira)} a '
            '${rotuloFatura(primeira.mais(parcelas - 1))}. '
            'A 1ª vence em $venceEm.'
        : 'Entra na fatura de ${rotuloFatura(primeira)}, que vence em $venceEm.';
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.marcaTexto.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        Icon(Icons.credit_card, size: 18, color: c.tinta),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: Texto.detalhe.copyWith(color: c.tinta))),
      ]),
    );
  }
}
