import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import '../config/env.dart';

/// Tiempos de cada carácter (ms desde que empieza el audio) para mover la boca.
class MouthTimeline {
  MouthTimeline(this.chars, this.starts, this.durs);
  final List<String> chars;
  final List<int> starts;
  final List<int> durs;

  Map<String, dynamic> toJson() => {'chars': chars, 'starts': starts, 'durs': durs};

  /// Reparte cada palabra entre sus letras (Kokoro entrega tiempos por palabra).
  factory MouthTimeline.fromWords(List<({String word, double start, double end})> words) {
    final chars = <String>[], starts = <int>[], durs = <int>[];
    for (final w in words) {
      final letters = w.word.split('');
      final step = ((w.end - w.start) * 1000) / (letters.isEmpty ? 1 : letters.length);
      for (var i = 0; i < letters.length; i++) {
        chars.add(letters[i]);
        starts.add((w.start * 1000 + i * step).round());
        durs.add(step.round());
      }
    }
    return MouthTimeline(chars, starts, durs);
  }
}

class Utterance {
  Utterance(this.text, {this.audio, this.timeline});
  final String text;
  final Uint8List? audio;
  final MouthTimeline? timeline;
}

class VoiceUnavailable implements Exception {
  VoiceUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Una voz sintetiza frases (por adelantado, para encadenarlas sin pausas) y las reproduce.
abstract class Voice {
  String get label;

  /// Sintetiza sin reproducir. Se llama apenas el LLM termina una frase.
  Future<Utterance> prepare(String text);

  /// Reproduce y completa al terminar. `onStart` recibe el timeline justo cuando empieza a sonar;
  /// `onWord` se usa en voces que solo avisan palabra a palabra (voz del dispositivo).
  Future<void> play(Utterance u, {required void Function(MouthTimeline?) onStart, void Function(String word, int durMs)? onWord});

  Future<void> stop();
  Future<void> dispose();
}

/// Reproduce audio en memoria con just_audio.
mixin _BytesPlayer {
  final player = AudioPlayer();
  Completer<void>? _playing;

  Future<void> playBytes(Uint8List bytes, String mime, void Function() onStart) async {
    await player.stop();
    await player.setAudioSource(_MemorySource(bytes, mime));
    final done = _playing = Completer<void>();
    late final StreamSubscription sub;
    sub = player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed && !done.isCompleted) done.complete();
    });
    onStart();
    unawaited(player.play());
    await done.future;
    await sub.cancel();
  }

  Future<void> stopBytes() async {
    final p = _playing;
    if (p != null && !p.isCompleted) p.complete();
    await player.stop();
  }
}

// ignore: experimental_member_use
class _MemorySource extends StreamAudioSource {
  _MemorySource(this.bytes, this.mime);
  final Uint8List bytes;
  final String mime;

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    start ??= 0;
    end ??= bytes.length;
    // ignore: experimental_member_use
    return StreamAudioResponse(
      sourceLength: bytes.length,
      contentLength: end - start,
      offset: start,
      stream: Stream.value(bytes.sublist(start, end)),
      contentType: mime,
    );
  }
}

/// Voz local de la demo: Kokoro TTS en un contenedor Docker (ver tts-server/).
class KokoroVoice extends Voice with _BytesPlayer {
  KokoroVoice({String? baseUrl, String? voice})
      : baseUrl = baseUrl ?? Env.kokoroUrl,
        voice = voice ?? Env.kokoroVoice;
  final String baseUrl;
  final String voice;
  final _client = http.Client();

  @override
  String get label => 'Kokoro · $voice (Docker)';

