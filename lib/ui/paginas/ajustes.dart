import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../../estado.dart';
import '../../servicos/aparelho.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'categorias.dart';
import 'dados.dart';
import 'editar_conta.dart';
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

  Future<void> _mudarAvisoFatura(bool ligar) async {
    final aviso = AvisoFaturas();
    if (ligar) {
      if (!await aviso.ligar()) {
        if (mounted) avisar(context, 'Libere as notificações do app nas configurações do celular.');
        return;
      }
    } else {
      await aviso.cancelar();
    }
    await _gravar(_prefs.copiar(avisoFaturaLigado: ligar));
    // Agenda já, sem esperar a próxima recarga
    if (ligar && mounted) await Escopo.ler(context).recarregar();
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
    final arquivadas = estado.contas.where((k) => k.arquivada && podeEditarConta(k, eu)).toList();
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
                if (k.cartao && !k.temFatura) 'sem dias da fatura',
              ].join(' · '),
              style: Texto.detalhe.copyWith(color: c.lapis),
            ),
            trailing: Text(formatarReais(estado.saldoDe(k)), style: Texto.corpoForte.copyWith(color: c.tinta)),
            onTap: podeEditarConta(k, eu) || podeLancarNaConta(k, eu) ? () => abrirEditarConta(context, k) : null,
          ),
        if (arquivadas.isNotEmpty)
          ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 20),
            shape: const Border(),
            title: Text('Arquivadas (${arquivadas.length})', style: Texto.corpo.copyWith(color: c.lapis)),
            children: [
              for (final k in arquivadas)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(k.nome, style: Texto.corpo.copyWith(color: c.lapis)),
                  subtitle: Text(rotuloTipoConta(k.tipo), style: Texto.detalhe.copyWith(color: c.lapis)),
                  onTap: () => abrirEditarConta(context, k),
                ),
            ],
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
        const TituloSecao('Dados'),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Icon(Icons.file_upload_outlined, color: c.caneta),
          title: const Text('Importar extrato'),
          subtitle: const Text('Do banco ou da fatura do cartão (OFX ou CSV)'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => abrirImportar(context),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Icon(Icons.file_download_outlined, color: c.caneta),
          title: const Text('Exportar lançamentos'),
          subtitle: const Text('Planilha CSV do mês, do ano ou de tudo'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => abrirExportar(context),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Icon(Icons.auto_awesome_outlined, color: c.caneta),
          title: const Text('Categorias lembradas'),
          subtitle: Text('${estado.lembradas.length} estabelecimentos'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => abrirCategoriasLembradas(context),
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
          if (estado.contas.any((k) => k.cartao))
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              value: _prefs.avisoFaturaLigado,
              onChanged: _mudarAvisoFatura,
              title: const Text('Aviso de vencimento da fatura'),
              subtitle: const Text('Avisa às 9h da véspera, se ainda faltar pagar'),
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
  final _limite = TextEditingController();
  final _fecha = TextEditingController();
  final _vence = TextEditingController();
  TipoConta _tipo = TipoConta.corrente;
  bool _daCasa = false;
  Visibilidade _quemVe = Visibilidade.familia;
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

  Future<void> _criar() async {
    if (_nome.text.trim().isEmpty) {
      setState(() => _erro = 'Dê um nome para a conta.');
      return;
    }
    if (_tipo == TipoConta.cartao) {
      final e = CamposCartao.validar(_fecha, _vence);
      if (e != null) {
        setState(() => _erro = e);
        return;
      }
    }
    setState(() => _salvando = true);
    final e = widget.estado;
    final limite = centavosDoTexto(_limite.text);
    try {
      await e.repo.criarConta(
        familiaId: e.eu!.familiaId,
        donoId: _daCasa ? null : e.eu!.id,
        tipo: _tipo,
        nome: _nome.text,
        visivelPara: _daCasa ? Visibilidade.familia : _quemVe,
        diaFechamento: CamposCartao.diaDe(_fecha),
        diaVencimento: CamposCartao.diaDe(_vence),
        limite: limite > 0 ? limite : null,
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
    final cartao = _tipo == TipoConta.cartao;
    return AlertDialog(
      title: const Text('Nova conta'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Tipo', style: Texto.detalheForte.copyWith(color: c.lapis)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in TipoConta.values.where((t) => t != TipoConta.mesada))
              ChoiceChip(
                label: Text(_rotuloCurto(t)),
                selected: _tipo == t,
                onSelected: (_) => setState(() => _tipo = t),
              ),
          ]),
          const SizedBox(height: 14),
          TextField(
            controller: _nome,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Nome',
              hintText: cartao ? 'Nubank, Itaú Visa' : 'Itaú, Cofrinho',
            ),
          ),
          if (cartao) ...[
            const SizedBox(height: 12),
            CamposCartao(limite: _limite, fecha: _fecha, vence: _vence),
          ],
          if (widget.estado.eu!.admin)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _daCasa,
              onChanged: (v) => setState(() => _daCasa = v),
              title: Text(cartao ? 'Cartão da casa' : 'Conta da casa'),
              subtitle: Text(cartao ? 'Todos os adultos lançam nele' : 'Todos os adultos lançam nela'),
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

  String _rotuloCurto(TipoConta t) => switch (t) {
        TipoConta.corrente => 'Corrente',
        TipoConta.cartao => 'Cartão',
        _ => rotuloTipoConta(t),
      };
}
