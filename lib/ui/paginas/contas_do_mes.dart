/// Contas do mês (gastos fixos e faturas), previsão do saldo e os blocos do Início.
library;

import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/dinheiro.dart';
import '../../core/filtro.dart';
import '../../core/mes.dart';
import '../../core/previsao.dart';
import '../../core/relatorio.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart' show ErroApp;
import '../../estado.dart';
import '../../servicos/aparelho.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'fatura.dart';

Future<void> abrirContasDoMes(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PaginaContasDoMes()));

Future<void> abrirPrevisao(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PaginaPrevisao()));

/// Gastos fixos sendo lançados agora: um segundo toque em "Paguei" não lança de novo.
final _lancando = <String>{};

/// Lança o gasto fixo (ou a receita fixa) deste mês. [valor] diferente do combinado vale só desta vez.
Future<void> pagarGastoFixo(BuildContext context, ContaDoMes conta, {int? valor}) async {
  final estado = Escopo.ler(context);
  final eu = estado.eu!;
  final messenger = ScaffoldMessenger.of(context);
  final r = estado.recorrentes.where((r) => r.id == conta.recorrenteId).firstOrNull;
  if (r == null || !_lancando.add(r.id)) {
    if (r == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Este gasto fixo não existe mais.')));
    }
    return;
  }
  final mes = Mes.atual();
  final bool enviado;
  try {
    enviado = await estado.lancarVarios([
    Transacao(
      id: const Uuid().v4(),
      familiaId: eu.familiaId,
      contaId: r.contaId,
      categoriaId: r.categoriaId,
      autorId: eu.id,
      paraQuemId: r.paraQuemId,
      tipo: r.tipo,
      valor: valor ?? r.valor,
      data: r.dataNoMes(mes.ano, mes.mes),
      descricao: r.descricao,
      daFamilia: false,
      versao: 1,
      recorrenteId: r.id,
    ),
    ]);
  } finally {
    _lancando.remove(r.id);
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(enviado
          ? '${r.descricao} marcado como ${r.tipo == TipoTransacao.receita ? 'recebido' : 'pago'}.'
          : 'Salvo no celular. Envia sozinho quando a internet voltar.'),
    ));
}

/// Quem pode lançar na conta do gasto fixo pode marcar como pago.
bool _podePagar(EstadoApp estado, ContaDoMes c) =>
    c.origem != OrigemConta.fatura && estado.contasParaLancarAgora.any((k) => k.id == c.contaId);

String _quando(ContaDoMes c, DateTime hoje) {
  final dia = 'dia ${c.data.day}';
  return switch (c.situacao(hoje)) {
    SituacaoConta.hoje => 'vence hoje',
    SituacaoConta.atrasada => 'venceu dia ${c.data.day}${c.data.month != hoje.month ? '/${c.data.month}' : ''}',
    _ => dia,
  };
}

// ---------------------------------------------------------------------------
// Blocos do Início
// ---------------------------------------------------------------------------

/// "Previsão do fim de dezembro" e as próximas contas a pagar. Só no mês atual.
class BlocosDePrevisao extends StatelessWidget {
  const BlocosDePrevisao({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final hoje = DateTime.now();
    if (estado.mes != Mes.atual()) return const SizedBox.shrink();
    final contas = estado.contasDoMes(hoje: hoje);
    final previsao = estado.previsao(hoje: hoje);
    final saidas = contas.where((x) => x.origem != OrigemConta.receita).toList();
    final aPagar = saidas.where((x) => !x.pago).take(3).toList();
    final negativo = previsao.noFimDoMes < 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Semantics(
          button: true,
          label: 'Previsão do fim de ${Mes.de(hoje).nome}',
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => abrirPrevisao(context),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: c.caneta.withValues(alpha: .06), borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('Previsão do fim de ${Mes.de(hoje).nome}', style: Texto.corpoForte.copyWith(color: c.tinta))),
                  Icon(Icons.chevron_right, color: c.lapis),
                ]),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(formatarReais(previsao.noFimDoMes),
                      style: Texto.valor.copyWith(fontSize: 32, color: negativo ? c.vermelho : c.tinta)),
                ),
                const SizedBox(height: 2),
                Text(
                  _resumoPrevisao(previsao, ultimoDiaDoMes(hoje)),
                  style: Texto.detalhe.copyWith(color: c.lapis),
                ),
              ]),
            ),
          ),
        ),
      ),
      if (saidas.isNotEmpty) ...[
        TituloSecao('A pagar',
            acao: TextButton(onPressed: () => abrirContasDoMes(context), child: const Text('Ver todas'))),
        if (aPagar.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text('Tudo pago por enquanto.', style: Texto.corpo.copyWith(color: c.lapis)),
          ),
        for (final conta in aPagar) LinhaConta(conta: conta, hoje: hoje, compacta: true),
      ],
    ]);
  }
}

