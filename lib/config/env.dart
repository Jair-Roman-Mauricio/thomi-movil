import 'dart:io';

/// Configuración en tiempo de compilación: `flutter run --dart-define-from-file=env.json`.
abstract final class Env {
  static const deepseekKey = String.fromEnvironment('DEEPSEEK_API_KEY');
  static const elevenLabsKey = String.fromEnvironment('ELEVENLABS_API_KEY');
  static const elevenLabsVoiceId = String.fromEnvironment('ELEVENLABS_VOICE_ID');

  /// piper (contenedor Docker, ligero) | kokoro (Docker, más lento) | elevenlabs | device
  static const voiceEngine = String.fromEnvironment('VOICE_ENGINE', defaultValue: 'piper');
  static const kokoroVoice = String.fromEnvironment('KOKORO_VOICE', defaultValue: 'em_alex');
  static const _kokoroUrl = String.fromEnvironment('KOKORO_URL');

  /// El emulador de Android ve la máquina anfitriona (donde corre Docker) como 10.0.2.2.
  /// En un teléfono físico se define KOKORO_URL con la IP de la PC en la red local.
  static String get kokoroUrl {
    if (_kokoroUrl.isNotEmpty) return _kokoroUrl;
    return Platform.isAndroid ? 'http://10.0.2.2:8880' : 'http://127.0.0.1:8880';
  }

  /// Piper (contenedor Docker `thomy-piper`): la voz ligera del profesor.
  static const _piperUrl = String.fromEnvironment('PIPER_URL');
  static String get piperUrl {
    if (_piperUrl.isNotEmpty) return _piperUrl;
    return Platform.isAndroid ? 'http://10.0.2.2:5050' : 'http://127.0.0.1:5050';
  }

  /// Whisper (contenedor Docker `thomy-stt`): transcribe lo que dice el estudiante.
  static const _sttUrl = String.fromEnvironment('STT_URL');
  static String get sttUrl {
    if (_sttUrl.isNotEmpty) return _sttUrl;
    return Platform.isAndroid ? 'http://10.0.2.2:9000' : 'http://127.0.0.1:9000';
  }

  static bool get hasDeepseek => deepseekKey.isNotEmpty;
  static bool get hasElevenLabs => elevenLabsKey.isNotEmpty;
}
