/// A caderneta da casa: papel branco, caneta azul, marca-texto amarelo, caneta vermelha.
library;

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

class Cores extends ThemeExtension<Cores> {
  final Color papel;
  final Color tinta;
  final Color lapis; // texto secundário
  final Color linha; // divisórias
  final Color caneta; // ações e valores digitados
  final Color marcaTexto; // quanto já foi gasto
  final Color vermelho; // passou do limite
  final Color receita;

  const Cores({
    required this.papel,
    required this.tinta,
    required this.lapis,
    required this.linha,
    required this.caneta,
    required this.marcaTexto,
    required this.vermelho,
    required this.receita,
  });

  static const dia = Cores(
    papel: Color(0xFFFFFFFF),
    tinta: Color(0xFF1C2B27),
    lapis: Color(0xFF5F6E69),
    linha: Color(0xFFE3E8E5),
    caneta: Color(0xFF1F3FBF),
    marcaTexto: Color(0xFFFFD84D),
    vermelho: Color(0xFFD7263D),
    receita: Color(0xFF1F7A4D),
  );

  static const noite = Cores(
    papel: Color(0xFF101614),
    tinta: Color(0xFFE6EEEA),
    lapis: Color(0xFF9AA8A3),
    linha: Color(0xFF24302C),
    caneta: Color(0xFF9DB0FF),
    marcaTexto: Color(0xFFE9C53A),
    vermelho: Color(0xFFFF6B7A),
    receita: Color(0xFF6FD3A0),
  );

  static Cores de(BuildContext c) => Theme.of(c).extension<Cores>()!;

  @override
  Cores copyWith() => this;

  @override
  Cores lerp(Cores? other, double t) => t < .5 ? this : (other ?? this);
}

/// Quatro tamanhos. Números sempre com algarismos de mesma largura.
class Texto {
  static const _tab = [FontFeature.tabularFigures()];

  static TextStyle _base(double tamanho, FontWeight peso, double altura) =>
      GoogleFonts.instrumentSans(fontSize: tamanho, fontWeight: peso, height: altura, fontFeatures: _tab);

  /// Valor principal da tela.
  static TextStyle valor = _base(44, FontWeight.w600, 1.05).copyWith(letterSpacing: -1);

  /// Títulos de tela e de seção.
  static TextStyle titulo = _base(24, FontWeight.w600, 1.15).copyWith(letterSpacing: -.3);

  /// Texto corrido, linhas de lista.
  static TextStyle corpo = _base(17, FontWeight.w400, 1.35);
  static TextStyle corpoForte = _base(17, FontWeight.w600, 1.35);

  /// Rótulos e detalhes.
  static TextStyle detalhe = _base(14, FontWeight.w400, 1.35);
  static TextStyle detalheForte = _base(14, FontWeight.w600, 1.35);
}

ThemeData criarTema(Brightness brilho) {
  final c = brilho == Brightness.dark ? Cores.noite : Cores.dia;
  final esquema = ColorScheme.fromSeed(
    seedColor: c.caneta,
    brightness: brilho,
    primary: c.caneta,
    onPrimary: brilho == Brightness.dark ? const Color(0xFF0B1240) : Colors.white,
    surface: c.papel,
    onSurface: c.tinta,
    error: c.vermelho,
    outlineVariant: c.linha,
  );
  final fonte = GoogleFonts.instrumentSans().fontFamily;

  return ThemeData(
    useMaterial3: true,
    brightness: brilho,
    colorScheme: esquema,
    scaffoldBackgroundColor: c.papel,
    fontFamily: fonte,
    extensions: [c],
    dividerTheme: DividerThemeData(color: c.linha, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: c.papel,
      foregroundColor: c.tinta,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 20,
      titleTextStyle: Texto.titulo.copyWith(color: c.tinta, fontSize: 20),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.linha)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.linha, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.caneta, width: 2)),
      labelStyle: Texto.corpo.copyWith(color: c.lapis),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: c.caneta,
        textStyle: Texto.corpoForte,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: c.caneta, textStyle: Texto.corpoForte, minimumSize: const Size(44, 44)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.papel,
      indicatorColor: c.marcaTexto.withValues(alpha: .55),
      labelTextStyle: WidgetStatePropertyAll(Texto.detalhe.copyWith(fontSize: 12, color: c.tinta)),
      height: 68,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.tinta,
      contentTextStyle: Texto.detalhe.copyWith(color: c.papel, fontSize: 15),
    ),
  );
}