String _resumoPrevisao(Previsao p, int ultimoDia) {
  final sai = p.fixosFaltam + p.faturasFaltam;
  final partes = [
    if (sai > 0) 'depois de pagar ${formatarReais(sai)}',
    if (p.receitasFaltam > 0) '${sai > 0 ? 'e ' : ''}receber ${formatarReais(p.receitasFaltam)}',
  ];
  return partes.isEmpty ? 'só com o que já está combinado' : '${partes.join(' ')} até o dia $ultimoDia';
}

/// Uma conta a pagar (ou paga) na lista.
class LinhaConta extends StatelessWidget {
  const LinhaConta({super.key, required this.conta, required this.hoje, this.compacta = false});

  final ContaDoMes conta;
  final DateTime hoje;

  /// No Início: sem o "paga" e sem chip de fatura.
  final bool compacta;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final situacao = conta.situacao(hoje);
    final fatura = conta.origem == OrigemConta.fatura;
    final receita = conta.origem == OrigemConta.receita;
    final cor = fatura ? c.caneta : Color((estado.categoriasPorId[conta.categoriaId]?.cor) ?? c.caneta.toARGB32());
    final podePagar = !conta.pago && _podePagar(estado, conta);
    final destaque = situacao == SituacaoConta.hoje || situacao == SituacaoConta.atrasada;

    Widget? fim;
    if (conta.pago) {
      fim = Text(receita ? 'recebido' : 'pago', style: Texto.detalheForte.copyWith(color: c.receita));
    } else if (podePagar) {
      fim = destaque
          ? FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14)),
              onPressed: () => pagarGastoFixo(context, conta),
              child: Text(receita ? 'Recebi' : 'Paguei'),
            )
          : OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14)),
              onPressed: () => pagarGastoFixo(context, conta),
              child: Text(receita ? 'Recebi' : 'Paguei'),
            );
    }

    return Opacity(
      opacity: conta.pago ? .62 : 1,
      child: Semantics(
        container: true,
        child: InkWell(
          onTap: () => _abrir(context, estado),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: cor.withValues(alpha: .14), shape: BoxShape.circle),
                child: Icon(
                  conta.pago ? Icons.check : (fatura ? Icons.credit_card_outlined : iconeDaCategoria(estado.categoriasPorId[conta.categoriaId]?.icone)),
                  size: 19,
                  color: conta.pago ? c.receita : cor,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(conta.nome, style: Texto.corpo.copyWith(color: c.tinta), overflow: TextOverflow.ellipsis),
                  Text(
                    '${_quando(conta, hoje)} · ${formatarReais(conta.valor)}',
                    style: Texto.detalhe.copyWith(
                        color: situacao == SituacaoConta.atrasada ? c.vermelho : c.lapis,
                        fontWeight: destaque ? FontWeight.w600 : FontWeight.w400),
                  ),
                ]),
              ),
              if (fim != null) ...[const SizedBox(width: 8), fim],
            ]),
          ),
        ),
      ),
    );
  }

  void _abrir(BuildContext context, EstadoApp estado) {
    if (conta.origem == OrigemConta.fatura) {
      final cartao = estado.contasPorId[conta.contaId];
      if (cartao != null) abrirFatura(context, cartao, mes: lerMesIso(conta.faturaMes));
    } else if (!conta.pago && _podePagar(estado, conta)) {
      showDialog<void>(context: context, builder: (_) => _PagarComOutroValor(conta: conta));
    }
  }
}

