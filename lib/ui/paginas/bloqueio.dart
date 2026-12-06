import 'package:material_ui/material_ui.dart';

import '../../servicos/aparelho.dart';
import '../tema.dart';

/// Tela de cadeado quando a biometria está ligada.
class PaginaBloqueio extends StatefulWidget {
  const PaginaBloqueio({super.key, required this.aoDesbloquear});

  final VoidCallback aoDesbloquear;

  @override
  State<PaginaBloqueio> createState() => _PaginaBloqueioState();
}

class _PaginaBloqueioState extends State<PaginaBloqueio> {
  final _biometria = Biometria();
  bool _tentando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tentar());
  }

  Future<void> _tentar() async {
    if (_tentando) return;
    setState(() => _tentando = true);
    final ok = await _biometria.desbloquear();
    if (!mounted) return;
    setState(() => _tentando = false);
    if (ok) widget.aoDesbloquear();
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Spacer(),
            Icon(Icons.lock_outline, size: 40, color: c.caneta),
            const SizedBox(height: 16),
            Text('Finanças da família', style: Texto.titulo.copyWith(color: c.tinta)),
            const SizedBox(height: 8),
            Text('Use a digital ou o bloqueio de tela do celular para abrir.',
                style: Texto.corpo.copyWith(color: c.lapis)),
            const Spacer(),
            FilledButton(onPressed: _tentando ? null : _tentar, child: const Text('Desbloquear')),
          ]),
        ),
      ),
    );
  }
}