  static Future<bool> isReachable([String? url]) async {
    try {
      final r = await http.get(Uri.parse('${url ?? Env.kokoroUrl}/health')).timeout(const Duration(seconds: 3));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Utterance> prepare(String text) async {
    final http.Response r;
    try {
      r = await _client
          .post(
            Uri.parse('$baseUrl/dev/captioned_speech'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'model': 'kokoro',
              'input': text,
              'voice': voice,
              'response_format': 'mp3',
              'stream': false,
              'speed': 1.04,
              'lang_code': 'e',
            }),
          )
          .timeout(const Duration(seconds: 45));
    } catch (e) {
      throw VoiceUnavailable('No se pudo conectar al servidor de voz en $baseUrl. ¿Está corriendo el contenedor Docker?');
    }
    if (r.statusCode != 200) throw VoiceUnavailable('Servidor de voz respondió ${r.statusCode}');
    final body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final words = (body['timestamps'] as List? ?? const [])
        .map((w) => (word: w['word'] as String, start: (w['start_time'] as num).toDouble(), end: (w['end_time'] as num).toDouble()))
        .toList();
    return Utterance(text, audio: base64Decode(body['audio'] as String), timeline: MouthTimeline.fromWords(words));
  }

  @override
  Future<void> play(Utterance u, {required void Function(MouthTimeline?) onStart, void Function(String, int)? onWord}) =>
      playBytes(u.audio!, 'audio/mpeg', () => onStart(u.timeline));

  @override
  Future<void> stop() => stopBytes();

  @override
  Future<void> dispose() async {
    _client.close();
    await player.dispose();
  }
}

/// Voz ligera de la demo: Piper en un contenedor Docker (ver tts-server/piper). Sintetiza una frase
/// en ~0,5 s en CPU. No entrega tiempos por palabra: se reparten según la duración del audio.
class PiperVoice extends Voice with _BytesPlayer {
  PiperVoice({String? baseUrl}) : baseUrl = baseUrl ?? Env.piperUrl;
  final String baseUrl;
  final _client = http.Client();

  @override
  String get label => 'Piper · es_MX-ald (Docker)';

