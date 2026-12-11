import 'package:material_ui/material_ui.dart';

import '../escopo.dart';
import '../tema.dart';
import 'ajustes.dart';
import 'familia.dart';
import 'inicio.dart';
import 'lancamentos.dart';
import 'novo_lancamento.dart';
import 'relatorios.dart';

/// As cinco abas e o botão de lançar.
class PaginaPrincipal extends StatefulWidget {
  const PaginaPrincipal({super.key});

  @override
  State<PaginaPrincipal> createState() => _PaginaPrincipalState();
}

class _PaginaPrincipalState extends State<PaginaPrincipal> {
  int _aba = 0;
  final _parteRelatorios = ValueNotifier(ParteRelatorio.orcamento);

  void _irPara(int aba) => setState(() => _aba = aba);

  /// Do Início: abre Relatórios já no Orçamento.
  void _verOrcamento() {
    _parteRelatorios.value = ParteRelatorio.orcamento;
    _irPara(2);
  }

  @override
  void dispose() {
    _parteRelatorios.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final podeLancar = estado.contasParaLancarAgora.isNotEmpty;

    return Scaffold(
      body: IndexedStack(index: _aba, children: [
        PaginaInicio(verTodos: () => _irPara(1), verOrcamento: _verOrcamento),
        const PaginaLancamentos(),
        PaginaRelatorios(parte: _parteRelatorios),
        const PaginaFamilia(),
        const PaginaAjustes(),
      ]),
      floatingActionButton: podeLancar && _aba < 2
          ? FloatingActionButton(
              tooltip: 'Lançar gasto',
              backgroundColor: c.caneta,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              onPressed: () => abrirNovoLancamento(context),
              child: const Icon(Icons.add, size: 30),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _aba,
        onDestinationSelected: _irPara,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Início'),
          NavigationDestination(icon: Icon(Icons.list_alt_outlined), selectedIcon: Icon(Icons.list_alt), label: 'Extrato'),
          NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart), label: 'Relatórios'),
          NavigationDestination(icon: Icon(Icons.group_outlined), selectedIcon: Icon(Icons.group), label: 'Família'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Ajustes'),
        ],
      ),
    );
  }
}
