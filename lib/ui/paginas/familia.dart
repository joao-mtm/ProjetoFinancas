import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';

/// Membros, papéis e convites.
class PaginaFamilia extends StatefulWidget {
  const PaginaFamilia({super.key});

  @override
  State<PaginaFamilia> createState() => _PaginaFamiliaState();
}

class _PaginaFamiliaState extends State<PaginaFamilia> {
  List<Map<String, dynamic>> _convites = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _carregarConvites());
  }

  Future<void> _carregarConvites() async {
    final estado = Escopo.ler(context);
    if (estado.eu?.admin != true) return;
    try {
      final r = await estado.repo.convitesAbertos(estado.eu!.familiaId);
      if (mounted) setState(() => _convites = r);
    } on ErroApp {
      // Sem internet: a lista de convites só aparece quando voltar
    }
  }

  Future<void> _acao(Future<void> Function() f, String feito) async {
    try {
      await f();
      if (!mounted) return;
      avisar(context, feito);
      await Escopo.ler(context).recarregar();
      await _carregarConvites();
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    }
  }

  Future<void> _convidar() async {
    final estado = Escopo.ler(context);
    final pedido = await showDialog<(String, Papel)>(context: context, builder: (_) => const _DialogoConvite());
    if (pedido == null || !mounted) return;
    try {
      final codigo = await estado.repo.criarConvite(estado.eu!.familiaId, pedido.$2, pedido.$1);
      if (!mounted) return;
      await _carregarConvites();
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => _DialogoCodigo(codigo: codigo, apelido: pedido.$1));
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    }
  }

  Future<void> _renomear() async {
    final estado = Escopo.ler(context);
    final nome = TextEditingController(text: estado.familia?.nome ?? '');
    final novo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nome da família'),
        content: TextField(
          controller: nome,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nome da família'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Voltar')),
          TextButton(onPressed: () => Navigator.pop(ctx, nome.text), child: const Text('Salvar nome')),
        ],
      ),
    );
    nome.dispose();
    if (novo == null || novo.trim().isEmpty || novo.trim() == estado.familia?.nome) return;
    await _acao(() => estado.repo.renomearFamilia(estado.eu!.familiaId, novo), 'Nome da família salvo.');
  }

  void _abrirMembro(Membro m) {
    final estado = Escopo.ler(context);
    final eu = estado.eu!;
    final souEu = m.id == eu.id;
    final c = Cores.de(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(m.apelido, style: Texto.titulo.copyWith(color: c.tinta)),
          ),
          if (eu.admin)
            for (final p in Papel.values)
              ListTile(
                leading: Icon(p == m.papel ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: p == m.papel ? c.caneta : c.lapis),
                title: Text(rotuloPapel(p)),
                subtitle: Text(_explicaPapel(p)),
                onTap: p == m.papel
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _acao(() => estado.repo.mudarPapel(m.id, p), '${m.apelido} agora é ${rotuloPapel(p).toLowerCase()}.');
                      },
              ),
          if (eu.admin || souEu)
            ListTile(
              leading: Icon(Icons.logout, color: c.vermelho),
              title: Text(souEu ? 'Sair da família' : 'Tirar ${m.apelido} da família',
                  style: TextStyle(color: c.vermelho)),
              onTap: () async {
                Navigator.pop(ctx);
                final ok = await _confirmar(
                  souEu ? 'Sair da família?' : 'Tirar ${m.apelido} da família?',
                  'Os lançamentos já feitos continuam na família.',
                  souEu ? 'Sair' : 'Tirar',
                );
                if (!ok) return;
                if (souEu) {
                  try {
                    await estado.repo.removerMembro(m.id);
                    await estado.escolherFamilia('');
                  } on ErroApp catch (e) {
                    if (mounted) avisar(context, e.mensagem);
                  }
                } else {
                  await _acao(() => estado.repo.removerMembro(m.id), '${m.apelido} saiu da família.');
                }
              },
            ),
          const SizedBox(height: 12),
        ]),
      ),
    );
  }

  Future<bool> _confirmar(String titulo, String texto, String botao) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(botao)),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final eu = estado.eu!;
    return Scaffold(
      appBar: AppBar(
        title: Text(estado.familia?.nome ?? 'Família'),
        actions: [
          if (eu.admin)
            IconButton(tooltip: 'Mudar o nome da família', icon: const Icon(Icons.edit_outlined), onPressed: _renomear),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await estado.recarregar();
          await _carregarConvites();
        },
        child: ListView(children: [
          for (final m in estado.membros)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
              leading: CircleAvatar(
                backgroundColor: c.marcaTexto.withValues(alpha: .45),
                foregroundColor: c.tinta,
                child: Text(m.apelido.characters.first.toUpperCase(), style: Texto.corpoForte),
              ),
              title: Text(m.id == eu.id ? '${m.apelido} (você)' : m.apelido, style: Texto.corpo.copyWith(color: c.tinta)),
              subtitle: Text(rotuloPapel(m.papel), style: Texto.detalhe.copyWith(color: c.lapis)),
              trailing: eu.admin || m.id == eu.id ? Icon(Icons.chevron_right, color: c.lapis) : null,
              onTap: eu.admin || m.id == eu.id ? () => _abrirMembro(m) : null,
            ),
          if (eu.admin) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: OutlinedButton.icon(
                onPressed: _convidar,
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Convidar alguém'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
            ),
            if (_convites.isNotEmpty) ...[
              const TituloSecao('Convites esperando'),
              for (final cv in _convites)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text('${cv['apelido']} · ${cv['codigo']}', style: Texto.corpo.copyWith(color: c.tinta)),
                  subtitle: Text(
                    '${rotuloPapel(Papel.values.byName(cv['papel']))}, vale até ${_diaMes(DateTime.parse(cv['expira_em']).toLocal())}',
                    style: Texto.detalhe.copyWith(color: c.lapis),
                  ),
                  trailing: IconButton(
                    tooltip: 'Cancelar convite',
                    icon: Icon(Icons.close, color: c.lapis),
                    onPressed: () => _acao(() => estado.repo.cancelarConvite(cv['id']), 'Convite cancelado.'),
                  ),
                ),
            ],
          ],
          const SizedBox(height: 32),
        ]),
      ),
    );
  }
}

