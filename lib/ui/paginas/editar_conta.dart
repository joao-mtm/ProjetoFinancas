import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../core/filtro.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../../estado.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';

/// Quem muda nome, dias, limite e arquiva: o dono, ou um administrador na conta da casa
/// (mesma regra de conta_editar no banco).
bool podeEditarConta(Conta k, Membro eu) => k.donoId == eu.id || (k.daFamilia && eu.admin);

/// Quem lança na conta (pode_lancar_conta no banco).
bool podeLancarNaConta(Conta k, Membro eu) => contasParaLancar([k], eu).isNotEmpty;

Future<void> abrirEditarConta(BuildContext context, Conta conta) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => PaginaEditarConta(conta: conta)));

/// Frase de ajuda abaixo dos dias do cartão.
String ajudaFechamento(int? fechamento) {
  if (fechamento == null || fechamento < 1 || fechamento > 31) {
    return 'Veja os dias na fatura ou no app do banco.';
  }
  if (fechamento >= 28) return 'Fecha no dia $fechamento (ou no último dia dos meses mais curtos).';
  return 'Compras a partir do dia ${fechamento + 1} entram na fatura seguinte.';
}

int? _dia(String texto) {
  final n = int.tryParse(texto.trim());
  return n == null || n < 1 || n > 31 ? null : n;
}

/// Limite, fecha no dia e vence no dia. Usado em Nova conta e em Editar conta.
class CamposCartao extends StatefulWidget {
  const CamposCartao({super.key, required this.limite, required this.fecha, required this.vence});

  final TextEditingController limite;
  final TextEditingController fecha;
  final TextEditingController vence;

  /// Confere os campos e devolve a mensagem de erro, ou null se estiver tudo certo.
  static String? validar(TextEditingController fecha, TextEditingController vence) {
    final f = _dia(fecha.text), v = _dia(vence.text);
    if (f == null || v == null) return 'Preencha os dias de fechamento e vencimento (de 1 a 31).';
    if (f == v) return 'O vencimento precisa ser num dia diferente do fechamento.';
    return null;
  }

  static int? diaDe(TextEditingController c) => _dia(c.text);

  @override
  State<CamposCartao> createState() => _CamposCartaoState();
}

class _CamposCartaoState extends State<CamposCartao> {
  @override
  void initState() {
    super.initState();
    widget.fecha.addListener(_mudou);
  }

  @override
  void dispose() {
    widget.fecha.removeListener(_mudou);
    super.dispose();
  }

  void _mudou() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final soDigitos = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      CampoValor(controller: widget.limite, rotulo: 'Limite (opcional)'),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: TextField(
            controller: widget.fecha,
            keyboardType: TextInputType.number,
            inputFormatters: soDigitos,
            decoration: const InputDecoration(labelText: 'Fecha no dia'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: widget.vence,
            keyboardType: TextInputType.number,
            inputFormatters: soDigitos,
            decoration: const InputDecoration(labelText: 'Vence no dia'),
          ),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
        child: Text(ajudaFechamento(_dia(widget.fecha.text)), style: Texto.detalhe.copyWith(color: c.lapis, fontSize: 13)),
      ),
    ]);
  }
}

/// Editar e arquivar uma conta (qualquer tipo). Também ajusta o saldo.
class PaginaEditarConta extends StatefulWidget {
  const PaginaEditarConta({super.key, required this.conta});

  final Conta conta;

  @override
  State<PaginaEditarConta> createState() => _PaginaEditarContaState();
}

