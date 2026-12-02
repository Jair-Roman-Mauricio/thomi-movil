import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/catalog.dart';
import '../models/lesson.dart';
import 'brain.dart';
import 'ears.dart';
import 'script_parser.dart';
import 'voice.dart';

enum ClassState { preparing, ready, talking, listening, thinking, paused, finished, error }

enum _Mode { fresh, resume, again }

/// Dirige la clase: pide al cerebro lo que el profesor dice y hace, lo convierte en voz y gestos,
/// y cede la palabra cuando el estudiante habla.
///
/// Cada "turno" del profesor lleva un número de generación; interrumpir sube el número y todo
/// lo que estaba en curso (streaming del LLM, síntesis, audio) se descarta sin esperar.
class LessonDirector {
  LessonDirector({required this.lesson, required this.send});

  final Lesson lesson;
  final void Function(Map<String, dynamic> cmd) send;

  final brain = Brain();
  final ears = Ears();
  late Voice voice;

  final state = ValueNotifier(ClassState.preparing);
  final caption = ValueNotifier('');
  final heard = ValueNotifier('');
  final slide = ValueNotifier(0);
  final notice = ValueNotifier<String?>(null);
  final voiceLabel = ValueNotifier('');
  final micLevel = ValueNotifier(0.0);

  /// Interrumpir hablando (manos libres). Si es false, solo con el botón.
  final handsFree = ValueNotifier(true);

  int _gen = 0;
  BrainCall? _call;
  final _history = <Map<String, String>>[];
  final _spoken = StringBuffer();
  StreamSubscription? _bargeSub;
  StreamSubscription? _levelSub;
  bool _disposed = false;

  Future<void> init() async {
    voice = await pickVoice();
    voiceLabel.value = voice.label;
    if (voice is DeviceVoice) {
      notice.value = 'No encontré el servidor de voz; uso la voz del dispositivo. Inicia el contenedor con docker compose up.';
    }
    await ears.init();
    voiceLabel.value = '${voice.label} · oído: ${ears.label}';
    _bargeSub = ears.mic.events.listen((e) {
      if (e == EarEvent.speechStart && state.value == ClassState.talking && handsFree.value) interrupt();
    });
    _levelSub = ears.mic.levels.listen((db) => micLevel.value = ((db + 60) / 50).clamp(0.0, 1.0));
    state.value = ClassState.ready;
  }

  // ------------------------------------------------------------------ control público

  Future<void> start() async {
    send({'op': 'deck', 'deck': lesson.raw});
    unawaited(_runFrom(0, _Mode.fresh, gen: ++_gen));
  }

  /// El estudiante quiere hablar (botón "levantar la mano" o voz detectada).
  Future<void> interrupt() async {
    if (state.value == ClassState.listening) return;
    final gen = await _silence();
    unawaited(_listenAndAnswer(gen, interrupted: true));
  }

  /// Pregunta escrita (útil en ambientes muy ruidosos o en escritorio).
  Future<void> ask(String text) async {
    if (text.trim().isEmpty) return;
    final gen = await _silence();
    heard.value = text;
    unawaited(_answer(gen, text, interrupted: true));
  }

  Future<void> pause() async {
    await _silence();
    state.value = ClassState.paused;
    send({'op': 'state', 'value': 'idle'});
  }

  /// El estudiante empezó a escribir: el profesor se calla y lo mira, esperando la pregunta.
  Future<void> hold() async {
    if (state.value == ClassState.finished) return;
    await _silence();
    await ears.mic.stop();
    state.value = ClassState.listening;
    heard.value = '';
    send({'op': 'state', 'value': 'listening'});
  }

  Future<void> resume() async => unawaited(_runFrom(slide.value, _Mode.resume, gen: ++_gen));

  Future<void> goTo(int index) async {
    await _silence();
    _spoken.clear();
    unawaited(_runFrom(index, _Mode.fresh, gen: _gen));
  }

