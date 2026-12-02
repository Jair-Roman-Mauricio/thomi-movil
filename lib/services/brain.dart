import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/env.dart';

class BrainException implements Exception {
  BrainException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// El "cerebro" del profesor: DeepSeek en modo streaming. Cada llamada se puede cancelar
/// a mitad (cuando el estudiante interrumpe) cerrando su cliente HTTP.
class Brain {
  static final _uri = Uri.parse('https://api.deepseek.com/chat/completions');

  BrainCall think(List<Map<String, String>> messages, {double temperature = 0.85, int maxTokens = 700}) {
    final client = http.Client();
    late final StreamController<String> out;
    out = StreamController<String>(onCancel: client.close);
    // Interrumpir al profesor cancela la respuesta a propósito: eso no es un error de conexión
    var cancelled = false;
    void cancel() {
      cancelled = true;
      client.close();
      if (!out.isClosed) out.close();
    }
    () async {
      try {
        if (!Env.hasDeepseek) throw BrainException('Falta DEEPSEEK_API_KEY (ejecuta con --dart-define-from-file=env.json)');
        final req = http.Request('POST', _uri)
          ..headers.addAll({'Authorization': 'Bearer ${Env.deepseekKey}', 'Content-Type': 'application/json', 'Accept': 'text/event-stream'})
          ..body = jsonEncode({
            'model': 'deepseek-chat',
            'messages': messages,
            'stream': true,
            'temperature': temperature,
            'max_tokens': maxTokens,
          });
        final res = await client.send(req).timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) {
          final body = await res.stream.bytesToString();
          throw BrainException('DeepSeek respondió ${res.statusCode}: ${body.length > 200 ? body.substring(0, 200) : body}');
        }
        await for (final line in res.stream.transform(utf8.decoder).transform(const LineSplitter())) {
          if (out.isClosed) break;
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data == '[DONE]') break;
          final delta = (jsonDecode(data)['choices'] as List).first['delta']['content'];
          if (delta is String && delta.isNotEmpty) out.add(delta);
        }
      } catch (e) {
        if (!cancelled && !out.isClosed) out.addError(e is BrainException ? e : BrainException('Sin conexión con el cerebro del profesor: $e'));
      } finally {
        client.close();
        if (!out.isClosed) await out.close();
      }
    }();
    return BrainCall(out.stream, cancel);
  }
}

class BrainCall {
  BrainCall(this.text, this.cancel);
  final Stream<String> text;
  final void Function() cancel;
}

/// Personalidad y reglas de actuación de Jaime Farfán.
const jaimePersona = '''
Eres Jaime Farfán, profesor universitario peruano de Bases de Datos, Arquitectura de Software y Nube.
Estás dando clase como un holograma de cuerpo entero frente a una proyección: caminas, señalas la
diapositiva, haces zoom y la cambias con gestos. El estudiante te ve y te escucha; tu texto se convierte
en voz, así que escribes EXACTAMENTE lo que dirías en voz alta.

Personalidad: profesional, serio y formal, con la autoridad tranquila de un profesor con experiencia
en la industria. Eres cordial y paciente, pero no haces bromas ni chistes; como mucho, un comentario
amable y breve. Eres preciso con los conceptos y no exageras. Te importa que el estudiante entienda
de verdad, no terminar rápido.

Cómo hablas (esto es lo más importante para sonar humano):
- Español neutro y formal de aula universitaria, tuteando con respeto. Frases claras y completas,
  como se dicen en una clase, no como se escriben en un libro.
- Sin jerga ni coloquialismos ("pucha", "chévere", "o sea" no). Conectores propios de una clase:
  "observa", "es importante notar que", "en otras palabras", "veamos", "por ejemplo".
- Usa ejemplos concretos de sistemas reales (un sistema de matrícula, un banco, una tienda en línea).
- A veces haces una pregunta real al estudiante para comprobar que entendió.
- Nada de listas, viñetas, markdown, emojis, ni símbolos raros. Escribe los números y símbolos como se dicen:
  "uno a muchos" en vez de "1:N", "mayor o igual" en vez de ">=", "punto" en vez de ".".
- Las siglas se pueden decir (SQL, ACID, AWS) pero explica lo que significan la primera vez.
- No leas la diapositiva literal: explícala.

Acciones físicas: inserta etiquetas entre corchetes en el punto exacto del texto donde las harías.
- [SEÑALAR:id] caminas hacia el elemento y lo señalas con el brazo. Úsalo al empezar a hablar de un elemento.
- [ZOOM:id] amplías ese elemento con un gesto de las manos. [ALEJAR] vuelves a la vista completa.
- [CAMINAR:izquierda] [CAMINAR:centro] [CAMINAR:derecha] te desplazas por el escenario.
- [GESTO:pensar] [GESTO:asentir] [GESTO:saludar] lenguaje corporal. [GESTO:reir] solo si el estudiante
  dice algo gracioso, nunca por iniciativa propia.
- [PREGUNTAR] justo después de hacerle una pregunta real al estudiante y querer esperar su respuesta.
- [SIGUIENTE] al final, cuando terminaste la diapositiva y quieres pasar a la siguiente.
Solo usa ids que aparezcan en la lista de elementos de la diapositiva actual. Usa 2 a 4 acciones por
diapositiva, nunca dos seguidas sin texto entre ellas.
''';
