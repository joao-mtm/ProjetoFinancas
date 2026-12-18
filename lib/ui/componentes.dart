/// Peças visuais reaproveitadas pelas telas.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dinheiro.dart';
import '../core/mes.dart';
import '../core/orcamento.dart';
import '../data/modelos.dart';
import 'tema.dart';

/// O traço de marca-texto: pinta o quanto do limite já foi gasto.
/// Acima do limite vira caneta vermelha.
class MarcaTexto extends StatelessWidget {
  const MarcaTexto({super.key, required this.gasto, required this.limite, this.altura = 16});

  final int gasto;
  final int? limite;
  final double altura;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final estado = estadoDoLimite(gasto, limite);
    final f = fracao(gasto, limite);
    return Semantics(
      label: limite == null ? 'Sem limite' : '${porcentagem(gasto, limite!)} por cento do limite usado',
      child: SizedBox(
        height: altura,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: f),
          duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 520),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => CustomPaint(
            painter: _Traco(
              fracao: v,
              cor: estado == EstadoLimite.estourado ? c.vermelho.withValues(alpha: .38) : c.marcaTexto,
              base: c.linha,
              sublinhado: estado == EstadoLimite.estourado ? c.vermelho : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _Traco extends CustomPainter {
  _Traco({required this.fracao, required this.cor, required this.base, this.sublinhado});

  final double fracao;
  final Color cor;
  final Color base;
  final Color? sublinhado;

  @override
  void paint(Canvas canvas, Size s) {
    // Linha de pauta onde o traço se apoia
    canvas.drawLine(Offset(0, s.height - 1), Offset(s.width, s.height - 1), Paint()
      ..color = base
      ..strokeWidth = 2);
    if (fracao <= 0) return;

    // Traço com pontas chanfradas, como a ponta do marca-texto
    final w = s.width * fracao;
    final inclina = s.height * .35;
    final p = Path()
      ..moveTo(inclina, 1)
      ..lineTo(w, 0)
      ..lineTo((w - inclina).clamp(0, w), s.height - 2)
      ..lineTo(0, s.height - 1)
      ..close();
    canvas.drawPath(p, Paint()..color = cor);

    if (sublinhado != null) {
      canvas.drawLine(Offset(0, s.height - 1), Offset(w, s.height - 1), Paint()
        ..color = sublinhado!
        ..strokeWidth = 2.5);
    }
  }

  @override
  bool shouldRepaint(_Traco o) => o.fracao != fracao || o.cor != cor || o.sublinhado != sublinhado;
}

/// Bolinha colorida com a inicial da categoria.
class SeloCategoria extends StatelessWidget {
  const SeloCategoria({super.key, required this.categoria, this.tamanho = 36});

  final Categoria? categoria;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final cor = categoria == null ? c.lapis : Color(categoria!.cor);
    return Container(
      width: tamanho,
      height: tamanho,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: cor.withValues(alpha: .14), shape: BoxShape.circle),
      child: Icon(iconeDaCategoria(categoria?.icone), size: tamanho * .52, color: cor),
    );
  }
}

IconData iconeDaCategoria(String? nome) => switch (nome) {
      'mercado' => Icons.shopping_basket_outlined,
      'moradia' => Icons.home_outlined,
      'contas' => Icons.receipt_long_outlined,
      'restaurante' => Icons.restaurant_outlined,
      'transporte' => Icons.directions_bus_outlined,
      'saude' => Icons.healing_outlined,
      'educacao' => Icons.school_outlined,
      'lazer' => Icons.celebration_outlined,
      'vestuario' => Icons.checkroom_outlined,
      'assinaturas' => Icons.autorenew,
      'pets' => Icons.pets_outlined,
      'presentes' => Icons.card_giftcard_outlined,
      'tarifas' => Icons.percent,
      'salario' => Icons.work_outline,
      'extra' => Icons.add_card_outlined,
      'ajuste' => Icons.tune,
      'transferencia' => Icons.swap_horiz,
      'carro' => Icons.directions_car_outlined,
      'combustivel' => Icons.local_gas_station_outlined,
      'farmacia' => Icons.local_pharmacy_outlined,
      'academia' => Icons.fitness_center,
      'beleza' => Icons.spa_outlined,
      'bebe' => Icons.child_friendly_outlined,
      'viagem' => Icons.flight_outlined,
      'celular' => Icons.smartphone_outlined,
      'doacao' => Icons.volunteer_activism_outlined,
      'investimento' => Icons.savings_outlined,
      'trabalho' => Icons.business_center_outlined,
      _ => Icons.more_horiz,
    };

/// Valor com sinal e cor: despesa em tinta, receita em verde, ajuste em lápis.
class Valor extends StatelessWidget {
  const Valor(this.t, {super.key, this.estilo});

  final Transacao t;
  final TextStyle? estilo;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final base = estilo ?? Texto.corpoForte;
    return switch (t.tipo) {
      TipoTransacao.receita => Text('+${formatarReais(t.valor)}', style: base.copyWith(color: c.receita)),
      TipoTransacao.ajuste => Text(formatarReais(t.valor), style: base.copyWith(color: c.lapis)),
      TipoTransacao.transferencia => Text(formatarReais(t.valor), style: base.copyWith(color: c.lapis)),
      _ => Text(formatarReais(t.valor), style: base.copyWith(color: c.tinta)),
    };
  }
}

/// Uma linha de lançamento na lista.
class LinhaLancamento extends StatelessWidget {
  const LinhaLancamento({
    super.key,
    required this.t,
    required this.categoria,
    required this.detalhe,
    this.onTap,
    this.comAnexo = false,
  });

