import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../core/orcamento.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';

/// Limite por categoria no mês. Administradores definem; os outros acompanham.
class PaginaOrcamento extends StatelessWidget {
  const PaginaOrcamento({super.key});

  Future<void> _definir(BuildContext context, Categoria cat, int? atual) async {
    final estado = Escopo.ler(context);
    final valor = TextEditingController(text: atual == null ? '' : formatarReais(atual, comSimbolo: false));
    final r = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Limite de ${cat.nome}'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Para ${estado.mes.rotulo()}.', style: Texto.detalhe.copyWith(color: Cores.de(ctx).lapis)),
          const SizedBox(height: 12),
          CampoValor(controller: valor, rotulo: 'Limite', autofocus: true),
        ]),
        actions: [
          if (atual != null) TextButton(onPressed: () => Navigator.pop(ctx, 0), child: const Text('Tirar limite')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Voltar')),
          TextButton(onPressed: () => Navigator.pop(ctx, centavosDoTexto(valor.text)), child: const Text('Salvar')),
        ],
      ),
    );
    valor.dispose();
    if (r == null) return;
    try {
      await estado.repo.definirLimite(estado.eu!.familiaId, cat.id, estado.mes, r == 0 ? null : r);
      await estado.recarregar();
    } on ErroApp catch (e) {
      if (context.mounted) avisar(context, e.mensagem);
    }
  }

  Future<void> _copiar(BuildContext context) async {
    final estado = Escopo.ler(context);
    try {
      final n = await estado.repo.copiarLimites(estado.eu!.familiaId, estado.mes.anterior, estado.mes);
      await estado.recarregar();
      if (!context.mounted) return;
      avisar(context, n == 0 ? '${estado.mes.anterior.rotulo()} não tinha limites.' : '$n limites copiados.');
    } on ErroApp catch (e) {
      if (context.mounted) avisar(context, e.mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final admin = estado.eu!.admin;
    final resumo = estado.resumoMes;
    final linhas = {for (final l in estado.orcamento) l.categoriaId: l};
    final categorias = estado.categorias.where((k) => !k.receita).toList()
      ..sort((a, b) {
        // Com limite primeiro, na ordem de mais cheio
        final la = linhas[a.id], lb = linhas[b.id];
        final fa = la?.limite == null ? -1.0 : fracao(la!.gasto, la.limite);
        final fb = lb?.limite == null ? -1.0 : fracao(lb!.gasto, lb.limite);
        return fb.compareTo(fa);
      });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Orçamento'),
        actions: [SeletorMes(mes: estado.mes, onMudar: estado.mudarMes)],
      ),
      body: RefreshIndicator(
        onRefresh: estado.recarregar,
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: resumo.temLimites
                ? Text(
                    'Limites somam ${formatarReais(resumo.totalLimites)}. '
                    '${resumo.restante >= 0 ? 'Restam ${formatarReais(resumo.restante)}.' : 'Passou ${formatarReais(-resumo.restante)}.'}',
                    style: Texto.corpo.copyWith(color: c.tinta),
                  )
                : Text(
                    admin
                        ? 'Nenhum limite em ${estado.mes.rotulo()}. Toque numa categoria para definir quanto a família pode gastar nela.'
                        : 'Nenhum limite em ${estado.mes.rotulo()}. Quem define é um administrador da família.',
                    style: Texto.corpo.copyWith(color: c.lapis),
                  ),
          ),
          if (admin && !resumo.temLimites)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: OutlinedButton.icon(
                onPressed: () => _copiar(context),
                icon: const Icon(Icons.content_copy_outlined),
                label: Text('Copiar limites de ${estado.mes.anterior.rotulo()}'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
            ),
          const SizedBox(height: 12),
          for (final k in categorias)
            _LinhaCategoria(
              categoria: k,
              linha: linhas[k.id],
              onTap: admin ? () => _definir(context, k, linhas[k.id]?.limite) : null,
            ),
          const SizedBox(height: 120),
        ]),
      ),
    );
  }
}

class _LinhaCategoria extends StatelessWidget {
  const _LinhaCategoria({required this.categoria, required this.linha, this.onTap});

  final Categoria categoria;
  final LinhaOrcamento? linha;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final gasto = linha?.gasto ?? 0;
    final limite = linha?.limite;
    final estourou = estadoDoLimite(gasto, limite) == EstadoLimite.estourado;
    return Semantics(
      button: onTap != null,
      child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
        child: Row(children: [
          SeloCategoria(categoria: categoria),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(categoria.nome, style: Texto.corpo.copyWith(color: c.tinta))),
                Text(
                  limite == null
                      ? (gasto > 0 ? formatarReais(gasto) : 'sem limite')
                      : '${formatarReaisCurto(gasto)} de ${formatarReaisCurto(limite)}',
                  style: Texto.detalheForte.copyWith(color: estourou ? c.vermelho : (limite == null ? c.lapis : c.tinta)),
                ),
              ]),
              if (limite != null) ...[
                const SizedBox(height: 6),
                MarcaTexto(gasto: gasto, limite: limite, altura: 12),
              ],
            ]),
          ),
        ]),
      ),
    ),
    );
  }
}
