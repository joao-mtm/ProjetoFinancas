import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../core/filtro.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../../estado.dart';
import '../../servicos/aparelho.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'categorias.dart';
import 'gastos_fixos.dart';

/// Contas, lembrete, biometria e sair.
class PaginaAjustes extends StatefulWidget {
  const PaginaAjustes({super.key});

  @override
  State<PaginaAjustes> createState() => _PaginaAjustesState();
}

class _PaginaAjustesState extends State<PaginaAjustes> {
  PreferenciasAparelho _prefs = const PreferenciasAparelho();
  bool _temBiometria = false;
  final _lembrete = Lembrete();
  final _biometria = Biometria();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final p = await PreferenciasAparelho.ler();
    final b = await _biometria.disponivel();
    if (mounted) {
      setState(() {
        _prefs = p;
        _temBiometria = b;
      });
    }
  }

  Future<void> _gravar(PreferenciasAparelho p) async {
    setState(() => _prefs = p);
    await p.gravar();
  }

  Future<void> _mudarLembrete(bool ligar) async {
    if (ligar) {
      final ok = await _lembrete.agendar(_prefs.hora, _prefs.minuto);
      if (!ok) {
        if (mounted) avisar(context, 'Libere as notificações do app nas configurações do celular.');
        return;
      }
    } else {
      await _lembrete.cancelar();
    }
    await _gravar(_prefs.copiar(lembreteLigado: ligar));
  }

  Future<void> _mudarHora() async {
    final h = await showTimePicker(context: context, initialTime: TimeOfDay(hour: _prefs.hora, minute: _prefs.minuto));
    if (h == null) return;
    await _gravar(_prefs.copiar(hora: h.hour, minuto: h.minute));
    if (_prefs.lembreteLigado) await _lembrete.agendar(h.hour, h.minute);
  }

  Future<void> _mudarBiometria(bool ligar) async {
    // Confirma que a pessoa consegue desbloquear antes de ligar
    if (ligar && !await _biometria.desbloquear()) return;
    await _gravar(_prefs.copiar(biometriaLigada: ligar));
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final eu = estado.eu!;
    final contas = estado.contas.where((k) => !k.arquivada).toList();
    final hora = '${_prefs.hora.toString().padLeft(2, '0')}:${_prefs.minuto.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(children: [
        TituloSecao(
          'Contas',
          acao: eu.papel == Papel.dependente
              ? null
              : TextButton(onPressed: () => _novaConta(context, estado), child: const Text('Nova conta')),
        ),
        for (final k in contas)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            title: Text(k.nome, style: Texto.corpo.copyWith(color: c.tinta)),
            subtitle: Text(
              [
                rotuloTipoConta(k.tipo),
                k.daFamilia ? 'da casa' : 'de ${estado.nomeDe(k.donoId)}',
                if (!k.daFamilia) rotuloVisibilidade(k.visivelPara).toLowerCase(),
              ].join(' · '),
              style: Texto.detalhe.copyWith(color: c.lapis),
            ),
            trailing: Text(formatarReais(estado.saldoDe(k)), style: Texto.corpoForte.copyWith(color: c.tinta)),
            onTap: _podeMexer(k, eu) ? () => _abrirConta(context, estado, k) : null,
          ),
        const TituloSecao('Organizar'),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Icon(Icons.event_repeat_outlined, color: c.caneta),
          title: const Text('Gastos fixos'),
          subtitle: Text(
            estado.recorrentes.isEmpty
                ? 'Aluguel, internet, assinaturas'
                : '${estado.recorrentes.where((r) => r.ativo).length} ativos',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => abrirGastosFixos(context),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Icon(Icons.category_outlined, color: c.caneta),
          title: const Text('Categorias'),
          subtitle: Text(eu.admin ? 'Criar, mudar nome, ícone e cor' : 'Ver as categorias da família'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => abrirCategorias(context),
        ),
        if (ehAndroid) ...[
          const TituloSecao('Neste celular'),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            value: _prefs.lembreteLigado,
            onChanged: _mudarLembrete,
            title: const Text('Lembrete diário'),
            subtitle: Text('Avisa às $hora para lançar os gastos do dia'),
          ),
          if (_prefs.lembreteLigado)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: const Text('Horário do lembrete'),
              trailing: Text(hora, style: Texto.corpoForte.copyWith(color: c.caneta)),
              onTap: _mudarHora,
            ),
          if (_temBiometria)
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              value: _prefs.biometriaLigada,
              onChanged: _mudarBiometria,
              title: const Text('Pedir digital para abrir'),
              subtitle: const Text('Usa a digital ou o bloqueio de tela do celular'),
            ),
        ],
        const TituloSecao('Sua conta'),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(eu.apelido, style: Texto.corpo.copyWith(color: c.tinta)),
          subtitle: Text(estado.repo.usuario?.email ?? '', style: Texto.detalhe.copyWith(color: c.lapis)),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Icon(Icons.logout, color: c.vermelho),
          title: Text('Sair da conta', style: TextStyle(color: c.vermelho)),
          subtitle: estado.fila.pendentes.isEmpty
              ? null
              : const Text('Há lançamentos esperando internet. Eles continuam neste celular.'),
          onTap: estado.sairDaConta,
        ),
        const SizedBox(height: 40),
      ]),
    );
  }

  // Mesma regra de quem pode lançar na conta (pode_lancar_conta no banco)
  bool _podeMexer(Conta k, Membro eu) => contasParaLancar([k], eu).isNotEmpty;

  void _abrirConta(BuildContext context, EstadoApp estado, Conta k) {
    final c = Cores.de(context);
    final minha = k.donoId == estado.eu!.id;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(k.nome, style: Texto.titulo.copyWith(color: c.tinta)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Saldo no app: ${formatarReais(estado.saldoDe(k))}', style: Texto.corpo.copyWith(color: c.lapis)),
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Ajustar saldo'),
            subtitle: const Text('Quando o saldo do banco não bate com o do app'),
            onTap: () {
              Navigator.pop(ctx);
              _ajustarSaldo(context, estado, k);
            },
          ),
          if (minha && k.tipo != TipoConta.mesada) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text('Quem vê esta conta', style: Texto.detalheForte.copyWith(color: c.lapis)),
            ),
            for (final v in Visibilidade.values)
              ListTile(
                leading: Icon(v == k.visivelPara ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: v == k.visivelPara ? c.caneta : c.lapis),
                title: Text(rotuloVisibilidade(v)),
                onTap: () async {
                  Navigator.pop(ctx);
                  try {
                    await estado.repo.mudarVisibilidade(k.id, v);
                    await estado.recarregar();
                  } on ErroApp catch (e) {
                    if (context.mounted) avisar(context, e.mensagem);
                  }
                },
              ),
          ],
          const SizedBox(height: 12),
        ]),
      ),
    );
  }

  Future<void> _ajustarSaldo(BuildContext context, EstadoApp estado, Conta k) async {
    final valor = TextEditingController();
    var negativo = false;
    final r = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Saldo real'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Digite o saldo que aparece no banco hoje. O app lança a diferença como ajuste.',
                style: Texto.detalhe.copyWith(color: Cores.de(ctx).lapis)),
            const SizedBox(height: 12),
            CampoValor(controller: valor, rotulo: 'Saldo de ${k.nome}', autofocus: true),
            if (k.tipo == TipoConta.cartao || k.tipo == TipoConta.corrente)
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
                Navigator.pop(ctx, negativo ? -v : v);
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

  Future<void> _novaConta(BuildContext context, EstadoApp estado) async {
    final criado = await showDialog<bool>(context: context, builder: (_) => _DialogoNovaConta(estado: estado));
    if (criado == true && context.mounted) avisar(context, 'Conta criada.');
  }
}