Mes? lerMesIso(String? iso) {
  if (iso == null) return null;
  final d = lerDataIso(iso);
  return Mes.de(d);
}

/// Toque na linha: confirma o valor deste mês (a conta de luz veio diferente) e marca como pago.
class _PagarComOutroValor extends StatefulWidget {
  const _PagarComOutroValor({required this.conta});

  final ContaDoMes conta;

  @override
  State<_PagarComOutroValor> createState() => _PagarComOutroValorState();
}

class _PagarComOutroValorState extends State<_PagarComOutroValor> {
  late final _valor = TextEditingController(text: formatarReais(widget.conta.valor, comSimbolo: false));

  @override
  void dispose() {
    _valor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final centavos = centavosDoTexto(_valor.text);
    return AlertDialog(
      title: Text(widget.conta.nome),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        CampoValor(controller: _valor, rotulo: 'Valor deste mês', autofocus: true),
        const SizedBox(height: 8),
        Text('O valor combinado fica como está para os próximos meses.',
            style: Texto.detalhe.copyWith(color: Cores.de(context).lapis)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: centavos <= 0
              ? null
              : () {
                  Navigator.pop(context);
                  pagarGastoFixo(context, widget.conta, valor: centavos);
                },
          child: const Text('Paguei'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Contas do mês
// ---------------------------------------------------------------------------

class PaginaContasDoMes extends StatelessWidget {
  const PaginaContasDoMes({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final hoje = DateTime.now();
    final contas = estado.contasDoMes(hoje: hoje);
    final saidas = contas.where((x) => x.origem != OrigemConta.receita);
    final total = saidas.fold(0, (s, x) => s + x.valor);
    final pago = saidas.where((x) => x.pago).fold(0, (s, x) => s + x.valor);
    final faltam = total - pago;

    List<ContaDoMes> grupo(bool Function(ContaDoMes) f) => contas.where(f).toList();
    final atrasadas = grupo((x) => x.situacao(hoje) == SituacaoConta.atrasada);
    final deHoje = grupo((x) => x.situacao(hoje) == SituacaoConta.hoje);
    final proximas = grupo((x) => x.situacao(hoje) == SituacaoConta.aVencer);
    final pagas = grupo((x) => x.pago);

    Widget secao(String titulo, List<ContaDoMes> lista) => lista.isEmpty
        ? const SizedBox.shrink()
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 2),
              child: Text(titulo.toUpperCase(),
                  style: Texto.detalheForte.copyWith(color: c.lapis, letterSpacing: .4, fontSize: 13)),
            ),
            for (final x in lista) LinhaConta(conta: x, hoje: hoje),
          ]);

    return Scaffold(
      appBar: AppBar(title: const Text('Contas do mês'), actions: [
        IconButton(
          tooltip: 'Avisos de vencimento',
          icon: const Icon(Icons.notifications_outlined),
          onPressed: () => showDialog<void>(context: context, builder: (_) => const _AvisosDeContas()),
        ),
      ]),
      body: contas.isEmpty
          ? const Vazio('Nenhuma conta neste mês. Cadastre gastos fixos em Ajustes.')
          : ListView(padding: const EdgeInsets.only(bottom: 32), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Text(
                  '${Mes.de(hoje).nome} · faltam ${formatarReais(faltam)} de ${formatarReais(total)}',
                  style: Texto.detalhe.copyWith(color: c.lapis),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: total == 0 ? 0 : pago / total,
                    minHeight: 10,
                    color: c.receita,
                    backgroundColor: c.linha,
                  ),
                ),
              ),
              secao('Atrasadas', atrasadas),
              secao('Hoje', deHoje),
              secao('Próximas', proximas),
              secao('Já pagas', pagas),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Text(
                  'Paguei (ou Recebi) lança na conta do fixo, no valor combinado, e muda para "pago". '
                  'Toque na linha para pagar com outro valor. A fatura do cartão se paga pela tela da fatura.',
                  style: Texto.detalhe.copyWith(color: c.lapis),
                ),
              ),
            ]),
    );
  }
}

