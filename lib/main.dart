import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home.dart';
import 'ui/tokens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent));
  // Hablar y escuchar a la vez: altavoz (no auricular) y micrófono con procesamiento de voz.
  try {
    final session = await AudioSession.instance;
    await session.configure(AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
      avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.defaultToSpeaker |
          AVAudioSessionCategoryOptions.allowBluetooth |
          AVAudioSessionCategoryOptions.allowBluetoothA2dp,
      avAudioSessionMode: AVAudioSessionMode.defaultMode,
      androidAudioAttributes: const AndroidAudioAttributes(contentType: AndroidAudioContentType.speech, usage: AndroidAudioUsage.media),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
    ));
  } catch (_) {
    // Escritorio sin sesión de audio configurable
  }
  runApp(const ThomyApp());
}

class ThomyApp extends StatelessWidget {
  const ThomyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'THOMY',
        debugShowCheckedModeBanner: false,
        theme: T.tema(),
        home: const HomeShell(),
      );
}