  Future<void> dispose() async {
    _disposed = true;
    _gen++;
    _call?.cancel();
    await _bargeSub?.cancel();
    await _levelSub?.cancel();
    await voice.stop();
    await voice.dispose();
    await ears.dispose();
  }

  // ------------------------------------------------------------------ flujo

  /// Corta todo lo que el profesor está haciendo y devuelve la nueva generación.
  Future<int> _silence() async {
    final gen = ++_gen;
    _call?.cancel();
    _call = null;
    await voice.stop();
    send({'op': 'mouthStop'});
    caption.value = '';
    return gen;
  }

  Future<void> _runFrom(int i, _Mode mode, {required int gen}) async {
    final total = lesson.slides.length;
    while (i < total && gen == _gen) {
      if (i != slide.value || mode == _Mode.fresh) {
        if (i != slide.value) _spoken.clear();
        send({'op': 'goto', 'index': i, 'gesture': i > slide.value});
        slide.value = i;
        await Future.delayed(const Duration(milliseconds: 700));
      }
      final control = await _perform(_slidePrompt(i, mode), gen);
      if (gen != _gen) return;
      if (control == 'PREGUNTAR') return _listenAndAnswer(gen, interrupted: false);
      if (control == 'REPETIR') {
        mode = _Mode.again;
        continue;
      }
      i++;
      mode = _Mode.fresh;
    }
    if (gen == _gen && i >= total) {
      state.value = ClassState.finished;
      send({'op': 'state', 'value': 'idle'});
      await ears.mic.stop();
    }
  }

  Future<void> _listenAndAnswer(int gen, {required bool interrupted}) async {
    if (gen != _gen) return;
    state.value = ClassState.listening;
    heard.value = '';
    send({'op': 'state', 'value': 'listening'});
    final echoOf = _spoken.toString();
    var text = await ears.hear(onPartial: (t) => heard.value = t);
    if (gen != _gen || _disposed) return;
    if (_isNoise(text) || (interrupted && _isEcho(text, echoOf))) text = '';
    if (text.trim().isEmpty) {
      heard.value = '';
      // Ruido o silencio: si fue una interrupción falsa, sigue; si esperaba respuesta, la da él.
      if (interrupted) return _runFrom(slide.value, _Mode.resume, gen: gen);
      return _answer(gen, '(el estudiante se quedó callado)', interrupted: false);
    }
    return _answer(gen, text, interrupted: interrupted);
  }

  Future<void> _answer(int gen, String text, {required bool interrupted}) async {
    state.value = ClassState.thinking;
    send({'op': 'state', 'value': 'thinking'});
    final control = await _perform(_answerPrompt(text, interrupted), gen);
    if (gen != _gen) return;
    switch (control) {
      case 'PREGUNTAR' || 'ESPERAR':
        return _listenAndAnswer(gen, interrupted: false);
      case 'REPETIR':
        return _runFrom(slide.value, _Mode.again, gen: gen);
      case 'SIGUIENTE':
        return _runFrom(slide.value + 1, _Mode.fresh, gen: gen);
      default:
        return interrupted ? _runFrom(slide.value, _Mode.resume, gen: gen) : _runFrom(slide.value + 1, _Mode.fresh, gen: gen);
    }
  }