/// Liga e desliga o aviso das 9h nos dias de vencimento (só no app Android).
class _AvisosDeContas extends StatefulWidget {
  const _AvisosDeContas();

  @override
  State<_AvisosDeContas> createState() => _AvisosDeContasState();
}

class _AvisosDeContasState extends State<_AvisosDeContas> {
  PreferenciasAparelho? _prefs;

  @override
  void initState() {
    super.initState();
    PreferenciasAparelho.ler().then((p) {
      if (mounted) setState(() => _prefs = p);
    });
  }

  Future<void> _mudar(bool ligar) async {
    final prefs = _prefs!;
    final aviso = AvisoContas();
    if (ligar) {
      if (!await aviso.ligar()) {
        if (mounted) avisar(context, 'Libere as notificações do app nas configurações do celular.');
        return;
      }
    } else {
      await aviso.cancelar();
    }
    final novas = prefs.copiar(avisoContasLigado: ligar);
    await novas.gravar();
    if (!mounted) return;
    setState(() => _prefs = novas);
    // Agenda já, sem esperar a próxima recarga
    if (ligar) await Escopo.ler(context).recarregar();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    return AlertDialog(
      title: const Text('Avisos de vencimento'),
      content: !ehAndroid
          ? const Text('Os avisos funcionam só no app do Android. Aqui no site, as contas a pagar aparecem no Início.')
          : prefs == null
              ? const SizedBox(height: 40, child: Center(child: CircularProgressIndicator()))
              : SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Avisar no dia, às 9h'),
                  subtitle: const Text('Só dos gastos fixos que ainda não foram pagos.'),
                  value: prefs.avisoContasLigado,
                  onChanged: _mudar,
                ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
    );
  }
}

// ---------------------------------------------------------------------------
// Previsão do mês
// ---------------------------------------------------------------------------

class PaginaPrevisao extends StatefulWidget {
  const PaginaPrevisao({super.key});

  @override
  State<PaginaPrevisao> createState() => _PaginaPrevisaoState();
}

class _PaginaPrevisaoState extends State<PaginaPrevisao> {
  Future<int?>? _media;
  String? _chave;

