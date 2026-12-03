import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../config/env.dart';

/// Detector de voz con piso de ruido adaptativo.
///
/// El ruido de fondo (ventilador, tráfico, cafetería) sube el piso lentamente y deja de contar
/// como voz; solo un sonido claramente por encima del piso y sostenido (≈ sílabas) se considera
/// habla. Mientras el profesor habla, el umbral sube para que el eco residual no lo interrumpa.
class VoiceActivityDetector {
  VoiceActivityDetector({this.sampleRate = 16000});
  final int sampleRate;

  double _floorDb = -60;
  int _above = 0;
  int _below = 0;
  bool speaking = false;
  double levelDb = -90;

  /// dB sobre el piso para considerar voz. 10 dB en silencio; 16 dB si el profesor está hablando.
  double marginDb = 10;

  /// Tramos de 20 ms seguidos para abrir (≈ 200 ms) y cerrar (≈ 900 ms) un turno de habla.
  int openFrames = 10;
  int closeFrames = 45;

  /// Mientras el profesor habla, su voz que regresa por el parlante es "ruido": el piso la sigue
  /// aunque haya voz, y solo una voz claramente más fuerte (el estudiante, cerca del micrófono) abre turno.
  bool echoMode = false;

  /// Un turno no dura más de ~20 s: si el piso quedó desfasado, se reinicia en vez de trabarse.
  int maxSpeechFrames = 1000;
  int _speechFrames = 0;

  /// Devuelve +1 al empezar a hablar, -1 al terminar, 0 si no cambia.
  int process(Int16List frame) {
    var sum = 0.0;
    for (final s in frame) {
      sum += s * s;
    }
    final rms = math.sqrt(sum / math.max(1, frame.length)) / 32768.0;
    levelDb = 20 * math.log(math.max(rms, 1e-6)) / math.ln10;
    final isVoice = levelDb > _floorDb + marginDb && levelDb > -52;
    // El piso sigue al ruido: rápido hacia abajo, lento hacia arriba, congelado mientras hay voz.
    if (!speaking || echoMode) {
      final a = levelDb < _floorDb ? 0.2 : (echoMode ? 0.05 : 0.015);
      _floorDb = (_floorDb + (levelDb - _floorDb) * a).clamp(-80.0, -25.0);
    }
    if (isVoice) {
      _above++;
      _below = 0;
    } else {
      _below++;
      if (!speaking) _above = math.max(0, _above - 2);
    }
    if (!speaking && _above >= openFrames) {
      speaking = true;
      _speechFrames = 0;
      return 1;
    }
    if (speaking && (_below >= closeFrames || ++_speechFrames > maxSpeechFrames)) {
      speaking = false;
      _above = 0;
      return -1;
    }
    return 0;
  }

  double get floorDb => _floorDb;
}

enum EarEvent { speechStart, speechEnd }

/// Micrófono abierto con supresión de ruido, cancelación de eco y control de ganancia del sistema
/// (Android: fuente VOICE_RECOGNITION; iOS/macOS: voice processing de AVAudioEngine).
class MicMonitor {
  final _rec = AudioRecorder();
  final vad = VoiceActivityDetector();
  final _events = StreamController<EarEvent>.broadcast();
  final _levels = StreamController<double>.broadcast();
  StreamSubscription<Uint8List>? _sub;
  final _preroll = <Uint8List>[];

  /// Lo que se graba mientras el estudiante mantiene presionado el botón de hablar.
  BytesBuilder? _manual;
  BytesBuilder? _capture;
  Uint8List? lastUtterance;
  int _frames = 0;

  /// Tramos seguidos de silencio digital puro (todo ceros). Un micrófono real siempre tiene algo de
  /// ruido; ceros exactos significan que el sistema dejó de entregar audio (pasa en el emulador).
  int _deadFrames = 0;
  DateTime _lastRevive = DateTime(2000);
  bool _reviving = false;

  Stream<EarEvent> get events => _events.stream;

  /// Botón presionado: graba todo hasta soltarlo. Arranca con 200 ms de pre-roll para no
  /// cortar la primera sílaba si el estudiante habla justo al presionar.
  void beginManual() {
    final pre = _preroll.length > 10 ? _preroll.sublist(_preroll.length - 10) : _preroll;
    _manual = BytesBuilder()..add(Uint8List.fromList(pre.expand((f) => f).toList()));
  }

