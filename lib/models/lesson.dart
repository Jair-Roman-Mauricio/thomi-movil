import 'dart:convert';

import 'package:flutter/services.dart';

/// Una clase: diapositivas que la escena 3D dibuja y que el cerebro (DeepSeek) explica.
class Lesson {
  Lesson(this.raw)
      : id = raw['id'] as String,
        course = raw['curso'] as String,
        title = raw['titulo'] as String,
        slides = (raw['slides'] as List).map((s) => Slide(s as Map<String, dynamic>)).toList();

  final Map<String, dynamic> raw;
  final String id;
  final String course;
  final String title;
  final List<Slide> slides;

  static Future<Lesson> load(String asset) async => Lesson(jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>);
}

class Slide {
  Slide(this.raw)
      : id = raw['id'] as String,
        layout = raw['layout'] as String,
        title = raw['titulo'] as String,
        notes = (raw['notas'] ?? '') as String;

  final Map<String, dynamic> raw;
  final String id;
  final String layout;
  final String title;
  final String notes;

  /// Elementos señalables (id → texto visible), para que el profesor sepa a qué apuntar.
  Map<String, String> get elements {
    final out = <String, String>{};
    for (final it in (raw['items'] as List? ?? const [])) {
      out[it['id'] as String] = (it['texto'] as String).replaceAll('**', '');
    }
    for (final n in (raw['nodos'] as List? ?? const [])) {
      out[n['id'] as String] = '${n['titulo']} (${(n['detalle'] ?? '').toString().replaceAll('\n', ', ')})';
    }
    for (final f in (raw['filas'] as List? ?? const [])) {
      out[f['id'] as String] = (f['celdas'] as List).join(' | ');
    }
    if (raw['codigo'] != null) {
      final lines = (raw['codigo'] as String).split('\n');
      for (final r in (raw['resaltados'] as List? ?? const [])) {
        out[r['id'] as String] = (r['lineas'] as List).map((l) => lines[(l as int) - 1].trim()).join(' / ');
      }
    }
    return out;
  }

  /// Descripción en texto de la diapositiva para el prompt.
  String describe() {
    final b = StringBuffer('Título: $title\n');
    if (raw['subtitulo'] != null) b.writeln('Subtítulo: ${raw['subtitulo']}');
    if (raw['codigo'] != null) b.writeln('Código en pantalla:\n${raw['codigo']}');
    if (raw['aristas'] != null) {
      for (final a in raw['aristas'] as List) {
        b.writeln('Conexión: ${a['de']} → ${a['a']}${a['etiqueta'] != null ? ' (${a['etiqueta']})' : ''}');
      }
    }
    final els = elements;
    if (els.isNotEmpty) {
      b.writeln('Elementos que puedes señalar o ampliar (id: contenido):');
      els.forEach((k, v) => b.writeln('- $k: $v'));
    }
    if (notes.isNotEmpty) b.writeln('Notas del profesor (guía, no las leas literal): $notes');
    return b.toString();
  }
}