class _DialogoNovaConta extends StatefulWidget {
  const _DialogoNovaConta({required this.estado});

  final EstadoApp estado;

  @override
  State<_DialogoNovaConta> createState() => _DialogoNovaContaState();
}

class _DialogoNovaContaState extends State<_DialogoNovaConta> {
  final _nome = TextEditingController();
  TipoConta _tipo = TipoConta.corrente;
  bool _daCasa = false;
  Visibilidade _quemVe = Visibilidade.familia;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  Future<void> _criar() async {
    if (_nome.text.trim().isEmpty) {
      setState(() => _erro = 'Dê um nome para a conta.');
      return;
    }
    setState(() => _salvando = true);
    final e = widget.estado;
    try {
      await e.repo.criarConta(
        familiaId: e.eu!.familiaId,
        donoId: _daCasa ? null : e.eu!.id,
        tipo: _tipo,
        nome: _nome.text,
        visivelPara: _daCasa ? Visibilidade.familia : _quemVe,
      );
      await e.recarregar();
      if (mounted) Navigator.pop(context, true);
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
    return AlertDialog(
      title: const Text('Nova conta'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _nome,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nome', hintText: 'Nubank, Itaú, Cofrinho'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<TipoConta>(
            initialValue: _tipo,
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: [
              for (final t in TipoConta.values.where((t) => t != TipoConta.mesada))
                DropdownMenuItem(value: t, child: Text(rotuloTipoConta(t))),
            ],
            onChanged: (t) => setState(() => _tipo = t!),
          ),
          if (widget.estado.eu!.admin)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _daCasa,
              onChanged: (v) => setState(() => _daCasa = v),
              title: const Text('Conta da casa'),
              subtitle: const Text('Todos os adultos lançam nela'),
            ),
          if (!_daCasa)
            DropdownButtonFormField<Visibilidade>(
              initialValue: _quemVe,
              decoration: const InputDecoration(labelText: 'Quem vê'),
              items: [for (final v in Visibilidade.values) DropdownMenuItem(value: v, child: Text(rotuloVisibilidade(v)))],
              onChanged: (v) => setState(() => _quemVe = v!),
            ),
          if (_erro != null) ...[
            const SizedBox(height: 10),
            Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        TextButton(onPressed: _salvando ? null : _criar, child: const Text('Criar conta')),
      ],
    );
  }
}