  /// Botón suelto: devuelve lo grabado.
  Uint8List? endManual() {
    final pcm = _manual?.takeBytes();
    _manual = null;
    return pcm;
  }

  /// Lo grabado hasta ahora con el botón presionado (para transcribir en vivo).
  Uint8List? get manualCapture => _manual?.toBytes();

  /// Lo capturado hasta ahora del turno en curso (para transcribir en vivo).
  Uint8List? get partialCapture => _capture?.toBytes();
  Stream<double> get levels => _levels.stream;
  bool get running => _sub != null;

  Future<bool> start() async {
    if (_sub != null) return true;
    if (!await _rec.hasPermission()) return false;
    final stream = await _rec.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      numChannels: 1,
      noiseSuppress: true,
      // Sin cancelación de eco: el profesor se calla mientras el estudiante mantiene presionado el botón
      echoCancel: false,
      autoGain: true,
      streamBufferSize: 640, // 20 ms
      // Sin esto Android pausa la grabación cuando el profesor empieza a hablar (pierde el foco de audio)
      audioInterruption: AudioInterruptionMode.none,
      // voiceRecognition, no voiceCommunication: esta última pone Android en modo llamada y la voz
      // del profesor sale por el canal de llamada, con menos calidad e interferencias
      androidConfig: AndroidRecordConfig(audioSource: AndroidAudioSource.voiceRecognition),
      iosConfig: IosRecordConfig(categoryOptions: [
        IosAudioCategoryOption.defaultToSpeaker,
        IosAudioCategoryOption.allowBluetooth,
        IosAudioCategoryOption.mixWithOthers,
      ]),
    ));
    final pending = BytesBuilder();
    _sub = stream.listen((chunk) {
      pending.add(chunk);
      var bytes = pending.takeBytes();
      while (bytes.length >= 640) {
        final frame = Uint8List.fromList(bytes.sublist(0, 640));
        bytes = bytes.sublist(640);
        _onFrame(frame);
      }
      pending.add(bytes);
    });
    return true;
  }

  void _onFrame(Uint8List frame) {
    final samples = frame.buffer.asInt16List(frame.offsetInBytes, frame.lengthInBytes ~/ 2);
    _deadFrames = samples.every((v) => v == 0) ? _deadFrames + 1 : 0;
    // Nunca mientras el estudiante mantiene presionado el botón: cortaría su pregunta
    if (_deadFrames > 150 && _manual == null) {
      _deadFrames = 0;
      unawaited(_revive());
    }
    final change = vad.process(samples);
    _levels.add(vad.levelDb);
    if (kDebugMode && ++_frames % 50 == 0) {
      debugPrint('[oído] nivel ${vad.levelDb.toStringAsFixed(1)} dB · piso ${vad.floorDb.toStringAsFixed(1)} dB · voz ${vad.speaking}');
    }
    // 400 ms de pre-roll para no cortar el inicio de la primera palabra
    _preroll.add(frame);
    if (_preroll.length > 20) _preroll.removeAt(0);
    _manual?.add(frame);
    _capture?.add(frame);
    if (change == 1) {
      _capture = BytesBuilder()..add(Uint8List.fromList(_preroll.expand((f) => f).toList()));
      _events.add(EarEvent.speechStart);
    } else if (change == -1) {
      lastUtterance = _capture?.takeBytes();
      _capture = null;
      _events.add(EarEvent.speechEnd);
    }
  }

  /// Reabre la grabación (como máximo cada 5 s) cuando el audio se quedó en ceros.
  Future<void> _revive() async {
    if (_reviving || DateTime.now().difference(_lastRevive) < const Duration(seconds: 5)) return;
    _reviving = true;
    _lastRevive = DateTime.now();
    if (kDebugMode) debugPrint('[oído] el micrófono entrega solo ceros: reabriendo la grabación');
    try {
      await stop();
      await Future.delayed(const Duration(milliseconds: 300));
      await start();
    } finally {
      _reviving = false;
    }
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _capture = null;
    vad.speaking = false;
    if (await _rec.isRecording()) await _rec.stop();
  }

  Future<void> dispose() async {
    await stop();
    await _rec.dispose();
    await _events.close();
    await _levels.close();
  }
}

