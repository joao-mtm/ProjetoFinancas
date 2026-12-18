import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../core/dinheiro.dart';
import '../../core/exportar.dart';
import '../../core/extrato.dart';
import '../../core/filtro.dart';
import '../../core/importar.dart';
import '../../core/mes.dart';
import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../../estado.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'editar_conta.dart';

Future<void> abrirExportar(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaExportar()));
Future<void> abrirImportar(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaImportar()));
Future<void> abrirCategoriasLembradas(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaCategoriasLembradas()));

String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

// ---------------------------------------------------------------------------
// Escolher categoria (usada na revisão e na lista de categorias lembradas)
// ---------------------------------------------------------------------------

class EscolhaCategoria {
  final String categoriaId;
  final bool lembrar;
  const EscolhaCategoria(this.categoriaId, this.lembrar);
}

Future<EscolhaCategoria?> escolherCategoria(
  BuildContext context, {
  required String titulo,
  required String detalhe,
  required bool receita,
  String? atual,
  String? lembrarDe,
}) {
  return showModalBottomSheet<EscolhaCategoria>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _FolhaCategoria(titulo: titulo, detalhe: detalhe, receita: receita, atual: atual, lembrarDe: lembrarDe),
  );
}

class _FolhaCategoria extends StatefulWidget {
  const _FolhaCategoria({required this.titulo, required this.detalhe, required this.receita, this.atual, this.lembrarDe});

  final String titulo;
  final String detalhe;
  final bool receita;
  final String? atual;
  final String? lembrarDe;

  @override
  State<_FolhaCategoria> createState() => _FolhaCategoriaState();
}

