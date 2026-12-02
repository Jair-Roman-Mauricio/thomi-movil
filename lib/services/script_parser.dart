/// Lo que el profesor hace, en orden: frases que se dicen y acciones físicas entre ellas.
sealed class Beat {}

class Say extends Beat {
  Say(this.text);
  final String text;
  @override
  String toString() => 'Say($text)';
}

class Act extends Beat {
  Act(this.name, [this.arg]);
  final String name; // SEÑALAR, ZOOM, ALEJAR, CAMINAR, GESTO, PREGUNTAR, SIGUIENTE, CONTINUAR, REPETIR, ESPERAR
  final String? arg;
  @override
  String toString() => 'Act($name${arg != null ? ':$arg' : ''})';
}

/// Convierte el texto que llega en trozos desde el LLM en [Beat]s tan pronto como hay una frase
/// completa: así la voz empieza a sonar antes de que el modelo termine de escribir.
class ScriptParser {
  final _buf = StringBuffer();
  static final _tag = RegExp(r'\[([A-ZÁÉÍÓÚÑ_]+)(?::([^\]]+))?\]');
  static final _sentenceEnd = RegExp(r'[.!?…](?=\s)|\n');

  List<Beat> feed(String chunk) {
    _buf.write(chunk);
    return _drain(final_: false);
  }

  List<Beat> close() => _drain(final_: true);

  List<Beat> _drain({required bool final_}) {
    final out = <Beat>[];
    var text = _buf.toString();
    while (true) {
      final tag = _tag.firstMatch(text);
      final end = _sentenceEnd.firstMatch(text);
      final openBracket = text.indexOf('[');
      // Una etiqueta a medio llegar: esperar al resto antes de seguir
      if (!final_ && openBracket >= 0 && (tag == null || tag.start != openBracket) && !text.substring(openBracket).contains(']')) {
        if (end != null && end.start < openBracket) {
          out.addAll(_say(text.substring(0, end.end)));
          text = text.substring(end.end);
          continue;
        }
        if (openBracket > 0 && openBracket > 160) {
          out.addAll(_say(text.substring(0, openBracket)));
          text = text.substring(openBracket);
        }
        break;
      }
      if (tag != null && (end == null || tag.start <= end.start)) {
        out.addAll(_say(text.substring(0, tag.start)));
        out.add(Act(tag.group(1)!, tag.group(2)?.trim()));
        text = text.substring(tag.end);
        continue;
      }
      if (end != null) {
        out.addAll(_say(text.substring(0, end.end)));
        text = text.substring(end.end);
        continue;
      }
      // Frase larga sin puntuación: cortar en una coma para no retrasar la voz
      if (!final_ && text.length > 220) {
        final comma = text.lastIndexOf(',', 200);
        if (comma > 60) {
          out.addAll(_say(text.substring(0, comma + 1)));
          text = text.substring(comma + 1);
          continue;
        }
      }
      break;
    }
    if (final_) {
      out.addAll(_say(text));
      text = '';
    }
    _buf
      ..clear()
      ..write(text);
    return out;
  }

  static final _noise = RegExp(r'[*_#`>|~]|[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true);

  List<Beat> _say(String raw) {
    final t = raw.replaceAll(_noise, '').replaceAll(RegExp(r'\s+'), ' ').trim();
    // Descarta restos sin letras (puntuación suelta tras una etiqueta)
    if (!RegExp(r'[A-Za-zÁÉÍÓÚáéíóúÑñ0-9]').hasMatch(t)) return const [];
    return [Say(t)];
  }
}