/// Transcribe un turno de habla ya capturado (PCM 16 kHz) con ElevenLabs Scribe.
class ScribeTranscriber {
  static Future<bool> probe() async {
    if (!Env.hasElevenLabs) return false;
    try {
      return (await transcribe(Uint8List(16000 * 2 ~/ 4))) != null;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> transcribe(Uint8List pcm) async {
    final req = http.MultipartRequest('POST', Uri.parse('https://api.elevenlabs.io/v1/speech-to-text'))
      ..headers['xi-api-key'] = Env.elevenLabsKey
      ..fields['model_id'] = 'scribe_v1'
      ..fields['language_code'] = 'spa'
      ..fields['tag_audio_events'] = 'false'
      ..files.add(http.MultipartFile.fromBytes('file', _wav(pcm), filename: 'pregunta.wav'));
    final res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 20)));
    if (res.statusCode != 200) return null;
    final m = RegExp(r'"text"\s*:\s*"((?:[^"\\]|\\.)*)"').firstMatch(res.body);
    return m?.group(1)?.replaceAll(r'\"', '"').trim() ?? '';
  }

  static Uint8List _wav(Uint8List pcm) {
    final h = ByteData(44);
    void str(int o, String s) => s.codeUnits.asMap().forEach((i, c) => h.setUint8(o + i, c));
    str(0, 'RIFF');
    h.setUint32(4, 36 + pcm.length, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, 1, Endian.little);
    h.setUint32(24, 16000, Endian.little);
    h.setUint32(28, 32000, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    return Uint8List.fromList([...h.buffer.asUint8List(), ...pcm]);
  }
}

/// Transcriptor local: Whisper en el contenedor Docker de la demo (ver tts-server/).
class WhisperTranscriber {
  static Future<bool> probe() async {
    try {
      final r = await http.get(Uri.parse('${Env.sttUrl}/docs')).timeout(const Duration(seconds: 3));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> transcribe(Uint8List pcm) async {
    final uri = Uri.parse('${Env.sttUrl}/asr').replace(queryParameters: {
      'task': 'transcribe',
      'language': 'es',
      'output': 'json',
      'vad_filter': 'true',
      // Vocabulario de la clase: ayuda a que "clave primaria" no salga como "clave prima ría"
      'initial_prompt': 'Clase de bases de datos con el profesor Jaime Farfán: SQL, clave primaria, clave foránea, tabla, nube.',
    });
    final req = http.MultipartRequest('POST', uri)
      ..files.add(http.MultipartFile.fromBytes('audio_file', ScribeTranscriber._wav(pcm), filename: 'pregunta.wav'));
    try {
      final res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 30)));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      return (body['text'] as String? ?? '').trim();
    } catch (_) {
      return null;
    }
  }
}

/// Reconocimiento de voz del sistema (Apple / Google): funciona sin claves y filtra ruido por sí mismo.
class DeviceTranscriber {
  final _stt = SpeechToText();
  bool _ok = false;
  String? _locale;

  Future<bool> init() async {
    if (_ok) return true;
    _ok = await _stt.initialize(onError: (_) {}, onStatus: (_) {});
    if (_ok) {
      final locales = await _stt.locales();
      for (final pref in ['es_PE', 'es-PE', 'es_419', 'es_US', 'es-US', 'es_MX', 'es-MX', 'es_ES', 'es-ES']) {
        if (locales.any((l) => l.localeId == pref)) {
          _locale = pref;
          break;
        }
      }
      _locale ??= locales.where((l) => l.localeId.startsWith('es')).map((l) => l.localeId).firstOrNull;
    }
    return _ok;
  }