class _FolhaCategoriaState extends State<_FolhaCategoria> {
  late String? _sel = widget.atual;
  bool _lembrar = true;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final cats = Escopo.de(context).categorias.where((k) => k.receita == widget.receita).toList();
    final escolhida = cats.where((k) => k.id == _sel).firstOrNull;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.titulo, style: Texto.titulo.copyWith(color: c.tinta, fontSize: 20)),
            Text(widget.detalhe, style: Texto.detalhe.copyWith(color: c.lapis)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final k in cats)
                ChoiceChip(
                  avatar: Icon(iconeDaCategoria(k.icone), size: 18, color: Color(k.cor)),
                  label: Text(k.nome),
                  selected: k.id == _sel,
                  onSelected: (_) => setState(() => _sel = k.id),
                ),
            ]),
            if (widget.lembrarDe != null) ...[
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _lembrar,
                onChanged: (v) => setState(() => _lembrar = v ?? false),
                title: Text('Lembrar para "${widget.lembrarDe}"'),
                subtitle: const Text('Na próxima importação já vem com esta categoria.'),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _sel == null ? null : () => Navigator.pop(context, EscolhaCategoria(_sel!, _lembrar)),
              child: Text(escolhida == null ? 'Escolha uma categoria' : 'Usar ${escolhida.nome}'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Exportar
// ---------------------------------------------------------------------------

enum _Periodo { mes, ano, tudo }

class PaginaExportar extends StatefulWidget {
  const PaginaExportar({super.key});

  @override
  State<PaginaExportar> createState() => _PaginaExportarState();
}

class _PaginaExportarState extends State<PaginaExportar> {
  _Periodo _periodo = _Periodo.mes;
  Visao _visao = Visao.familia;
  bool _gerando = false;

  Future<void> _exportar() async {
    final estado = Escopo.ler(context);
    final mes = estado.mes;
    final (de, ate, nome) = switch (_periodo) {
      _Periodo.mes => (mes.inicio, mes.fimExclusivo, 'finex-${mes.ano}-${mes.mes.toString().padLeft(2, '0')}.csv'),
      _Periodo.ano => (DateTime(mes.ano), DateTime(mes.ano + 1), 'finex-${mes.ano}.csv'),
      _Periodo.tudo => (DateTime(2000), DateTime(2101), 'finex-tudo.csv'),
    };
    setState(() => _gerando = true);
    try {
      final todos = await estado.repo.lancamentosEntre(estado.eu!.familiaId, de, ate);
      final lista = todos
          .where((t) => naVisao(t, _visao, contas: estado.contasPorId, membros: estado.membrosPorId, meuMembroId: estado.eu!.id))
          .toList();
      if (lista.isEmpty) {
        if (mounted) avisar(context, 'Não há lançamentos neste período.');
        return;
      }
      final csv = csvDeLancamentos(
        lista,
        categoria: (id) => id == null ? '' : (estado.categoriasPorId[id]?.nome ?? ''),
        conta: (id) => estado.contasPorId[id]?.nome ?? 'Conta privada',
        pessoa: (id) => estado.nomeDe(id),
      );
      final salvo = await FilePicker.saveFile(
        fileName: nome,
        bytes: Uint8List.fromList(utf8.encode(csv)),
        mimeType: 'text/csv',
      );
      if (mounted && (salvo != null || kIsWeb)) avisar(context, 'Planilha com ${lista.length} lançamentos pronta.');
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    } catch (_) {
      if (mounted) avisar(context, 'Não consegui salvar o arquivo.');
    } finally {
      if (mounted) setState(() => _gerando = false);
    }
  }

  Widget _opcao(_Periodo p, String titulo) {
    final c = Cores.de(context);
    final on = _periodo == p;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: on ? c.caneta : c.lapis),
      title: Text(titulo),
      onTap: () => setState(() => _periodo = p),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final mes = Escopo.de(context).mes;
    return Scaffold(
      appBar: AppBar(title: const Text('Exportar lançamentos')),
      body: ListView(children: [
        const TituloSecao('Período'),
        _opcao(_Periodo.mes, 'Mês de ${mes.rotulo()}'),
        _opcao(_Periodo.ano, 'Ano de ${mes.ano}'),
        _opcao(_Periodo.tudo, 'Tudo desde o começo'),
        const TituloSecao('De quem'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SegmentedButton<Visao>(
            segments: const [
              ButtonSegment(value: Visao.eu, label: Text('Eu')),
              ButtonSegment(value: Visao.familia, label: Text('Família')),
            ],
            selected: {_visao},
            onSelectionChanged: (s) => setState(() => _visao = s.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text('Só entram as contas que você vê no extrato.', style: Texto.detalhe.copyWith(color: c.lapis)),
        ),
        const TituloSecao('Como vai ficar'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Colunas: data, tipo, valor, categoria, descrição, conta, para quem, parcela e fatura. '
            'Valores com vírgula e acentos certos para o Excel brasileiro. Precisa de internet.',
            style: Texto.detalhe.copyWith(color: c.lapis),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: FilledButton(
            onPressed: _gerando ? null : _exportar,
            child: Text(_gerando ? 'Gerando…' : 'Exportar planilha (CSV)'),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Importar
// ---------------------------------------------------------------------------

enum _Passo { arquivo, colunas, revisar, resultado }

enum _Coluna { ignorar, data, descricao, valor, debito, credito }

String _rotuloColuna(_Coluna c) => switch (c) {
      _Coluna.ignorar => 'Ignorar',
      _Coluna.data => 'Data',
      _Coluna.descricao => 'Descrição',
      _Coluna.valor => 'Valor',
      _Coluna.debito => 'Débito',
      _Coluna.credito => 'Crédito',
    };

class PaginaImportar extends StatefulWidget {
  const PaginaImportar({super.key});

  @override
  State<PaginaImportar> createState() => _PaginaImportarState();
}

class _PaginaImportarState extends State<PaginaImportar> {
  _Passo _passo = _Passo.arquivo;
  Conta? _conta;
  String _nomeArquivo = '';
  bool _ocupado = false;
  String? _erro;

  List<List<String>> _dadosCsv = [];
  List<String> _cabecalho = [];
  List<_Coluna> _papeis = [];
  bool _saidaPositiva = false;

  List<LinhaExtrato> _linhas = [];
  List<ItemRevisao> _itens = [];
  final Map<String, String> _aLembrar = {};

  ResultadoImportacao? _resultado;
  int _gastos = 0, _entradas = 0, _deFora = 0, _novasLembradas = 0;

  int get _passoNumero => switch (_passo) {
        _Passo.arquivo => 1,
        _Passo.colunas => 2,
        _Passo.revisar => 3,
        _Passo.resultado => 3,
      };

  List<Conta> _contasQuePodem(EstadoApp e) =>
      e.contas.where((k) => !k.arquivada && podeLancarNaConta(k, e.eu!)).toList();

  Future<void> _escolherArquivo() async {
    final estado = Escopo.ler(context);
    final conta = _conta ?? _contasQuePodem(estado).firstOrNull;
    if (conta == null) {
      setState(() => _erro = 'Você não tem conta para importar.');
      return;
    }
    setState(() {
      _conta = conta;
      _erro = null;
    });
    try {
      final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['ofx', 'qfx', 'csv', 'txt']);
      if (r.isEmpty) return;
      final f = r.first;
      if ((await f.length() ?? 0) > 5 * 1024 * 1024) {
        setState(() => _erro = 'O arquivo passa de 5 MB.');
        return;
      }
      setState(() => _ocupado = true);
      final texto = decodificarArquivo(await f.readAsBytes());
      _nomeArquivo = f.name;
      if (pareceOfx(texto)) {
        final linhas = lerOfx(texto);
        if (linhas.isEmpty) {
          setState(() => _erro = 'Não achei lançamentos neste arquivo.');
          return;
        }
        _papeis = [];
        _dadosCsv = [];
        _cabecalho = [];
        _saidaPositiva = false;
        await _prepararRevisao(linhas);
        return;
      }
      final todas = lerCsv(texto);
      if (todas.length < 2) {
        setState(() => _erro = 'Não achei lançamentos neste arquivo.');
        return;
      }
      final temCabecalho = !todas.first.any((x) => lerDataFlexivel(x) != null);
      _cabecalho = temCabecalho ? todas.first : List.filled(todas.first.length, '');
      _dadosCsv = temCabecalho ? todas.sublist(1) : todas;
      final palpite = adivinharColunas(_cabecalho, _dadosCsv.take(10).toList());
      _papeis = List.filled(todas.first.length, _Coluna.ignorar);
      if (palpite != null) {
        _papeis[palpite.data] = _Coluna.data;
        _papeis[palpite.descricao] = _Coluna.descricao;
        if (palpite.valor != null) _papeis[palpite.valor!] = _Coluna.valor;
        if (palpite.debito != null) _papeis[palpite.debito!] = _Coluna.debito;
        if (palpite.credito != null) _papeis[palpite.credito!] = _Coluna.credito;
      }
      setState(() => _passo = _Passo.colunas);
    } catch (e) {
      setState(() => _erro = e is ErroApp ? e.mensagem : 'Não consegui ler o arquivo.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  MapaCsv? _mapa() {
    int? onde(_Coluna c) {
      final i = _papeis.indexOf(c);
      return i < 0 ? null : i;
    }

    final data = onde(_Coluna.data), desc = onde(_Coluna.descricao), valor = onde(_Coluna.valor);
    final deb = onde(_Coluna.debito), cred = onde(_Coluna.credito);
    if (data == null || desc == null || (valor == null && deb == null && cred == null)) return null;
    return MapaCsv(
      data: data,
      descricao: desc,
      valor: valor,
      debito: valor == null ? deb : null,
      credito: valor == null ? cred : null,
      saidaPositiva: _saidaPositiva,
    );
  }

  Future<void> _continuarColunas() async {
    final mapa = _mapa();
    if (mapa == null) {
      setState(() => _erro = 'Marque qual coluna é a data, a descrição e o valor.');
      return;
    }
    final linhas = aplicarMapa(_dadosCsv, mapa);
    if (linhas.isEmpty) {
      setState(() => _erro = 'Nenhuma linha foi lida. Confira as colunas de data e de valor.');
      return;
    }
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      await _prepararRevisao(linhas);
    } catch (e) {
      setState(() => _erro = e is ErroApp ? e.mensagem : 'Não consegui preparar a revisão.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _prepararRevisao(List<LinhaExtrato> linhas) async {
    final estado = Escopo.ler(context);
    final conta = _conta!;
    final datas = linhas.map((l) => l.data).toList()..sort();
    final existentes = await estado.repo.lancamentosEntre(
      estado.eu!.familiaId,
      datas.first.subtract(const Duration(days: 3)),
      datas.last.add(const Duration(days: 4)),
      contaId: conta.id,
    );
    final codigos = [for (final l in linhas) if (l.codigo != null) l.codigo!];
    final ja = codigos.isEmpty ? <String>{} : await estado.repo.codigosImportados(conta.id, codigos);
    final lembradas = {for (final l in estado.lembradas) l.chave: l.categoriaId};
    final validas = {for (final k in estado.categorias) k.id: k};
    final itens = montarRevisao(
      linhas,
      contaId: conta.id,
      existentes: existentes,
      codigosJaImportados: ja,
      categoriaLembrada: (k) => lembradas[k],
    ).map((i) {
      final k = validas[i.categoriaId];
      // Categoria apagada ou de outro tipo (gasto x entrada) não serve
      if (i.categoriaId != null && (k == null || k.receita != i.entrada)) {
        return ItemRevisao(
          linha: i.linha,
          marcado: false,
          repetidoDe: i.repetidoDe,
          pareceFatura: i.pareceFatura,
        );
      }
      return i;
    }).toList();
    if (!mounted) return;
    setState(() {
      _linhas = linhas;
      _itens = itens;
      _aLembrar.clear();
      _passo = _Passo.revisar;
    });
  }

  Future<void> _escolherDaLinha(int i) async {
    final item = _itens[i];
    final estado = Escopo.ler(context);
    final chave = chaveEstabelecimento(item.linha.descricao);
    final r = await escolherCategoria(
      context,
      titulo: item.linha.descricao,
      detalhe: '${_dm(item.linha.data)} · ${formatarReais(item.linha.valor.abs())}',
      receita: item.entrada,
      atual: item.categoriaId,
      lembrarDe: chave.isEmpty || estado.eu!.papel == Papel.dependente ? null : item.linha.descricao,
    );
    if (r == null || !mounted) return;
    final lembrar = r.lembrar && estado.eu!.papel != Papel.dependente;
    setState(() {
      for (var j = 0; j < _itens.length; j++) {
        final outro = _itens[j];
        final mesmo = j == i ||
            (lembrar &&
                chave.isNotEmpty &&
                outro.categoriaId == null &&
                outro.entrada == item.entrada &&
                chaveEstabelecimento(outro.linha.descricao) == chave);
        if (mesmo) {
          _itens[j] = outro.copiar(
            categoriaId: r.categoriaId,
            lembrada: false,
            marcado: j == i ? true : (outro.repetidoDe == null && !outro.pareceFatura),
          );
        }
      }
      if (lembrar && chave.isNotEmpty) _aLembrar[chave] = r.categoriaId;
    });
  }

  void _alternar(int i) {
    final item = _itens[i];
    if (item.semCategoria) {
      _escolherDaLinha(i);
      return;
    }
    setState(() => _itens[i] = item.copiar(marcado: !item.marcado));
  }

  void _marcarTodos() {
    bool elegivel(ItemRevisao i) => !i.semCategoria && !i.pareceFatura && i.repetidoDe == null;
    final todos = _itens.where(elegivel).every((i) => i.marcado);
    setState(() {
      for (var j = 0; j < _itens.length; j++) {
        final i = _itens[j];
        if (elegivel(i)) _itens[j] = i.copiar(marcado: !todos);
      }
    });
  }

  Future<void> _inverterSinais() async {
    try {
      await _prepararRevisao([for (final l in _linhas) l.invertida()]);
    } catch (_) {
      if (mounted) avisar(context, 'Não consegui inverter.');
    }
  }

  List<ItemRevisao> get _paraImportar => [for (final i in _itens) if (i.marcado && !i.semCategoria) i];

  Future<void> _importar() async {
    final lista = _paraImportar;
    if (lista.isEmpty) return;
    if (lista.length > 1000) {
      setState(() => _erro = 'Importe até 1000 lançamentos por vez. Desmarque alguns.');
      return;
    }
    final estado = Escopo.ler(context);
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      final r = await estado.repo.importar(_conta!.id, _nomeArquivo, [
        for (final i in lista)
          {
            'data': dataIso(i.linha.data),
            'valor_centavos': i.linha.valor,
            'descricao': i.linha.descricao,
            'categoria_id': i.categoriaId,
            if (i.linha.codigo != null) 'codigo': i.linha.codigo,
          }
      ]);
      // Lembrar as escolhas (e as correções) de agora. Se falhar, a importação já está feita.
      final usadas = {for (final i in lista) chaveEstabelecimento(i.linha.descricao)};
      final jaSabidas = {for (final l in estado.lembradas) l.chave: l.categoriaId};
      final mudou = {
        for (final e in _aLembrar.entries)
          if (usadas.contains(e.key) && jaSabidas[e.key] != e.value) e.key: e.value
      };
      try {
        await estado.repo.lembrarCategorias(estado.eu!.familiaId, mudou);
      } catch (_) {}
      await estado.recarregar();
      if (!mounted) return;
      setState(() {
        _resultado = r;
        _gastos = lista.where((i) => i.linha.valor < 0).fold(0, (s, i) => s - i.linha.valor);
        _entradas = lista.where((i) => i.linha.valor > 0).fold(0, (s, i) => s + i.linha.valor);
        _deFora = _itens.length - lista.length;
        _novasLembradas = mudou.length;
        _passo = _Passo.resultado;
      });
    } on ErroApp catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _desfazer() async {
    final id = _resultado?.importacaoId;
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Desfazer a importação?'),
        content: Text('Apaga os ${_resultado!.importados} lançamentos que acabaram de entrar. Para ter de volta, só importando o arquivo de novo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Desfazer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final estado = Escopo.ler(context);
    try {
      final n = await estado.repo.desfazerImportacao(id);
      await estado.recarregar();
      if (!mounted) return;
      Navigator.pop(context);
      avisar(context, '$n lançamentos apagados.');
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    }
  }

  void _voltar() {
    if (_passo == _Passo.revisar && _papeis.isNotEmpty) {
      setState(() => _passo = _Passo.colunas);
    } else if (_passo == _Passo.revisar || _passo == _Passo.colunas) {
      setState(() {
        _passo = _Passo.arquivo;
        _erro = null;
      });
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final titulo = switch (_passo) {
      _Passo.arquivo => 'Importar extrato',
      _Passo.colunas => 'Conferir as colunas',
      _Passo.revisar => 'Revisar',
      _Passo.resultado => 'Importação',
    };
    return PopScope(
      canPop: _passo == _Passo.arquivo || _passo == _Passo.resultado,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _voltar();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(titulo),
          automaticallyImplyLeading: _passo != _Passo.resultado,
          actions: [
            if (_passo == _Passo.revisar) TextButton(onPressed: _marcarTodos, child: const Text('Marcar todos')),
          ],
        ),
        body: Column(children: [
          if (_passo != _Passo.resultado)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('passo $_passoNumero de 3', style: Texto.detalhe.copyWith(color: c.lapis)),
                const SizedBox(height: 4),
                LinearProgressIndicator(value: _passoNumero / 3),
              ]),
            ),
          Expanded(
            child: switch (_passo) {
              _Passo.arquivo => _construirArquivo(c),
              _Passo.colunas => _construirColunas(c),
              _Passo.revisar => _construirRevisao(c),
              _Passo.resultado => _construirResultado(c),
            },
          ),
        ]),
      ),
    );
  }

  Widget _erroTexto(Cores c) => _erro == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho)),
        );

  Widget _construirArquivo(Cores c) {
    final estado = Escopo.de(context);
    final contas = _contasQuePodem(estado);
    final conta = _conta ?? contas.firstOrNull;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
      if (contas.isEmpty)
        const Vazio('Nenhuma conta sua aceita lançamentos. Peça a um administrador.')
      else ...[
        DropdownButtonFormField<String>(
          initialValue: conta?.id,
          decoration: const InputDecoration(labelText: 'Para qual conta?'),
          items: [for (final k in contas) DropdownMenuItem(value: k.id, child: Text(k.nome))],
          onChanged: (v) => setState(() => _conta = contas.firstWhere((k) => k.id == v)),
        ),
        const SizedBox(height: 6),
        Text('Cartão de crédito também: escolha o cartão e importe o arquivo da fatura.',
            style: Texto.detalhe.copyWith(color: c.lapis)),
        const SizedBox(height: 22),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(96)),
          icon: const Icon(Icons.upload_file),
          label: Text(_ocupado ? 'Lendo…' : 'Escolher arquivo'),
          onPressed: _ocupado ? null : _escolherArquivo,
        ),
        const SizedBox(height: 4),
        Text('OFX ou CSV, até 5 MB', style: Texto.detalhe.copyWith(color: c.lapis)),
      ],
      _erroTexto(c),
      const SizedBox(height: 16),
      const _Nota(Icons.info_outline,
          'No app do banco procure Extrato › Exportar e escolha OFX. É o formato que mais bancos têm, e traz um código único de cada lançamento (evita importar duas vezes).'),
      const SizedBox(height: 8),
      const _Nota(Icons.lock_outline, 'O arquivo é lido no próprio aparelho. Só os lançamentos que você confirmar são enviados.'),
    ]);
  }

  Widget _construirColunas(Cores c) {
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
          Text('O app achou ${_papeis.length} colunas em $_nomeArquivo. Confira o que é cada uma.',
              style: Texto.detalhe.copyWith(color: c.lapis)),
          const SizedBox(height: 10),
          for (var i = 0; i < _papeis.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_cabecalho[i].isEmpty ? 'Coluna ${i + 1}' : _cabecalho[i],
                        style: Texto.corpoForte.copyWith(color: c.tinta)),
                    Text(
                      _dadosCsv.take(2).map((l) => i < l.length ? l[i] : '').where((x) => x.isNotEmpty).join(' · '),
                      style: Texto.detalhe.copyWith(color: c.lapis),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                DropdownButton<_Coluna>(
                  value: _papeis[i],
                  items: [for (final k in _Coluna.values) DropdownMenuItem(value: k, child: Text(_rotuloColuna(k)))],
                  onChanged: (v) => setState(() {
                    final novo = v ?? _Coluna.ignorar;
                    // Data, descrição e valor só podem estar numa coluna
                    if (novo == _Coluna.data || novo == _Coluna.descricao || novo == _Coluna.valor) {
                      for (var j = 0; j < _papeis.length; j++) {
                        if (_papeis[j] == novo) _papeis[j] = _Coluna.ignorar;
                      }
                    }
                    _papeis[i] = novo;
                  }),
                ),
              ]),
            ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _saidaPositiva,
            onChanged: (v) => setState(() => _saidaPositiva = v),
            title: const Text('Valor positivo é gasto'),
            subtitle: const Text('Ligue se o arquivo mostra as compras sem sinal de menos (comum em fatura de cartão).'),
          ),
          Text('Se o banco separa débito e crédito, marque "Débito" e "Crédito" nas colunas.',
              style: Texto.detalhe.copyWith(color: c.lapis)),
          _erroTexto(c),
        ]),
      ),
      _Rodape(
        child: FilledButton(onPressed: _ocupado ? null : _continuarColunas, child: Text(_ocupado ? 'Lendo…' : 'Continuar')),
      ),
    ]);
  }

  Widget _construirRevisao(Cores c) {
    final estado = Escopo.de(context);
    final marcados = _paraImportar.length;
    final repetidos = _itens.where((i) => i.repetidoDe != null).length;
    final semCat = _itens.where((i) => i.semCategoria && i.repetidoDe == null && !i.pareceFatura).length;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
        child: Wrap(spacing: 8, runSpacing: 4, children: [
          Chip(label: Text('$marcados para importar')),
          if (repetidos > 0) Chip(label: Text('$repetidos repetidos')),
          if (semCat > 0) Chip(label: Text('$semCat sem categoria')),
        ]),
      ),
      if (sinalPareceInvertido(_linhas))
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
          child: _Nota(
            Icons.swap_vert,
            'Quase tudo aqui é entrada. Se o arquivo mostra os gastos como positivos, toque em Inverter.',
            acao: TextButton(onPressed: _inverterSinais, child: const Text('Inverter')),
          ),
        ),
      Expanded(
        child: ListView.builder(
          itemCount: _itens.length,
          itemBuilder: (_, i) {
            final item = _itens[i];
            final cat = estado.categoriasPorId[item.categoriaId];
            return InkWell(
              onTap: () => _escolherDaLinha(i),
              child: Opacity(
                opacity: item.repetidoDe != null || item.pareceFatura ? .6 : 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Checkbox(value: item.marcado && !item.semCategoria, onChanged: (_) => _alternar(i)),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(item.linha.descricao,
                              style: Texto.corpo.copyWith(color: c.tinta), maxLines: 2, overflow: TextOverflow.ellipsis),
                          Text(
                            [
                              _dm(item.linha.data),
                              if (item.repetidoDe != null) item.repetidoDe!,
                              if (item.pareceFatura) 'parece pagamento de fatura',
                            ].join(' · '),
                            style: Texto.detalhe.copyWith(color: c.lapis),
                          ),
                          const SizedBox(height: 4),
                          cat == null
                              ? Text('Escolher categoria', style: Texto.detalheForte.copyWith(color: c.caneta))
                              : Row(mainAxisSize: MainAxisSize.min, children: [
                                  Icon(iconeDaCategoria(cat.icone), size: 16, color: Color(cat.cor)),
                                  const SizedBox(width: 4),
                                  Text(cat.nome, style: Texto.detalheForte.copyWith(color: Color(cat.cor))),
                                ]),
                        ]),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 12, right: 8),
                      child: Text(
                        '${item.entrada ? '+ ' : ''}${formatarReais(item.linha.valor.abs())}',
                        style: Texto.corpoForte.copyWith(color: item.entrada ? c.receita : c.tinta),
                      ),
                    ),
                  ]),
                ),
              ),
            );
          },
        ),
      ),
      _erroTexto(c),
      _Rodape(
        child: FilledButton(
          onPressed: _ocupado || marcados == 0 ? null : _importar,
          child: Text(_ocupado ? 'Importando…' : 'Importar $marcados lançamentos'),
        ),
      ),
    ]);
  }

  Widget _construirResultado(Cores c) {
    final r = _resultado!;
    final foi = r.importados > 0;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 32, 20, 32), children: [
      Icon(foi ? Icons.check_circle_outline : Icons.info_outline, size: 64, color: foi ? c.receita : c.lapis),
      const SizedBox(height: 8),
      Text(
        foi ? '${r.importados} lançamentos importados' : 'Nada novo para importar',
        textAlign: TextAlign.center,
        style: Texto.titulo.copyWith(color: c.tinta),
      ),
      Text('na conta ${_conta?.nome ?? ''}', textAlign: TextAlign.center, style: Texto.detalhe.copyWith(color: c.lapis)),
      const SizedBox(height: 24),
      _LinhaResumo('Gastos', '− ${formatarReais(_gastos)}'),
      _LinhaResumo('Entradas', '+ ${formatarReais(_entradas)}'),
      _LinhaResumo('Ficaram de fora', '${_deFora + r.repetidos}'),
      _LinhaResumo('Categorias novas lembradas', '$_novasLembradas'),
      if (foi) ...[
        const SizedBox(height: 12),
        const _Nota(Icons.info_outline, 'Importou por engano? Desfazer apaga só esses lançamentos, e funciona por 24 horas.'),
      ],
      const SizedBox(height: 20),
      FilledButton(onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst), child: const Text('Ver no extrato')),
      if (foi) ...[
        const SizedBox(height: 10),
        OutlinedButton(onPressed: _desfazer, child: const Text('Desfazer importação')),
      ],
    ]);
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.icone, this.texto, {this.acao});

  final IconData icone;
  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.caneta.withValues(alpha: .07), borderRadius: BorderRadius.circular(10)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icone, size: 18, color: c.caneta),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: Texto.detalhe.copyWith(color: c.tinta))),
        ?acao,
      ]),
    );
  }
}

