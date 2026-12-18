import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/modelos.dart';
import '../../data/repositorio.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';

/// Fotos de comprovante de um lançamento (até 3). Só quem lançou ou um administrador anexa.
class SecaoComprovantes extends StatefulWidget {
  const SecaoComprovantes({super.key, required this.t, required this.podeMexer});

  final Transacao t;
  final bool podeMexer;

  @override
  State<SecaoComprovantes> createState() => _SecaoComprovantesState();
}

class _SecaoComprovantesState extends State<SecaoComprovantes> {
  List<Comprovante>? _lista;
  final Map<String, Future<String>> _enderecos = {};
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    if (!widget.t.pendente) _carregar();
  }

  Future<void> _carregar() async {
    final estado = Escopo.ler(context);
    try {
      final l = await estado.repo.comprovantes(widget.t.id);
      if (mounted) setState(() => _lista = l);
    } on ErroApp {
      // Sem a tabela ou sem internet: a seção só não aparece
      if (mounted) setState(() => _lista = const []);
    }
  }

  Future<void> _anexar(ImageSource origem) async {
    final estado = Escopo.ler(context);
    try {
      final foto = await ImagePicker().pickImage(source: origem, maxWidth: 1600, maxHeight: 1600, imageQuality: 70);
      if (foto == null) return;
      setState(() => _enviando = true);
      final bytes = await foto.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        if (mounted) avisar(context, 'A foto passa de 5 MB.');
        return;
      }
      final nome = foto.name.toLowerCase();
      final ext = nome.endsWith('.png') ? 'png' : (nome.endsWith('.webp') ? 'webp' : 'jpg');
      await estado.repo.anexarComprovante(widget.t.familiaId, widget.t.id, bytes, ext);
      await estado.recarregar();
      await _carregar();
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    } catch (_) {
      if (mounted) avisar(context, 'Não consegui pegar a foto.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _abrir(Comprovante c) async {
    final estado = Escopo.ler(context);
    final apagar = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: InteractiveViewer(
              child: FutureBuilder<String>(
                future: _enderecos[c.id],
                builder: (_, s) => s.hasData
                    ? Image.network(s.data!, fit: BoxFit.contain)
                    : const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()),
              ),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (widget.podeMexer) TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar foto')),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Fechar')),
          ]),
        ]),
      ),
    );
    if (apagar != true || !mounted) return;
    try {
      await estado.repo.apagarComprovante(c);
      await estado.recarregar();
      await _carregar();
    } on ErroApp catch (e) {
      if (mounted) avisar(context, e.mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final lista = _lista;
    if (widget.t.pendente) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text('Dá para anexar o comprovante depois que o lançamento chegar ao servidor.',
            style: Texto.detalhe.copyWith(color: c.lapis)),
      );
    }
    if (lista == null) return const SizedBox.shrink();
    if (lista.isEmpty && !widget.podeMexer) return const SizedBox.shrink();
    for (final x in lista) {
      _enderecos.putIfAbsent(x.id, () => Escopo.ler(context).repo.enderecoDoComprovante(x));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const TituloSecao('Comprovante'),
      if (lista.isNotEmpty)
        SizedBox(
          height: 96,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final x in lista)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  onTap: () => _abrir(x),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 96,
                      height: 96,
                      child: FutureBuilder<String>(
                        future: _enderecos[x.id],
                        builder: (_, s) => s.hasData
                            ? Image.network(s.data!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))
                            : const Center(child: CircularProgressIndicator()),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      if (widget.podeMexer && lista.length < 3) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Tirar foto'),
              onPressed: _enviando ? null : () => _anexar(ImageSource.camera),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.image_outlined),
              label: const Text('Galeria'),
              onPressed: _enviando ? null : () => _anexar(ImageSource.gallery),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Text(_enviando ? 'Enviando…' : 'Até 3 fotos por lançamento. Só quem pode ver o lançamento vê o comprovante.',
            style: Texto.detalhe.copyWith(color: c.lapis)),
      ],
    ]);
  }
}