  /// Escucha un turno completo. `onPartial` muestra lo que va entendiendo.
  Future<String> listen({required void Function(String) onPartial, Duration pause = const Duration(milliseconds: 1600)}) async {
    if (!await init()) return '';
    final done = Completer<String>();
    var last = '';
    await _stt.listen(
      listenOptions: SpeechListenOptions(
        localeId: _locale,
        pauseFor: pause,
        listenFor: const Duration(seconds: 40),
        partialResults: true,
        listenMode: ListenMode.dictation,
        cancelOnError: true,
        autoPunctuation: true,
      ),
      onResult: (SpeechRecognitionResult r) {
        last = r.recognizedWords;
        onPartial(last);
        if (r.finalResult && !done.isCompleted) done.complete(last);
      },
    );
    Timer(const Duration(seconds: 42), () => done.isCompleted ? null : done.complete(last));
    _stt.statusListener = (s) {
      if ((s == 'done' || s == 'notListening') && !done.isCompleted) {
        Future.delayed(const Duration(milliseconds: 300), () => done.isCompleted ? null : done.complete(last));
      }
    };
    return done.future;
  }

  Future<void> cancel() => _stt.cancel();
}

/// Fachada: cómo escucha el profesor en esta plataforma.
class Ears {
  final mic = MicMonitor();
  final device = DeviceTranscriber();
  bool scribe = false;
  bool whisper = false;

  bool get canTranscribe => scribe || whisper;

  /// Transcribe un fragmento suelto (verificación de eco).
  Future<String?> transcribe(Uint8List pcm) => scribe ? ScribeTranscriber.transcribe(pcm) : WhisperTranscriber.transcribe(pcm);

  /// Quién transcribe, para mostrarlo en la interfaz.
  String get label => scribe ? 'ElevenLabs Scribe' : whisper ? 'Whisper (Docker)' : 'Reconocimiento del dispositivo';

  bool get supportsDeviceStt => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  Future<void> init() async {
    scribe = await ScribeTranscriber.probe();
    if (!scribe) whisper = await WhisperTranscriber.probe();
  }

  /// Escucha una pregunta completa del estudiante.
  /// Con Scribe o Whisper: el micrófono filtrado + VAD capturan el turno y el servicio lo transcribe.
  /// Si no hay ninguno: se libera el micrófono y se usa el reconocedor del sistema.
  Future<String> hear({required void Function(String) onPartial}) async {
    if (scribe || whisper) {
      if (!await mic.start()) return '';
      mic.vad
        ..echoMode = false
        ..marginDb = 10
        ..openFrames = 10
        ..closeFrames = 45;
      final started = mic.vad.speaking
          ? Future.value(EarEvent.speechStart)
          : mic.events.firstWhere((e) => e == EarEvent.speechStart).timeout(const Duration(seconds: 12), onTimeout: () => EarEvent.speechEnd);
      if (await started != EarEvent.speechStart) return '';
      onPartial('…');
      // Streaming: mientras el estudiante habla, se transcribe lo acumulado y se muestra en vivo
      var busy = false;
      var ended = false;
      final live = whisper
          ? Timer.periodic(const Duration(milliseconds: 2000), (_) async {
              final pcm = mic.partialCapture;
              if (busy || ended || pcm == null || pcm.length < 16000) return;
              busy = true;
              final t = await WhisperTranscriber.transcribe(pcm);
              busy = false;
              if (!ended && t != null && t.isNotEmpty) onPartial(t);
            })
          : null;
      await mic.events.firstWhere((e) => e == EarEvent.speechEnd).timeout(const Duration(seconds: 40), onTimeout: () => EarEvent.speechEnd);
      ended = true;
      live?.cancel();
      final pcm = mic.lastUtterance;
      // Menos de ~0,4 s es un golpe o un carraspeo, no una pregunta
      if (pcm == null || pcm.length < 12800) return '';
      onPartial('Transcribiendo…');
      final text = (scribe ? await ScribeTranscriber.transcribe(pcm) : await WhisperTranscriber.transcribe(pcm)) ?? '';
      onPartial(text);
      return text;
    }
    // Sin servicio de transcripción: el reconocedor del sistema necesita el micrófono un momento
    await mic.stop();
    if (!supportsDeviceStt) return '';
    final text = await device.listen(onPartial: onPartial);
    await mic.start();
    return text;
  }

  Future<void> cancel() async {
    await device.cancel();
  }

  Future<void> dispose() async {
    await mic.dispose();
    await device.cancel();
  }
}
