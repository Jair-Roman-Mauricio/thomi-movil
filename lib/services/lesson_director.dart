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

  int _gen = 0;
  BrainCall? _call;
  final _history = <Map<String, String>>[];
  final _spoken = StringBuffer();
  StreamSubscription? _levelSub;

  /// El estudiante mantiene presionado el botón de hablar.
  final pressing = ValueNotifier(false);
  int _pressGen = 0;
  ClassState _beforePress = ClassState.ready;
  Timer? _livePartial;

  /// Espera a que el estudiante responda una pregunta del profesor (si no, él continúa).
  Timer? _waitTimer;
  bool _disposed = false;
  bool _started = false;

  /// "Buena pregunta, Jair, la responderé.": sintetizada al inicio para decirla sin demora
  /// mientras el cerebro prepara la respuesta.
  Future<Utterance>? _ack;
  String get _ackText => 'Buena pregunta, $studentName, la responderé.';

  Future<void> init() async {
    voice = await pickVoice();
    voiceLabel.value = voice.label;
    if (voice is DeviceVoice) {
      notice.value = 'No encontré el servidor de voz; uso la voz del dispositivo. Inicia el contenedor con docker compose up.';
    }
    await ears.init();
    voiceLabel.value = '${voice.label} · oído: ${ears.label}';
    // El estudiante habla manteniendo presionado el botón (pressTalk / releaseTalk). El micrófono se
    // abre desde el inicio para que la grabación empiece sin demora y el medidor muestre el nivel.
    if (!await ears.mic.start()) {
      notice.value = 'No tengo permiso para usar el micrófono. Actívalo en los ajustes del dispositivo.';
    }
    _ack = voice.prepare(_ackText)..ignore();
    _levelSub = ears.mic.levels.listen((db) => micLevel.value = ((db + 60) / 50).clamp(0.0, 1.0));
    state.value = ClassState.ready;
  }

  // ------------------------------------------------------------------ control público

  Future<void> start() async {
    send({'op': 'deck', 'deck': lesson.raw});
    _started = true;
    unawaited(_runFrom(0, _Mode.fresh, gen: ++_gen));
  }

  /// Botón de hablar presionado: el profesor se calla al instante y se graba al estudiante.
  Future<void> pressTalk() async {
    if (!_started || pressing.value) return;
    // Sin Whisper ni Scribe: el reconocedor del sistema escucha por su cuenta hasta que el estudiante calla
    if (!ears.canTranscribe) return interrupt();
    pressing.value = true;
    _beforePress = state.value;
    ears.mic.beginManual();
    _pressGen = await _silence();
    state.value = ClassState.listening;
    heard.value = '';
    send({'op': 'state', 'value': 'listening'});
    // Transcripción en vivo de lo que va diciendo. Solo con Whisper (local): con Scribe cada
    // vistazo reenviaría todo el audio y se cobraría varias veces.
    if (!ears.whisper) return;
    var busy = false;
    _livePartial = Timer.periodic(const Duration(milliseconds: 2000), (_) async {
      final pcm = ears.mic.manualCapture;
      if (busy || !pressing.value || pcm == null || pcm.length < 16000) return;
      busy = true;
      final t = await ears.transcribe(pcm);
      busy = false;
      if (pressing.value && t != null && t.isNotEmpty && !_isNoise(t)) heard.value = t;
    });
  }

  /// Botón suelto: se transcribe lo grabado y el profesor responde.
  Future<void> releaseTalk() async {
    if (!pressing.value) return;
    pressing.value = false;
    _livePartial?.cancel();
    final gen = _pressGen;
    final pcm = ears.mic.endManual();
    // Si respondía a una pregunta del profesor, no es una interrupción
    final interrupted = _beforePress != ClassState.listening;
    // Menos de ~0,4 s es un toque sin querer, no una pregunta
    var text = '';
    if (pcm != null && pcm.length >= 12800) {
      heard.value = 'Transcribiendo…';
      text = await ears.transcribe(pcm) ?? '';
    }
    if (gen != _gen || _disposed) return;
    if (_isNoise(text) || text.trim().isEmpty) {
      heard.value = '';
      return _afterEmptyTurn(gen);
    }
    heard.value = text;
    return _answer(gen, text, interrupted: interrupted);
  }

  /// No se entendió nada: todo vuelve a como estaba antes de presionar.
  void _afterEmptyTurn(int gen) {
    switch (_beforePress) {
      case ClassState.listening:
        _awaitStudent(gen);
      case ClassState.paused || ClassState.finished:
        state.value = _beforePress;
        send({'op': 'state', 'value': 'idle'});
      default:
        unawaited(_runFrom(slide.value, _Mode.resume, gen: gen));
    }
  }

  /// El profesor hizo una pregunta: espera a que el estudiante presione el botón para responder.
  void _awaitStudent(int gen) {
    state.value = ClassState.listening;
    heard.value = '';
    send({'op': 'state', 'value': 'listening'});
    _waitTimer?.cancel();
    _waitTimer = Timer(const Duration(seconds: 20), () {
      if (gen == _gen && !pressing.value && !_disposed) unawaited(_answer(gen, '(el estudiante se quedó callado)', interrupted: false));
    });
  }

  /// Sin servicio de transcripción: el reconocedor del sistema escucha hasta que el estudiante calla.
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
    _livePartial?.cancel();
    _waitTimer?.cancel();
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
    _waitTimer?.cancel();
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
      if (control == 'PREGUNTAR') return ears.canTranscribe ? _awaitStudent(gen) : _listenAndAnswer(gen, interrupted: false);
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
    // A una pregunta, el profesor la reconoce al instante y responde en streaming detrás
    final acknowledge = interrupted && _isQuestion(text);
    final control = await _perform(_answerPrompt(text, interrupted, acknowledged: acknowledge), gen, preface: acknowledge ? _ack : null);
    if (gen != _gen) return;
    switch (control) {
      case 'PREGUNTAR' || 'ESPERAR':
        return ears.canTranscribe ? _awaitStudent(gen) : _listenAndAnswer(gen, interrupted: false);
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
  Future<String?> _perform(String prompt, int gen, {Future<Utterance>? preface}) async {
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
      // Si el estudiante ya interrumpió, no se sintetiza lo que quedaba del turno cancelado
      if (gen != _gen || beats.isClosed) return;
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

    ears.mic.vad
      ..echoMode = true
      ..marginDb = 16
      ..openFrames = 12;

    // La frase de reconocimiento suena mientras el cerebro ya está escribiendo la respuesta
    if (preface != null) {
      try {
        final u = await preface;
        if (gen == _gen) await _say(_ackText, u);
      } catch (_) {
        // Si no se pudo sintetizar, se responde directamente
      }
    }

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
      // Un fallo momentáneo del servidor de voz (reinicio, CPU saturada) no debe cambiarle la voz
      // al profesor: se reintenta y, si sigue fallando, la frase se muestra en subtítulo.
      Utterance? u;
      for (var attempt = 0; attempt < 3 && gen == _gen; attempt++) {
        try {
          u = await (attempt == 0 ? job : voice.prepare(text));
          break;
        } on VoiceUnavailable {
          await Future.delayed(Duration(milliseconds: 800 * (attempt + 1)));
        }
      }
      if (gen != _gen) break;
      if (u == null) {
        notice.value = 'El servidor de voz no responde; sigo con subtítulos mientras se recupera.';
        state.value = ClassState.talking;
        caption.value = text;
        await Future.delayed(Duration(milliseconds: 380 * text.split(' ').length));
        _spoken.write('$text ');
        continue;
      }
      if (gen != _gen) break;
      await _say(text, u);
      _spoken.write('$text ');
    }
    await sub.cancel();
    ears.mic.vad
      ..echoMode = false
      ..marginDb = 10
      ..openFrames = 10;
    if (gen == _gen) {
      _remember(prompt, raw.toString());
      send({'op': 'state', 'value': 'idle'});
      caption.value = '';
    }
    return control;
  }

  Future<void> _say(String text, Utterance u) async {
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
  }

  static final _questionStart = RegExp(
    r'^(qu[eé]|c[oó]mo|por ?qu[eé]|cu[aá]l|cu[aá]ndo|d[oó]nde|qui[eé]n|para qu[eé]|puede|podr[ií]a|se puede|y si|profe)\b',
    caseSensitive: false,
  );

  static bool _isQuestion(String t) {
    final s = t.trim().toLowerCase().replaceAll(RegExp(r'^[¿¡\s,]+'), '');
    return t.contains('?') || t.contains('¿') || _questionStart.hasMatch(s);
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
            'Puedes empezar con un conector natural ("como te decía…", "continuemos"). Termina con [SIGUIENTE].';
      case _Mode.fresh:
        final extra = i == 0
            ? 'Es el inicio de la clase: saluda al estudiante por su nombre con [GESTO:saludar], preséntate brevemente y con cordialidad, y explica qué van a ver hoy y por qué importa.'
            : i == total - 1
                ? 'Es la última diapositiva: resume en tres ideas, deja el reto, despídete con cordialidad y pregúntale si tiene alguna duda. Termina con [PREGUNTAR].'
                : (i == 2 || i == 4)
                    ? 'Al terminar, hazle una pregunta corta al estudiante para comprobar que entendió, y termina con [PREGUNTAR] en lugar de [SIGUIENTE].'
                    : 'Termina con [SIGUIENTE].';
        return '$head\nExplica esta diapositiva ahora, en 70 a 130 palabras. $extra';
    }
  }

  String _answerPrompt(String text, bool interrupted, {bool acknowledged = false}) {
    final s = lesson.slides[slide.value];
    final last = _tail(_spoken.toString().trim(), 260);
    return '''Estás en la DIAPOSITIVA ${slide.value + 1} (id: ${s.id}).
${s.describe()}
${interrupted ? 'El estudiante te interrumpió mientras explicabas' : 'Le hiciste una pregunta al estudiante'}${last.isEmpty ? '' : '; lo último que dijiste fue: «$last»'}.
El estudiante dijo: «$text»
${acknowledged ? 'Ya le dijiste en voz alta: «$_ackText». No lo repitas ni vuelvas a decir "buena pregunta": empieza directamente con la respuesta.\n' : ''}
Responde como un profesor real, en 30 a 110 palabras:
- Si es una pregunta, respóndela bien (puedes señalar o ampliar elementos de la diapositiva actual).
- Si dice que no entiende, explícalo con otra analogía más simple.
- Si respondió a tu pregunta, reconoce lo que acertó y corrige con precisión lo que no.
- Si fue algo sin relación con la clase, respóndelo con cortesía en una frase y vuelve al tema.
Termina con UNA etiqueta de control: [CONTINUAR] para retomar donde ibas, [REPETIR] si conviene explicar de nuevo
toda la diapositiva, [SIGUIENTE] si ya pueden avanzar, o [PREGUNTAR] si le hiciste otra pregunta y esperas respuesta.''';
  }

  static String _tail(String s, int n) => s.length <= n ? s : '…${s.substring(s.length - n)}';
}