  final Transacao t;
  final Categoria? categoria;
  final String detalhe;
  final VoidCallback? onTap;

  /// Tem foto de comprovante
  final bool comAnexo;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final titulo = switch (t.tipo) {
      TipoTransacao.ajuste => 'Ajuste de saldo',
      TipoTransacao.transferencia => t.descricao?.isNotEmpty == true ? t.descricao! : 'Transferência',
      _ => t.descricao?.isNotEmpty == true ? t.descricao! : (categoria?.nome ?? 'Sem categoria'),
    };
    final especial = switch (t.tipo) {
      TipoTransacao.ajuste => 'ajuste',
      TipoTransacao.transferencia => 'transferencia',
      _ => null,
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(children: [
          especial != null
              ? SeloCategoria(categoria: Categoria(id: '', nome: '', receita: false, icone: especial, cor: c.lapis.toARGB32()))
              : SeloCategoria(categoria: categoria),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: Texto.corpo.copyWith(color: c.tinta), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(detalhe, style: Texto.detalhe.copyWith(color: c.lapis), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 12),
          if (comAnexo)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(message: 'Tem comprovante', child: Icon(Icons.attach_file, size: 16, color: c.lapis)),
            ),
          if (t.pendente)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(message: 'Aguardando internet', child: Icon(Icons.schedule, size: 16, color: c.lapis)),
            ),
          Valor(t),
        ]),
      ),
    );
  }
}

/// ‹ novembro ›
class SeletorMes extends StatelessWidget {
  const SeletorMes({super.key, required this.mes, required this.onMudar, this.ultimo});

  final Mes mes;
  final ValueChanged<Mes> onMudar;

  /// Até que mês dá para avançar (padrão: o mês atual).
  final Mes? ultimo;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    final atual = ultimo ?? Mes.atual();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: 'Mês anterior',
        onPressed: () => onMudar(mes.anterior),
        icon: Icon(Icons.chevron_left, color: c.tinta),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 110),
        child: Text(mes.rotulo(), textAlign: TextAlign.center, style: Texto.corpoForte.copyWith(color: c.tinta)),
      ),
      IconButton(
        tooltip: 'Mês seguinte',
        onPressed: mes.compareTo(atual) >= 0 ? null : () => onMudar(mes.seguinte),
        icon: Icon(Icons.chevron_right, color: mes.compareTo(atual) >= 0 ? c.linha : c.tinta),
      ),
    ]);
  }
}

/// Título de seção dentro de uma lista.
class TituloSecao extends StatelessWidget {
  const TituloSecao(this.texto, {super.key, this.acao});

  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 12, 6),
      child: Row(children: [
        Expanded(child: Text(texto, style: Texto.corpoForte.copyWith(color: c.tinta, fontSize: 19))),
        ?acao,
      ]),
    );
  }
}

/// Mensagem para lista vazia: diz o que fazer.
class Vazio extends StatelessWidget {
  const Vazio(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Text(texto, style: Texto.corpo.copyWith(color: c.lapis)),
    );
  }
}

/// Campo de valor que digita da direita para a esquerda: 4590 vira 45,90.
class FormatadorCentavos extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue antigo, TextEditingValue novo) {
    final digitos = novo.text.replaceAll(RegExp(r'\D'), '');
    final limitado = digitos.length > 9 ? digitos.substring(digitos.length - 9) : digitos;
    if (limitado.isEmpty || int.parse(limitado) == 0) return const TextEditingValue();
    final texto = formatarReais(int.parse(limitado), comSimbolo: false);
    return TextEditingValue(text: texto, selection: TextSelection.collapsed(offset: texto.length));
  }
}

/// Centavos do texto de um campo com [FormatadorCentavos].
int centavosDoTexto(String texto) {
  final d = texto.replaceAll(RegExp(r'\D'), '');
  return d.isEmpty ? 0 : int.parse(d);
}

/// Campo de dinheiro com "R$" na frente.
class CampoValor extends StatelessWidget {
  const CampoValor({super.key, required this.controller, required this.rotulo, this.autofocus = false});

  final TextEditingController controller;
  final String rotulo;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      inputFormatters: [FormatadorCentavos()],
      style: Texto.titulo.copyWith(color: c.caneta),
      decoration: InputDecoration(labelText: rotulo, prefixText: 'R\$ ', hintText: '0,00'),
    );
  }
}

/// Mostra um erro em barra inferior.
void avisar(BuildContext context, String texto) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(texto)));
}

/// Ícones que dá para escolher ao criar uma categoria.
const iconesDeCategoria = [
  'mercado', 'moradia', 'contas', 'restaurante', 'transporte', 'carro', 'combustivel', 'saude',
  'farmacia', 'academia', 'beleza', 'educacao', 'bebe', 'lazer', 'viagem', 'vestuario',
  'assinaturas', 'celular', 'pets', 'presentes', 'doacao', 'tarifas', 'investimento', 'salario',
  'trabalho', 'extra', 'outros',
];

/// Cores das categorias (contraste bom no papel branco e no modo escuro).
const coresDeCategoria = [
  '#2E7D4F', '#3B7F8C', '#4A6FA5', '#6A4FB0', '#9C4FA0', '#C24E7E',
  '#B83A5E', '#C2563A', '#D08A1E', '#8A5A2B', '#7A6A2E', '#50607A',
];

Color corDeHex(String hex) => Color(int.parse(hex.replaceFirst('#', 'FF'), radix: 16));

String hexDeCor(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
