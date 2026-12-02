# THOMY

Plataforma para estudiantes tipo Canvas (Android, iOS, macOS y Windows) con un módulo **Profesor IA**: el estudiante elige a un profesor holográfico que explica la clase frente a la proyección, camina, señala, hace zoom y cambia de diapositiva con gestos. Se le puede interrumpir hablando, levantando la mano o escribiendo, y el profesor decide si retoma, explica de nuevo o avanza.

Demo: **Jaime Farfán** (bases de datos, arquitectura y nube), clase "Del modelo relacional a la nube".

## Requisitos

- Flutter 3.41+ (Dart 3.11)
- Docker (servidor de voz de la demo)
- Android SDK con un emulador, o Xcode para iOS/macOS

## 1. Servidor de voz (Docker)

```bash
docker compose -f tts-server/docker-compose.yml up -d
curl http://127.0.0.1:8880/health   # {"status":"healthy"}
```

Es Kokoro TTS en CPU, con voz masculina en español (`em_alex`) y marcas de tiempo por palabra para mover la boca. El emulador de Android llega al contenedor en `http://10.0.2.2:8880`; macOS e iOS Simulator en `http://127.0.0.1:8880`. Para un teléfono físico, pon la IP de tu PC en `KOKORO_URL`.

## 2. Claves

```bash
cp env.example.json env.json   # y completa las claves
```

| Variable | Uso |
|---|---|
| `DEEPSEEK_API_KEY` | Cerebro del profesor (streaming) |
| `VOICE_ENGINE` | `kokoro` (Docker), `elevenlabs` o `device` |
| `KOKORO_URL` / `KOKORO_VOICE` | Opcional: otro host o voz |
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

## Voz del estudiante y ruido

El micrófono se abre con supresión de ruido, cancelación de eco y control de ganancia del sistema (fuente `VOICE_COMMUNICATION` en Android). Encima corre un detector de voz con piso de ruido adaptativo: el ruido constante sube el piso y deja de contar como voz. Mientras el profesor habla, el umbral sube para que su propio eco no lo interrumpa. Si hay demasiado ruido, se puede desactivar "manos libres" y usar el botón de la mano o escribir.
