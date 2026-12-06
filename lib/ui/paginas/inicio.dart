import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../core/filtro.dart';
import '../../core/orcamento.dart';
import '../../data/modelos.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'editar_lancamento.dart';

/// O painel: quanto ainda dá para gastar no mês.
class PaginaInicio extends StatelessWidget {
  const PaginaInicio({super.key, required this.verTodos, required this.verOrcamento});

  final VoidCallback verTodos;
  final VoidCallback verOrcamento;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final eu = estado.eu!;
    final dependente = eu.papel == Papel.dependente;
    final resumo = estado.resumoMes;
    final mostraOrcamento = resumo.temLimites && (estado.visao == Visao.familia || dependente);
    final ultimos = estado.lancamentosVisiveis.take(5).toList();
    final perto = pertoDoLimite(estado.orcamento);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await estado.sincronizar();
            await estado.recarregar();
          },
          child: ListView(padding: EdgeInsets.zero, children: [
            // Cabeçalho: família, mês e o filtro Eu / Família
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
              child: Row(children: [
                Expanded(
                  child: Text(estado.familia?.nome ?? '',
                      style: Texto.detalheForte.copyWith(color: c.lapis), overflow: TextOverflow.ellipsis),
                ),
                SeletorMes(mes: estado.mes, onMudar: estado.mudarMes),
              ]),
            ),
            if (!dependente)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: SegmentedButton<Visao>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: Visao.eu, label: Text('Eu')),
                    ButtonSegment(value: Visao.familia, label: Text('Família')),
                  ],
                  selected: {estado.visao},
                  onSelectionChanged: (s) => estado.mudarVisao(s.first),
                ),
              ),
            if (estado.erro != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Text(estado.erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
              ),

            // O número principal
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
              child: mostraOrcamento
                  ? _HeroiOrcamento(resumo: resumo, mes: estado.mes.rotulo())
                  : _HeroiGasto(
                      gasto: estado.gastoNaVisao,
                      mes: estado.mes.rotulo(),
                      eu: estado.visao == Visao.eu,
                      podeDefinir: eu.admin && !resumo.temLimites,
                      aoDefinir: verOrcamento,
                    ),
            ),
            _LinhaSaldo(saldo: estado.saldoNaVisao, entrou: estado.receitaNaVisao),

            _AvisosDaFila(),

            if (perto.isNotEmpty && (estado.visao == Visao.familia || dependente)) ...[
              TituloSecao('Perto do limite', acao: TextButton(onPressed: verOrcamento, child: const Text('Orçamento'))),
              for (final l in perto) _LinhaLimite(linha: l, categoria: estado.categoriasPorId[l.categoriaId]),
            ],

            TituloSecao('Últimos lançamentos',
                acao: ultimos.isEmpty ? null : TextButton(onPressed: verTodos, child: const Text('Ver todos'))),
            if (ultimos.isEmpty)
              Vazio(estado.contasParaLancarAgora.isEmpty
                  ? 'Nenhum lançamento este mês.'
                  : 'Nenhum lançamento este mês. Toque no + e lance em dois toques: o valor e a categoria.'),
            for (final t in ultimos)
              LinhaLancamento(
                t: t,
                categoria: estado.categoriasPorId[t.categoriaId],
                detalhe: estado.detalheDe(t),
                onTap: () => abrirLancamento(context, t),
              ),
            const SizedBox(height: 120),
          ]),
        ),
      ),
    );
  }
}

class _HeroiOrcamento extends StatelessWidget {
  const _HeroiOrcamento({required this.resumo, required this.mes});

  final ResumoMes resumo;
  final String mes;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estourou = resumo.restante < 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(estourou ? 'Passou do orçamento de $mes em' : 'Ainda dá para gastar em $mes',
          style: Texto.corpo.copyWith(color: c.tinta)),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          formatarReais(resumo.restante.abs()),
          style: Texto.valor.copyWith(fontSize: 48, color: estourou ? c.vermelho : c.tinta),
        ),
      ),
      const SizedBox(height: 12),
      MarcaTexto(gasto: resumo.gastoNoOrcamento, limite: resumo.totalLimites, altura: 18),
      const SizedBox(height: 8),
      Text(
        '${formatarReais(resumo.gastoNoOrcamento)} gastos de ${formatarReais(resumo.totalLimites)}'
        '${resumo.gastoForaDoOrcamento > 0 ? ' · mais ${formatarReais(resumo.gastoForaDoOrcamento)} sem limite' : ''}',
        style: Texto.detalhe.copyWith(color: c.lapis),
      ),
    ]);
  }
}