String _diaMes(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

String _explicaPapel(Papel p) => switch (p) {
      Papel.admin => 'Convida, muda papéis e define o orçamento',
      Papel.adulto => 'Lança e vê as contas da família',
      Papel.dependente => 'Vê e lança só na própria mesada',
    };

class _DialogoConvite extends StatefulWidget {
  const _DialogoConvite();

  @override
  State<_DialogoConvite> createState() => _DialogoConviteState();
}

class _DialogoConviteState extends State<_DialogoConvite> {
  final _apelido = TextEditingController();
  Papel _papel = Papel.adulto;

  @override
  void dispose() {
    _apelido.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Convidar alguém'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _apelido,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nome ou apelido'),
        ),
        const SizedBox(height: 12),
        RadioGroup<Papel>(
          groupValue: _papel,
          onChanged: (v) => setState(() => _papel = v!),
          child: Column(children: [
            for (final p in Papel.values)
              RadioListTile<Papel>(
                contentPadding: EdgeInsets.zero,
                value: p,
                title: Text(rotuloPapel(p)),
                subtitle: Text(_explicaPapel(p)),
              ),
          ]),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        TextButton(
          onPressed: () {
            if (_apelido.text.trim().isEmpty) return;
            Navigator.pop(context, (_apelido.text.trim(), _papel));
          },
          child: const Text('Gerar código'),
        ),
      ],
    );
  }
}

class _DialogoCodigo extends StatelessWidget {
  const _DialogoCodigo({required this.codigo, required this.apelido});

  final String codigo;
  final String apelido;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return AlertDialog(
      title: Text('Código para $apelido'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        // No web o SelectableText não entra na acessibilidade: o rótulo deixa o código legível
        Semantics(
          label: codigo,
          excludeSemantics: true,
          child: SelectableText(codigo, style: Texto.valor.copyWith(color: c.caneta, letterSpacing: 8)),
        ),
        const SizedBox(height: 12),
        Text('Vale por 7 dias e só uma vez. $apelido cria a conta no app e escolhe “Tenho um código de convite”.',
            style: Texto.corpo.copyWith(color: c.lapis)),
      ]),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: codigo));
            if (context.mounted) avisar(context, 'Código copiado.');
          },
          child: const Text('Copiar código'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Pronto')),
      ],
    );
  }
}
