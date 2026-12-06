import 'package:material_ui/material_ui.dart';

import '../estado.dart';

/// Entrega o estado do app às telas. `de` redesenha quando muda; `ler` não.
class Escopo extends InheritedNotifier<EstadoApp> {
  const Escopo({super.key, required EstadoApp estado, required super.child}) : super(notifier: estado);

  static EstadoApp de(BuildContext c) => c.dependOnInheritedWidgetOfExactType<Escopo>()!.notifier!;
  static EstadoApp ler(BuildContext c) => c.getInheritedWidgetOfExactType<Escopo>()!.notifier!;
}