  /// Gasto médio por dia fora dos gastos fixos nos últimos 3 meses. Nulo sem internet ou sem histórico.
  Future<int?> _buscarMedia(EstadoApp e) async {
    try {
      final atual = Mes.atual();
      final linhas = await e.repo.relatorio(e.eu!.familiaId, atual.mais(-3), atual.mais(-1), porCategoria: false);
      final daVisao = filtrarRelatorio(linhas,
          visao: e.visao, contas: e.contasPorId, membros: e.membrosPorId, meuMembroId: e.eu!.id);
      return mediaDoDiaADia(evolucao(daVisao, atual.mais(-1), n: 3, atual: atual), fixosPorMes: e.fixosPorMes);
    } on ErroApp {
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final hoje = DateTime.now();
    final chave = '${estado.versao}-${estado.visao.name}-${dataIso(hoje)}';
    if (chave != _chave) {
      _chave = chave;
      _media = _buscarMedia(estado);
    }
    final base = estado.previsao(hoje: hoje);

    return Scaffold(
      appBar: AppBar(title: const Text('Previsão do mês')),
      body: FutureBuilder<int?>(
        future: _media,
        builder: (context, snap) {
          final previsao = estado.previsao(hoje: hoje, mediaDia: snap.data);
          final carregando = snap.connectionState != ConnectionState.done;
          return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('em ${ultimoDiaDoMes(hoje)} de ${Mes.de(hoje).nome} você deve ter',
                    style: Texto.detalhe.copyWith(color: c.lapis)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(formatarReais(base.noFimDoMes),
                      style: Texto.valor.copyWith(color: base.noFimDoMes < 0 ? c.vermelho : c.tinta)),
                ),
                Text('contando só o que já está combinado', style: Texto.detalhe.copyWith(color: c.lapis)),
              ]),
            ),
            const SizedBox(height: 16),
            _Caixa(children: [
              _ContaPrevisao('Saldo hoje', base.saldoHoje, sinal: 0),
              if (base.fixosFaltam > 0) _ContaPrevisao('Gastos fixos que faltam', base.fixosFaltam, sinal: -1),
              if (base.faturasFaltam > 0) _ContaPrevisao('Faturas que vencem', base.faturasFaltam, sinal: -1),
              if (base.receitasFaltam > 0) _ContaPrevisao('Receitas previstas', base.receitasFaltam, sinal: 1),
              if (base.reservado > 0) _ContaPrevisao('Guardado em metas', base.reservado, sinal: -1),
              const Divider(height: 20, thickness: 2),
              _ContaPrevisao('No fim do mês', base.noFimDoMes, sinal: 0, forte: true),
            ]),
            _Caixa(destaque: true, children: [
              Text('E o dia a dia?', style: Texto.corpoForte.copyWith(color: c.tinta)),
              const SizedBox(height: 4),
              if (carregando)
                Text('Calculando a média dos últimos meses…', style: Texto.detalhe.copyWith(color: c.lapis))
              else if (previsao.mediaDia == null)
                Text('Sem meses fechados ou sem internet para calcular a média do dia a dia.',
                    style: Texto.detalhe.copyWith(color: c.lapis))
              else ...[
                Text(
                  'Mercado, restaurante e outros gastos que não são fixos. Nos últimos 3 meses você gastou em média '
                  '${formatarReais(previsao.mediaDia!)} por dia.',
                  style: Texto.detalhe.copyWith(color: c.lapis),
                ),
                const SizedBox(height: 10),
                _ContaPrevisao('Mais ${previsao.diasRestantes} dias nesse ritmo', previsao.diaADia!, sinal: -1),
                const Divider(height: 20, thickness: 2),
                _ContaPrevisao('Estimativa realista', previsao.realista!, sinal: 0, forte: true),
              ],
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: Text(
                '${estado.visao == Visao.eu ? 'Só as suas contas pessoais. ' : 'Todas as contas da família que você vê. '}'
                'Fatura já paga não entra, e compras de cartão do mês que vem também não.',
                style: Texto.detalhe.copyWith(color: c.lapis),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _Caixa extends StatelessWidget {
  const _Caixa({required this.children, this.destaque = false});

  final List<Widget> children;
  final bool destaque;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: destaque ? c.caneta.withValues(alpha: .06) : null,
        border: destaque ? null : Border.all(color: c.linha, width: 1.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class _ContaPrevisao extends StatelessWidget {
  const _ContaPrevisao(this.rotulo, this.valor, {required this.sinal, this.forte = false});

  final String rotulo;
  final int valor;

  /// -1 sai, 1 entra, 0 é um total.
  final int sinal;
  final bool forte;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final cor = sinal < 0 ? c.vermelho : sinal > 0 ? c.receita : (valor < 0 ? c.vermelho : c.tinta);
    final estilo = forte ? Texto.corpoForte : Texto.corpo;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        if (sinal != 0) ...[
          Icon(sinal < 0 ? Icons.remove : Icons.add, size: 18, color: cor),
          const SizedBox(width: 8),
        ],
        Expanded(child: Text(rotulo, style: estilo.copyWith(color: c.tinta))),
        Text(formatarReais(valor), style: Texto.corpoForte.copyWith(color: cor)),
      ]),
    );
  }
}