class _HeroiGasto extends StatelessWidget {
  const _HeroiGasto({
    required this.gasto,
    required this.mes,
    required this.eu,
    required this.podeDefinir,
    required this.aoDefinir,
  });

  final int gasto;
  final String mes;
  final bool eu;
  final bool podeDefinir;
  final VoidCallback aoDefinir;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(eu ? 'Você gastou em $mes' : 'A família gastou em $mes', style: Texto.corpo.copyWith(color: c.tinta)),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(formatarReais(-gasto), style: Texto.valor.copyWith(fontSize: 48, color: c.tinta)),
      ),
      if (podeDefinir && !eu) ...[
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: aoDefinir,
          child: const Text('Definir limites do mês'),
        ),
      ],
    ]);
  }
}

/// Saldo das contas logo abaixo do número principal: vermelho se negativo, verde se positivo.
class _LinhaSaldo extends StatelessWidget {
  const _LinhaSaldo({required this.saldo, required this.entrou});

  final int saldo;
  final int entrou;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final cor = saldo < 0 ? c.vermelho : (saldo > 0 ? c.receita : c.lapis);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: cor, width: 3)),
          color: cor.withValues(alpha: .06),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Saldo nas contas', style: Texto.detalhe.copyWith(color: c.lapis)),
              Text(
                saldo < 0 ? 'negativo' : (saldo > 0 ? 'positivo' : 'zerado'),
                style: Texto.detalheForte.copyWith(color: cor),
              ),
              if (entrou > 0)
                Text('entrou ${formatarReais(entrou)} no mês', style: Texto.detalhe.copyWith(color: c.lapis)),
            ]),
          ),
          Text(formatarReais(saldo), style: Texto.titulo.copyWith(color: cor)),
        ]),
      ),
    );
  }
}

class _LinhaLimite extends StatelessWidget {
  const _LinhaLimite({required this.linha, required this.categoria});

  final LinhaOrcamento linha;
  final Categoria? categoria;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estourou = linha.estado == EstadoLimite.estourado;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(categoria?.nome ?? 'Categoria', style: Texto.corpo.copyWith(color: c.tinta))),
          Text(
            estourou
                ? 'passou ${formatarReais(linha.gasto - linha.limite!)}'
                : 'resta ${formatarReais(linha.limite! - linha.gasto)}',
            style: Texto.detalheForte.copyWith(color: estourou ? c.vermelho : c.tinta),
          ),
        ]),
        const SizedBox(height: 6),
        MarcaTexto(gasto: linha.gasto, limite: linha.limite, altura: 12),
      ]),
    );
  }
}

/// Lançamentos que ainda estão só no celular, ou que o servidor recusou.
class _AvisosDaFila extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final fila = estado.fila;
    if (fila.pendentes.isEmpty && fila.revisar.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 0),
      child: Column(children: [
        if (fila.pendentes.isNotEmpty)
          ListTile(
            leading: Icon(Icons.cloud_off_outlined, color: c.lapis),
            title: Text(
              fila.pendentes.length == 1
                  ? '1 lançamento esperando internet'
                  : '${fila.pendentes.length} lançamentos esperando internet',
              style: Texto.corpo.copyWith(color: c.tinta),
            ),
            trailing: fila.enviando
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : TextButton(onPressed: estado.sincronizar, child: const Text('Enviar')),
          ),
        for (final item in fila.revisar)
          ListTile(
            leading: Icon(Icons.error_outline, color: c.vermelho),
            title: Text(
              'Não foi aceito: ${formatarReais((item.dados['valor_centavos'] as num).toInt())}',
              style: Texto.corpo.copyWith(color: c.tinta),
            ),
            subtitle: Text(item.motivo ?? '', style: Texto.detalhe.copyWith(color: c.lapis)),
            trailing: PopupMenuButton<String>(
              tooltip: 'O que fazer',
              onSelected: (v) async {
                if (v == 'tentar') {
                  await fila.tentarDeNovo(item.id);
                  await estado.sincronizar();
                } else {
                  await fila.remover(item.id);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'tentar', child: Text('Tentar de novo')),
                PopupMenuItem(value: 'apagar', child: Text('Apagar')),
              ],
            ),
          ),
      ]),
    );
  }
}