class _PaginaEditarContaState extends State<PaginaEditarConta> {
  late final _nome = TextEditingController(text: widget.conta.nome);
  late final _limite = TextEditingController(
      text: widget.conta.limite == null ? '' : formatarReais(widget.conta.limite!, comSimbolo: false));
  late final _fecha = TextEditingController(text: widget.conta.diaFechamento?.toString() ?? '');
  late final _vence = TextEditingController(text: widget.conta.diaVencimento?.toString() ?? '');
  late Visibilidade _quemVe = widget.conta.visivelPara;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _nome.dispose();
    _limite.dispose();
    _fecha.dispose();
    _vence.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    final k = widget.conta;
    if (_nome.text.trim().isEmpty) {
      setState(() => _erro = 'Dê um nome para a conta.');
      return;
    }
    if (k.cartao) {
      final e = CamposCartao.validar(_fecha, _vence);
      if (e != null) {
        setState(() => _erro = e);
        return;
      }
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    final estado = Escopo.ler(context);
    final limite = centavosDoTexto(_limite.text);
    try {
      await estado.repo.editarConta(
        k,
        nome: _nome.text,
        visivelPara: _quemVe,
        diaFechamento: CamposCartao.diaDe(_fecha),
        diaVencimento: CamposCartao.diaDe(_vence),
        limite: limite > 0 ? limite : null,
      );
      await estado.recarregar();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('Conta salva.')));
    } on ErroApp catch (e) {
      if (mounted) {
        setState(() {
          _erro = e.mensagem;
          _salvando = false;
        });
      }
    }
  }

  Future<void> _arquivar(bool arquivar) async {
    final estado = Escopo.ler(context);
    final k = widget.conta;
    if (arquivar) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Arquivar ${k.nome}?'),
          content: const Text('A conta some da lista e da tela de lançar. O histórico continua no extrato. '
              'Dá para desarquivar depois.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Arquivar')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await estado.repo.arquivarConta(k.id, arquivar);
      await estado.recarregar();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text(arquivar ? 'Conta arquivada.' : 'Conta de volta na lista.')));
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final eu = estado.eu!;
    final k = widget.conta;
    final editar = podeEditarConta(k, eu);
    final lancar = podeLancarNaConta(k, eu);
    final escolheQuemVe = k.donoId == eu.id && k.tipo != TipoConta.mesada;
    final divida = k.cartao && estado.saldoDe(k) < 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(editar ? 'Editar conta' : k.nome),
        actions: [
          if (editar && !k.arquivada)
            TextButton(onPressed: _salvando ? null : _salvar, child: const Text('Salvar')),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
        if (editar && !k.arquivada) ...[
          TextField(
            controller: _nome,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nome'),
          ),
          if (k.cartao) ...[
            const SizedBox(height: 12),
            CamposCartao(limite: _limite, fecha: _fecha, vence: _vence),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text('Mudar os dias vale para as próximas compras. As que já foram lançadas continuam onde estão.',
                  style: Texto.detalhe.copyWith(color: c.lapis, fontSize: 13)),
            ),
          ],
          if (escolheQuemVe) ...[
            const SizedBox(height: 22),
            Text('Quem vê esta conta', style: Texto.detalheForte.copyWith(color: c.lapis)),
            RadioGroup<Visibilidade>(
              groupValue: _quemVe,
              onChanged: (v) => setState(() => _quemVe = v ?? _quemVe),
              child: Column(children: [
                for (final v in Visibilidade.values)
                  RadioListTile<Visibilidade>(
                    contentPadding: EdgeInsets.zero,
                    value: v,
                    title: Text(rotuloVisibilidade(v)),
                  ),
              ]),
            ),
          ],
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
            ),
        ] else
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              [rotuloTipoConta(k.tipo), if (k.arquivada) 'arquivada'].join(' · '),
              style: Texto.corpo.copyWith(color: c.lapis),
            ),
          ),
        const Divider(height: 32),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Saldo no app'),
          trailing: Text(formatarReais(estado.saldoDe(k)), style: Texto.corpoForte.copyWith(color: c.tinta)),
        ),
        if (lancar && !k.arquivada)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.tune, color: c.caneta),
            title: const Text('Ajustar saldo'),
            subtitle: const Text('Quando o saldo do banco não bate com o do app'),
            onTap: () => ajustarSaldo(context, estado, k),
          ),
        if (editar && k.tipo != TipoConta.mesada) ...[
          const Divider(height: 24),
          if (k.arquivada)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.unarchive_outlined, color: c.caneta),
              title: const Text('Desarquivar conta'),
              subtitle: const Text('Volta para a lista e para a tela de lançar'),
              onTap: () => _arquivar(false),
            )
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              enabled: !divida,
              leading: Icon(Icons.inventory_2_outlined, color: divida ? c.lapis : c.vermelho),
              title: Text('Arquivar conta', style: TextStyle(color: divida ? c.lapis : c.vermelho)),
              subtitle: Text(divida
                  ? 'Só dá para arquivar cartão sem fatura a pagar.'
                  : 'Some da lista e do lançamento. O histórico continua no extrato.'),
              onTap: () => _arquivar(true),
            ),
        ],
      ]),
    );
  }
}

/// Pede o saldo real e lança a diferença como ajuste.
Future<void> ajustarSaldo(BuildContext context, EstadoApp estado, Conta k) async {
  final valor = TextEditingController();
  var negativo = false;
  final r = await showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Saldo real'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
              k.cartao
                  ? 'Digite quanto você deve no cartão hoje, somando as parcelas futuras. O app lança a diferença como ajuste.'
                  : 'Digite o saldo que aparece no banco hoje. O app lança a diferença como ajuste.',
              style: Texto.detalhe.copyWith(color: Cores.de(ctx).lapis)),
          const SizedBox(height: 12),
          CampoValor(controller: valor, rotulo: k.cartao ? 'Dívida no ${k.nome}' : 'Saldo de ${k.nome}', autofocus: true),
          if (k.tipo == TipoConta.corrente)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: negativo,
              onChanged: (v) => set(() => negativo = v ?? false),
              title: const Text('Saldo negativo (devendo)'),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Voltar')),
          TextButton(
            onPressed: () {
              final v = centavosDoTexto(valor.text);
              // No cartão, o valor digitado é dívida: saldo negativo
              Navigator.pop(ctx, negativo || k.cartao ? -v : v);
            },
            child: const Text('Ajustar'),
          ),
        ],
      ),
    ),
  );
  valor.dispose();
  if (r == null) return;
  try {
    final diferenca = await estado.repo.ajustarSaldo(k.id, r);
    await estado.recarregar();
    if (!context.mounted) return;
    avisar(context, diferenca == 0 ? 'O saldo já estava certo.' : 'Saldo ajustado em ${formatarReais(diferenca)}.');
  } on ErroApp catch (e) {
    if (context.mounted) avisar(context, e.mensagem);
  }
}