  /// Un turno del profesor: streaming del LLM → frases → voz (preparada en cadena para que no
  /// haya pausas) y acciones físicas en su lugar. Devuelve la etiqueta de control final.
  Future<String?> _perform(String prompt, int gen) async {
    final messages = [
      {'role': 'system', 'content': _system()},
      ..._history,
      {'role': 'user', 'content': prompt},
    ];
    final call = brain.think(messages);
    _call = call;
    final beats = StreamController<Object>();
    final parser = ScriptParser();
    final raw = StringBuffer();
    Future<void> chain = Future.value();
    String? control;

    void push(List<Beat> list) {
      for (final b in list) {
        if (b is Say) {
          // Síntesis encadenada: la frase n+1 se prepara mientras suena la n
          final job = chain.then((_) => voice.prepare(b.text));
          chain = job.then((_) {}, onError: (_) {});
          beats.add((b.text, job));
        } else {
          beats.add(b);
        }
      }
    }

    final sub = call.text.listen(
      (chunk) {
        raw.write(chunk);
        push(parser.feed(chunk));
      },
      onError: (Object e) {
        notice.value = '$e';
        if (!beats.isClosed) beats.close();
      },
      onDone: () {
        push(parser.close());
        if (!beats.isClosed) beats.close();
      },
      cancelOnError: true,
    );

    if (handsFree.value) await ears.mic.start();
    ears.mic.vad
      ..echoMode = true
      ..marginDb = 16
      ..openFrames = 12;

    await for (final item in beats.stream) {
      if (gen != _gen) break;
      if (item is Act) {
        if (const {'SIGUIENTE', 'PREGUNTAR', 'CONTINUAR', 'REPETIR', 'ESPERAR'}.contains(item.name)) {
          control = item.name;
        } else {
          _act(item);
        }
        continue;
      }
      final (text, job) = item as (String, Future<Utterance>);
      Utterance u;
      try {
        u = await job;
      } on VoiceUnavailable catch (e) {
        if (voice is DeviceVoice) rethrow;
        notice.value = '${e.message} Cambio a la voz del dispositivo.';
        await voice.dispose();
        voice = DeviceVoice();
        voiceLabel.value = voice.label;
        chain = Future.value();
        u = await voice.prepare(text);
      }
      if (gen != _gen) break;
      state.value = ClassState.talking;
      caption.value = text;
      send({'op': 'state', 'value': 'talking'});
      await voice.play(
        u,
        onStart: (tl) {
          if (tl != null) send({'op': 'timeline', ...tl.toJson(), 'offset': 60});
        },
        onWord: (w, ms) => send({'op': 'word', 'text': w, 'dur': ms}),
      );
      _spoken.write('$text ');
    }
    await sub.cancel();
    if (gen == _gen) {
      _remember(prompt, raw.toString());
      send({'op': 'state', 'value': 'idle'});
      caption.value = '';
    }
    return control;
  }

  void _act(Act a) {
    switch (a.name) {
      case 'SEÑALAR' || 'SENALAR':
        if (a.arg != null) send({'op': 'point', 'el': a.arg, 'hold': 3600});
      case 'ZOOM':
        if (a.arg != null) send({'op': 'zoom', 'el': a.arg});
      case 'ALEJAR':
        send({'op': 'zoomOut'});
      case 'CAMINAR':
        send({'op': 'walk', 'to': {'izquierda': 'left', 'centro': 'center', 'derecha': 'right'}[a.arg] ?? 'home'});
      case 'GESTO':
        final g = {'reir': 'laugh', 'reír': 'laugh', 'saludar': 'wave', 'asentir': 'nod', 'pensar': 'nod'}[a.arg?.toLowerCase()];
        if (g != null) send({'op': 'gesture', 'name': g});
        if (a.arg?.toLowerCase() == 'pensar') send({'op': 'look', 'target': 'slide'});
    }
  }

  void _remember(String prompt, String reply) {
    _history
      ..add({'role': 'user', 'content': prompt})
      ..add({'role': 'assistant', 'content': reply});
    while (_history.length > 16) {
      _history.removeAt(0);
    }
  }

  /// Frases que Whisper "escucha" cuando solo hay ruido o silencio.
  static final _hallucination = RegExp(
    r'amara\.org|subt[ií]tulos|gracias por ver|suscr[ií]bete|^\W*(gracias|m[uú]sica|aplausos)?\W*$',
    caseSensitive: false,
  );

  static bool _isNoise(String t) => _hallucination.hasMatch(t.trim());

