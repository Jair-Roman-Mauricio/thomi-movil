# THOMY

Plataforma para estudiantes tipo Canvas (Android, iOS, macOS y Windows) con un módulo **Profesor IA**: el estudiante elige a un profesor holográfico que explica la clase frente a la proyección, camina, señala, hace zoom y cambia de diapositiva con gestos. Se le puede interrumpir hablando, levantando la mano o escribiendo, y el profesor decide si retoma, explica de nuevo o avanza.

Demo: **Jaime Farfán** (bases de datos, arquitectura y nube), clase "Del modelo relacional a la nube".

## Requisitos

- Flutter 3.41+ (Dart 3.11)
- Docker (servidor de voz de la demo)
- Android SDK con un emulador, o Xcode para iOS/macOS

## 1. Servidores de voz y oído (Docker)

```bash
docker compose -f tts-server/docker-compose.yml up -d
curl http://127.0.0.1:5050/voices   # voz (Piper)
curl -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9000/docs   # oído (Whisper): 200
```

- `thomy-piper` (puerto 5050): la voz del profesor. Piper con la voz masculina `es_MX-ald`: ~0,5 s por frase y ~300 MB en CPU.
- `thomy-tts` (puerto 8880, opcional): Kokoro, más natural pero ~15 veces más lento en CPU. Se activa con `docker compose --profile kokoro up -d` y `"VOICE_ENGINE": "kokoro"`.
- `thomy-stt` (puerto 9000): Whisper `small`, transcribe lo que dice el estudiante. La primera vez descarga el modelo (~500 MB).

Piper no da tiempos por palabra: la boca se sincroniza repartiendo la duración del audio entre las palabras. El emulador de Android llega a los contenedores en `http://10.0.2.2:<puerto>`; macOS e iOS Simulator en `http://127.0.0.1:<puerto>`. Para un teléfono físico, pon la IP de tu PC en `PIPER_URL` y `STT_URL`.

### Micrófono en el emulador de Android

El emulador usa el micrófono de la Mac solo si se lo activas:

1. Inicia el emulador con `-allow-host-audio`, o en los controles extendidos (⋯) → **Microphone** activa *Virtual microphone uses host audio input*. Esa opción se apaga cada vez que se reinicia el emulador.
2. En macOS, **Ajustes → Privacidad y seguridad → Micrófono**, permite el acceso a la app desde la que lanzaste el emulador (Terminal o Android Studio).
3. Si después de un rato el micrófono deja de captar (en el registro aparece `inserting … us of silence`), la app reabre la grabación sola; si sigue sin captar, reinicia el emulador. Es una falla del audio del emulador, no ocurre en un teléfono real.

En el emulador no hay cancelación de eco: usa audífonos para que el micrófono no capte la voz del profesor por los parlantes.

## 2. Claves

```bash
cp env.example.json env.json   # y completa las claves
```

| Variable | Uso |
|---|---|
| `DEEPSEEK_API_KEY` | Cerebro del profesor (streaming) |
| `VOICE_ENGINE` | `piper` (Docker, por defecto), `kokoro` (Docker), `elevenlabs` o `device` |
| `PIPER_URL` | Opcional: otro host para Piper |
| `KOKORO_URL` / `KOKORO_VOICE` | Opcional: otro host o voz de Kokoro |
| `ELEVENLABS_API_KEY` / `ELEVENLABS_VOICE_ID` | Voz clonada y transcripción (Scribe). La clave necesita los permisos Text to Speech, Speech to Text y Voices Read |

`env.json` está en `.gitignore`. Las claves que se compilan en la app se pueden extraer del binario: para producción deben pasar por un backend propio.

## 3. Ejecutar

```bash
flutter run --dart-define-from-file=env.json            # dispositivo/emulador conectado
flutter run -d macos --dart-define-from-file=env.json   # escritorio
flutter build macos --release --dart-define-from-file=env.json
flutter build windows --release --dart-define-from-file=env.json   # en Windows
```

La escena del aula también se puede ver en el navegador (sin la app), con voz del contenedor:

```bash
python3 -m http.server 8765 -d assets
# abre http://127.0.0.1:8765/classroom/index.html?demo=1
```

## Estructura

```
lib/
  screens/        tablero, curso, profesor IA, aula holográfica
  services/       brain (DeepSeek), voice (Kokoro/ElevenLabs/dispositivo), ears (micrófono + VAD),
                  script_parser (frases y gestos), lesson_director (orquesta la clase), asset_server
  ui/             tokens y vidrio líquido (blanco + azul)
assets/
  classroom/      escena three.js: holograma, proyección, IK de brazos, lip-sync
  lessons/        diapositivas de la clase en JSON
tools/blender/    rig automático del modelo (59 huesos, dedos, mandíbula, 13 animaciones)
tts-server/       docker compose del servidor de voz
```

### Volver a riguear el modelo

```bash
blender -b -P tools/blender/rig_professor.py -- modelo.glb assets/classroom/models/jaime_farfan.glb
```

## Hablar con el profesor

Para preguntar, se mantiene presionado el botón del micrófono mientras se habla y se suelta al terminar. Al presionarlo, el profesor se calla al instante; lo dicho se transcribe en vivo y, al soltar, responde. Así su propia voz por los parlantes nunca se confunde con la del estudiante. Cuando el profesor hace una pregunta, espera unos 20 segundos a que el estudiante presione el botón; si no, continúa.

El micrófono se abre con supresión de ruido, cancelación de eco y control de ganancia del sistema (fuente `VOICE_COMMUNICATION` en Android). Si el sistema deja de entregar audio (solo ceros, pasa en el emulador), la app reabre la grabación sola.
