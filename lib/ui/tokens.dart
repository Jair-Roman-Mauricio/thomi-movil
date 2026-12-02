import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Tokens de THOMY: la familia visual de Aula (cristal líquido, filo de luz, píldoras)
/// sobre blanco, con un único acento azul que es también el color del holograma.
abstract final class T {
  static const fondo = Color(0xFFF5F7FB);
  static const superficie = Color(0xFFFFFFFF);
  static const texto = Color(0xFF0B0D12);
  static const texto2 = Color(0xFF4A5163);
  static const texto3 = Color(0xFF6E7587);
  static const linea = Color(0x140C1220);
  static const lineaFuerte = Color(0x290C1220);
  static const acento = Color(0xFF1F6BFF);
  static const acentoSuave = Color(0x1A1F6BFF);
  static const tinta = Color(0xFF0B0D12);
  static const ok = Color(0xFF14A66B);
  static const alerta = Color(0xFFD9822B);

  static const radio = 12.0;
  static const radioPanel = 18.0;

  static const salida = Cubic(0.23, 1, 0.32, 1);

  static TextStyle titulo(double size, {FontWeight weight = FontWeight.w600, Color color = texto}) =>
      GoogleFonts.bricolageGrotesque(fontSize: size, fontWeight: weight, color: color, height: 1.08, letterSpacing: -0.025 * size);

  static TextStyle cuerpo(double size, {FontWeight weight = FontWeight.w400, Color color = texto, double height = 1.45}) =>
      GoogleFonts.geist(fontSize: size, fontWeight: weight, color: color, height: height);

  static TextStyle dato(double size, {FontWeight weight = FontWeight.w500, Color color = texto3}) =>
      GoogleFonts.geistMono(fontSize: size, fontWeight: weight, color: color, letterSpacing: 0.2, fontFeatures: const [FontFeature.tabularFigures()]);

  static ThemeData tema() {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: acento, brightness: Brightness.light, surface: superficie, primary: acento),
      scaffoldBackgroundColor: fondo,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
    );
    return base.copyWith(
      textTheme: GoogleFonts.geistTextTheme(base.textTheme).apply(bodyColor: texto, displayColor: texto),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: acento,
        selectionColor: acento.withValues(alpha: 0.22),
        selectionHandleColor: acento,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(texto.withValues(alpha: 0.18)),
        radius: const Radius.circular(8),
        thickness: const WidgetStatePropertyAll(6),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: tinta, borderRadius: BorderRadius.circular(8)),
        textStyle: cuerpo(12, color: Colors.white, weight: FontWeight.w500),
      ),
    );
  }
}
