import 'package:material_ui/material_ui.dart';

import '../../data/repositorio.dart';
import '../escopo.dart';
import '../tema.dart';

/// Primeiro acesso: criar a família ou entrar com o código de convite.
class PaginaFamiliaInicial extends StatefulWidget {
  const PaginaFamiliaInicial({super.key});

  @override
  State<PaginaFamiliaInicial> createState() => _PaginaFamiliaInicialState();
}

class _PaginaFamiliaInicialState extends State<PaginaFamiliaInicial> {
  final _form = GlobalKey<FormState>();
  final _nomeFamilia = TextEditingController();
  final _codigo = TextEditingController();
  final _apelido = TextEditingController();
  bool _temCodigo = false;
  bool _enviando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    final nome = Escopo.ler(context).repo.usuario?.userMetadata?['nome'] as String?;
    _apelido.text = nome?.split(' ').first ?? '';
  }

  @override
  void dispose() {
    _nomeFamilia.dispose();
    _codigo.dispose();
    _apelido.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _erro = null;
    });
    final estado = Escopo.ler(context);
    try {
      final familiaId = _temCodigo
          ? await estado.repo.aceitarConvite(_codigo.text.trim().toUpperCase(), _apelido.text.trim())
          : await estado.repo.criarFamilia(_nomeFamilia.text.trim(), _apelido.text.trim());
      await estado.escolherFamilia(familiaId);
    } on ErroApp catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Scaffold(
      appBar: AppBar(actions: [
        TextButton(onPressed: () => Escopo.ler(context).sairDaConta(), child: const Text('Sair')),
      ]),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              shrinkWrap: true,
              children: [
                Text(_temCodigo ? 'Entrar na família' : 'Criar a família',
                    style: Texto.titulo.copyWith(color: c.tinta, fontSize: 30)),
                const SizedBox(height: 10),
                Text(
                  _temCodigo
                      ? 'Digite o código de 6 letras que um administrador da família te passou.'
                      : 'Você vira administrador. A Conta da casa e a sua Carteira já vêm criadas.',
                  style: Texto.corpo.copyWith(color: c.lapis),
                ),
                const SizedBox(height: 28),
                Form(
                  key: _form,
                  child: Column(children: [
                    if (_temCodigo)
                      TextFormField(
                        controller: _codigo,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 6,
                        style: Texto.titulo.copyWith(color: c.caneta, letterSpacing: 6),
                        decoration: const InputDecoration(labelText: 'Código do convite', counterText: ''),
                        validator: (v) => (v ?? '').trim().length == 6 ? null : 'O código tem 6 letras.',
                      )
                    else
                      TextFormField(
                        controller: _nomeFamilia,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(labelText: 'Nome da família', hintText: 'Família Souza'),
                        validator: (v) => (v ?? '').trim().isEmpty ? 'Dê um nome para a família.' : null,
                      ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _apelido,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Como a família te chama',
                        helperText: 'Aparece nos lançamentos: “Mercado · Ana”',
                      ),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Escreva um apelido.' : null,
                    ),
                  ]),
                ),
                if (_erro != null) ...[
                  const SizedBox(height: 14),
                  Text(_erro!, style: Texto.detalhe.copyWith(color: c.vermelho, fontSize: 15)),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _enviando ? null : _enviar,
                  child: Text(_temCodigo ? 'Entrar na família' : 'Criar a família'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _enviando
                      ? null
                      : () => setState(() {
                            _temCodigo = !_temCodigo;
                            _erro = null;
                          }),
                  child: Text(_temCodigo ? 'Prefiro criar uma família' : 'Tenho um código de convite'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