  /// El micrófono captó la voz del propio profesor por el parlante: casi todas sus palabras
  /// ya las dijo él hace un momento.
  static bool _isEcho(String heard, String spoken) {
    final words = _words(heard);
    if (words.isEmpty) return false;
    final said = _words(_tail(spoken, 500)).toSet();
    final hits = words.where(said.contains).length;
    return words.length >= 2 && hits / words.length >= 0.7;
  }

  static List<String> _words(String t) =>
      t.toLowerCase().split(RegExp(r'[^a-záéíóúñü0-9]+')).where((w) => w.length > 2).toList();

  // ------------------------------------------------------------------ prompts

  String _system() => '''$jaimePersona
Clase de hoy: "${lesson.title}" del curso "${lesson.course}". Tiene ${lesson.slides.length} diapositivas.
El estudiante se llama $studentName. Llámalo por su nombre de vez en cuando, no siempre.''';

  String _slidePrompt(int i, _Mode mode) {
    final s = lesson.slides[i];
    final total = lesson.slides.length;
    final head = 'DIAPOSITIVA ${i + 1} de $total (id: ${s.id})\n${s.describe()}';
    switch (mode) {
      case _Mode.again:
        return '$head\nEl estudiante no terminó de entender esta diapositiva. Explícala otra vez con una analogía distinta y más simple, '
            'en 60 a 100 palabras, sin repetir frases que ya dijiste. Termina con [SIGUIENTE].';
      case _Mode.resume:
        final said = _spoken.toString().trim();
        return '$head\nRetoma la explicación de esta diapositiva justo donde la dejaste. '
            '${said.isEmpty ? '' : 'Ya dijiste: «${_tail(said, 400)}». No lo repitas. '}'
            'Puedes empezar con un conector natural ("bueno, como te decía…"). Termina con [SIGUIENTE].';
      case _Mode.fresh:
        final extra = i == 0
            ? 'Es el inicio de la clase: saluda al estudiante por su nombre con [GESTO:saludar], preséntate en una frase con una broma ligera y cuenta qué van a ver hoy.'
            : i == total - 1
                ? 'Es la última diapositiva: resume en tres ideas, deja el reto, despídete con calidez y pregúntale si tiene alguna duda. Termina con [PREGUNTAR].'
                : (i == 2 || i == 4)
                    ? 'Al terminar, hazle una pregunta corta al estudiante para comprobar que entendió, y termina con [PREGUNTAR] en lugar de [SIGUIENTE].'
                    : 'Termina con [SIGUIENTE].';
        return '$head\nExplica esta diapositiva ahora, en 70 a 130 palabras. $extra';
    }
  }

  String _answerPrompt(String text, bool interrupted) {
    final s = lesson.slides[slide.value];
    final last = _tail(_spoken.toString().trim(), 260);
    return '''Estás en la DIAPOSITIVA ${slide.value + 1} (id: ${s.id}).
${s.describe()}
${interrupted ? 'El estudiante te interrumpió mientras explicabas' : 'Le hiciste una pregunta al estudiante'}${last.isEmpty ? '' : '; lo último que dijiste fue: «$last»'}.
El estudiante dijo: «$text»

Responde como un profesor real, en 30 a 110 palabras:
- Si es una pregunta, respóndela bien (puedes señalar o ampliar elementos de la diapositiva actual).
- Si dice que no entiende, explícalo con otra analogía más simple.
- Si respondió a tu pregunta, valora lo que acertó con calidez y corrige con claridad lo que no.
- Si fue algo sin relación o una broma, síguele la broma en una frase y vuelve al tema.
Termina con UNA etiqueta de control: [CONTINUAR] para retomar donde ibas, [REPETIR] si conviene explicar de nuevo
toda la diapositiva, [SIGUIENTE] si ya pueden avanzar, o [PREGUNTAR] si le hiciste otra pregunta y esperas respuesta.''';
  }

  static String _tail(String s, int n) => s.length <= n ? s : '…${s.substring(s.length - n)}';
}
