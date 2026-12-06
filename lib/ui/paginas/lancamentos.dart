import 'package:material_ui/material_ui.dart';

import '../../core/mes.dart';
import '../../data/modelos.dart';
import '../componentes.dart';
import '../escopo.dart';
import '../tema.dart';
import 'editar_lancamento.dart';

/// Lançamentos do mês, agrupados por dia.
class PaginaLancamentos extends StatelessWidget {
  const PaginaLancamentos({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = Escopo.de(context);
    final lista = estado.lancamentosVisiveis;

    final grupos = <DateTime, List<Transacao>>{};
    for (final t in lista) {
      grupos.putIfAbsent(t.data, () => []).add(t);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lançamentos'),
        actions: [SeletorMes(mes: estado.mes, onMudar: estado.mudarMes)],
      ),
      body: RefreshIndicator(
        onRefresh: estado.recarregar,
        child: ListView(children: [
          if (lista.isEmpty)
            Vazio('Nada lançado em ${estado.mes.rotulo()}. Toque no + para lançar o primeiro gasto.'),
          for (final e in grupos.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
              child: Text(rotuloDia(e.key), style: Texto.detalheForte.copyWith(color: c.lapis)),
            ),
            for (final t in e.value)
              LinhaLancamento(
                t: t,
                categoria: estado.categoriasPorId[t.categoriaId],
                detalhe: estado.detalheDe(t),
                onTap: () => abrirLancamento(context, t),
              ),
          ],
          const SizedBox(height: 120),
        ]),
      ),
    );
  }
}
