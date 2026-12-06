import 'package:material_ui/material_ui.dart';

import '../../data/repositorio.dart';
import '../escopo.dart';
import '../tema.dart';

/// Entrar ou criar conta com e-mail e senha.
class PaginaEntrar extends StatefulWidget {
  const PaginaEntrar({super.key});

  @override
  State<PaginaEntrar> createState() => _PaginaEntrarState();
}

class _PaginaEntrarState extends State<PaginaEntrar> {
  final _form = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _email = TextEditingController();
  final _senha = TextEditingController();
  bool _criando = false;
  bool _enviando = false;
  String? _erro;

  @override
  void dispose() {
    _nome.dispose();
    _email.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _erro = null;
    });
    final repo = Escopo.ler(context).repo;
    try {
      if (_criando) {
        await repo.cadastrar(_nome.text, _email.text, _senha.text);
      } else {
        await repo.entrar(_email.text, _senha.text);
      }
      // A troca de tela vem do estado, quando o login é confirmado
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
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
              shrinkWrap: true,
              children: [
                Text('Finex', style: Texto.valor.copyWith(color: c.caneta, fontSize: 48, letterSpacing: -1.5)),
                const SizedBox(height: 10),
                Text(
                  _criando
                      ? 'Crie sua conta. Depois você cria a família ou entra com um código de convite.'
                      : 'Entre para ver quanto ainda dá para gastar este mês.',
                  style: Texto.corpo.copyWith(color: c.lapis),
                ),
                const SizedBox(height: 32),
                Form(
                  key: _form,
                  child: Column(children: [
                    if (_criando) ...[
                      TextFormField(
                        controller: _nome,
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.givenName],
                        decoration: const InputDecoration(labelText: 'Seu nome'),
                        validator: (v) => (v ?? '').trim().isEmpty ? 'Escreva seu nome.' : null,
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(labelText: 'E-mail'),
                      validator: (v) => (v ?? '').contains('@') ? null : 'Confira o e-mail.',
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _senha,
                      obscureText: true,
                      autofillHints: [_criando ? AutofillHints.newPassword : AutofillHints.password],
                      decoration: const InputDecoration(labelText: 'Senha'),
                      onFieldSubmitted: (_) => _enviar(),
                      validator: (v) =>
                          (v ?? '').length < 6 ? 'A senha precisa ter pelo menos 6 caracteres.' : null,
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
                  child: Text(_criando ? 'Criar conta' : 'Entrar'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _enviando
                      ? null
                      : () => setState(() {
                            _criando = !_criando;
                            _erro = null;
                          }),
                  child: Text(_criando ? 'Já tenho conta' : 'Criar conta nova'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