class _Rodape extends StatelessWidget {
  const _Rodape({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: SizedBox(width: double.infinity, child: child),
        ),
      );
}

class _LinhaResumo extends StatelessWidget {
  const _LinhaResumo(this.rotulo, this.valor);

  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(child: Text(rotulo, style: Texto.corpo.copyWith(color: c.tinta))),
        Text(valor, style: Texto.corpoForte.copyWith(color: c.tinta)),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Categorias lembradas
// ---------------------------------------------------------------------------

class PaginaCategoriasLembradas extends StatelessWidget {
  const PaginaCategoriasLembradas({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final pode = estado.eu!.papel != Papel.dependente;
    return Scaffold(
      appBar: AppBar(title: const Text('Categorias lembradas')),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text(
            'Quando você importa um extrato, o app guarda a categoria de cada estabelecimento e já sugere na próxima vez.',
            style: Texto.detalhe.copyWith(color: c.lapis),
          ),
        ),
        if (estado.lembradas.isEmpty) const Vazio('Ainda não há nenhuma. Elas aparecem depois da primeira importação.'),
        for (final l in estado.lembradas)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: SeloCategoria(categoria: estado.categoriasPorId[l.categoriaId]),
            title: Text(l.chave),
            subtitle: Text(estado.categoriasPorId[l.categoriaId]?.nome ?? 'Categoria apagada'),
            trailing: pode
                ? IconButton(
                    tooltip: 'Esquecer',
                    icon: Icon(Icons.close, color: c.lapis),
                    onPressed: () async {
                      try {
                        await estado.repo.esquecerCategoria(l.id);
                        await estado.recarregar();
                      } on ErroApp catch (e) {
                        if (context.mounted) avisar(context, e.mensagem);
                      }
                    },
                  )
                : null,
            onTap: !pode
                ? null
                : () async {
                    final atual = estado.categoriasPorId[l.categoriaId];
                    final r = await escolherCategoria(
                      context,
                      titulo: l.chave,
                      detalhe: 'Escolha a categoria para este estabelecimento',
                      receita: atual?.receita ?? false,
                      atual: l.categoriaId,
                    );
                    if (r == null) return;
                    try {
                      await estado.repo.lembrarCategorias(estado.eu!.familiaId, {l.chave: r.categoriaId});
                      await estado.recarregar();
                    } on ErroApp catch (e) {
                      if (context.mounted) avisar(context, e.mensagem);
                    }
                  },
          ),
      ]),
    );
  }
}