  static Future<bool> isReachable([String? url]) async {
    try {
      final r = await http.get(Uri.parse('${url ?? Env.piperUrl}/voices')).timeout(const Duration(seconds: 3));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Utterance> prepare(String text) async {
    final http.Response r;
    try {
      r = await _client
          .post(
            Uri.parse('$baseUrl/'),
            headers: {'Content-Type': 'application/json'},
            // length_scale < 1 habla un poco más rápido; noise_w da algo de variación natural
            body: jsonEncode({'text': text, 'length_scale': 0.95, 'noise_w_scale': 0.7}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw VoiceUnavailable('No se pudo conectar al servidor de voz en $baseUrl. ¿Está corriendo el contenedor Docker?');
    }
    if (r.statusCode != 200) throw VoiceUnavailable('Servidor de voz respondió ${r.statusCode}');
    final wav = r.bodyBytes;
    return Utterance(text, audio: wav, timeline: MouthTimeline.fromWords(_estimateWords(text, _wavSeconds(wav))));
  }

  /// Duración de un WAV PCM a partir de su cabecera.
  static double _wavSeconds(Uint8List wav) {
    final h = ByteData.sublistView(wav);
    if (wav.length < 44) return 0;
    final byteRate = h.getUint32(28, Endian.little);
    return byteRate == 0 ? 0 : (wav.length - 44) / byteRate;
  }

  /// Reparte la duración entre las palabras según su largo (las pausas de puntuación pesan más).
  static List<({String word, double start, double end})> _estimateWords(String text, double seconds) {
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty || seconds <= 0) return const [];
    const lead = 0.08, tail = 0.15; // silencio al inicio y al final del audio
    double weight(String w) => w.length + 1.0 + (RegExp(r'[,;:]$').hasMatch(w) ? 3 : RegExp(r'[.!?…]$').hasMatch(w) ? 5 : 0);
    final total = words.fold<double>(0, (a, w) => a + weight(w));
    final span = (seconds - lead - tail).clamp(0.1, seconds);
    var t = lead;
    return [
      for (final w in words)
        () {
          final d = span * weight(w) / total;
          final speak = d * (w.length + 1) / weight(w); // la pausa posterior no mueve la boca
          final item = (word: w, start: t, end: t + speak);
          t += d;
          return item;
        }(),
    ];
  }

  @override
  Future<void> play(Utterance u, {required void Function(MouthTimeline?) onStart, void Function(String, int)? onWord}) =>
      playBytes(u.audio!, 'audio/wav', () => onStart(u.timeline));

  @override
  Future<void> stop() => stopBytes();

  @override
  Future<void> dispose() async {
    _client.close();
    await player.dispose();
  }
}

/// Voz de ElevenLabs (para la voz clonada del profesor). Usa el endpoint con marcas de tiempo
/// por carácter, que da el lip-sync más preciso.
class ElevenLabsVoice extends Voice with _BytesPlayer {
  ElevenLabsVoice({required this.voiceId, this.model = 'eleven_multilingual_v2'});
  final String voiceId;
  final String model;
  final _client = http.Client();
  String? _previous;

  @override
  String get label => 'ElevenLabs';

  @override
  Future<Utterance> prepare(String text) async {
    final r = await _client
        .post(
          Uri.parse('https://api.elevenlabs.io/v1/text-to-speech/$voiceId/with-timestamps?output_format=mp3_44100_128'),
          headers: {'xi-api-key': Env.elevenLabsKey, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'text': text,
            'model_id': model,
            'language_code': 'es',
            if (_previous != null) 'previous_text': _previous,
            'voice_settings': {'stability': 0.38, 'similarity_boost': 0.8, 'style': 0.35, 'use_speaker_boost': true},
          }),
        )
        .timeout(const Duration(seconds: 25));
    if (r.statusCode == 401) throw VoiceUnavailable('La clave de ElevenLabs no tiene permiso de Text to Speech');
    if (r.statusCode != 200) throw VoiceUnavailable('ElevenLabs respondió ${r.statusCode}');
    _previous = text;
    final body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final a = body['alignment'] as Map<String, dynamic>?;
    MouthTimeline? tl;
    if (a != null) {
      final s = (a['character_start_times_seconds'] as List).map((e) => ((e as num) * 1000).round()).toList();
      final e = (a['character_end_times_seconds'] as List).map((e) => ((e as num) * 1000).round()).toList();
      tl = MouthTimeline((a['characters'] as List).cast<String>(), s, [for (var i = 0; i < s.length; i++) e[i] - s[i]]);
    }
    return Utterance(text, audio: base64Decode(body['audio_base64'] as String), timeline: tl);
  }

  @override
  Future<void> play(Utterance u, {required void Function(MouthTimeline?) onStart, void Function(String, int)? onWord}) =>
      playBytes(u.audio!, 'audio/mpeg', () => onStart(u.timeline));

  @override
  Future<void> stop() => stopBytes();

  @override
  Future<void> dispose() async {
    _client.close();
    await player.dispose();
  }
}

/// Respaldo sin red: el TTS del sistema. Avisa palabra a palabra para mover la boca.
class DeviceVoice extends Voice {
  final _tts = FlutterTts();
  bool _ready = false;
  Completer<void>? _done;

  @override
  String get label => 'Voz del dispositivo';

  Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    await _tts.awaitSpeakCompletion(true);
    await _tts.setSpeechRate(0.5);
    await _tts.setPitch(0.95);
    final voices = (await _tts.getVoices as List?)?.cast<Map>() ?? const [];
    // Preferir una voz masculina latinoamericana si existe
    final es = voices.where((v) => '${v['locale']}'.toLowerCase().startsWith('es')).toList();
    Map? pick;
    for (final pref in ['es-mx', 'es-us', 'es-pe', 'es-419', 'es-es']) {
      pick ??= es.cast<Map?>().firstWhere(
            (v) => '${v!['locale']}'.toLowerCase().replaceAll('_', '-') == pref && RegExp('male|jorge|juan|diego|carlos|pablo', caseSensitive: false).hasMatch('${v['name']}'),
            orElse: () => null,
          );
    }
    pick ??= es.isNotEmpty ? es.first : null;
    if (pick != null) {
      await _tts.setVoice({'name': '${pick['name']}', 'locale': '${pick['locale']}'});
    } else {
      await _tts.setLanguage('es-ES');
    }
  }

  @override
  Future<Utterance> prepare(String text) async => Utterance(text);

  @override
  Future<void> play(Utterance u, {required void Function(MouthTimeline?) onStart, void Function(String, int)? onWord}) async {
    await _init();
    _done = Completer<void>();
    _tts.setProgressHandler((text, start, end, word) => onWord?.call(word, (word.length * 70).clamp(120, 600)));
    _tts.setCompletionHandler(() => _done?.isCompleted == false ? _done!.complete() : null);
    _tts.setCancelHandler(() => _done?.isCompleted == false ? _done!.complete() : null);
    onStart(null);
    await _tts.speak(u.text);
    if (!_done!.isCompleted) _done!.complete();
  }

  @override
  Future<void> stop() async {
    await _tts.stop();
    if (_done?.isCompleted == false) _done!.complete();
  }

  @override
  Future<void> dispose() => _tts.stop();
}

/// Elige la voz según la configuración y lo que esté disponible.
Future<Voice> pickVoice() async {
  if (Env.voiceEngine == 'elevenlabs' && Env.hasElevenLabs && Env.elevenLabsVoiceId.isNotEmpty) {
    return ElevenLabsVoice(voiceId: Env.elevenLabsVoiceId);
  }
  if (Env.voiceEngine == 'kokoro' && await KokoroVoice.isReachable()) return KokoroVoice();
  if (Env.voiceEngine != 'device' && await PiperVoice.isReachable()) return PiperVoice();
  if (Env.voiceEngine != 'device' && await KokoroVoice.isReachable()) return KokoroVoice();
  return DeviceVoice();
}
