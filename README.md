# THOMY

Plataforma para estudiantes tipo Canvas (Android, iOS, macOS y Windows) con un módulo **Profesor IA**: el estudiante elige a un profesor holográfico que explica la clase frente a la proyección, camina, señala, hace zoom y cambia de diapositiva con gestos. Para preguntarle algo se mantiene presionado el botón del micrófono, o se escribe; el profesor decide si retoma, explica de nuevo o avanza.

Demo: **Jaime Farfán** (bases de datos, arquitectura y nube), clase "Del modelo relacional a la nube".

## Cómo funciona

La app necesita tres piezas, y las dos primeras corren en tu PC dentro de Docker:

| Pieza | Qué hace | Dónde corre |
|---|---|---|
| `thomy-piper` (puerto 5050) | La voz del profesor (Piper, voz masculina `es_MX-ald`) | Docker |
| `thomy-stt` (puerto 9000) | El oído: transcribe lo que dice el estudiante (Whisper `small`) | Docker |
| DeepSeek | El "cerebro": decide qué dice y qué gestos hace | API en internet (necesita clave) |

La app se conecta a los contenedores por `127.0.0.1` cuando corre como app de escritorio, o por `10.0.2.2` desde el emulador de Android.

---

## Instalación en macOS

Probado en macOS 15/26 con Apple Silicon.

### 1. Herramientas

1. **Homebrew** (si no lo tienes). Abre la app **Terminal** y pega:
   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```
2. **Git y Flutter**:
   ```bash
   brew install git
   brew install --cask flutter
   flutter --version          # debe ser 3.41 o superior
   ```
3. **Xcode** (para la app de escritorio de macOS): instálalo desde la App Store, ábrelo una vez para aceptar la licencia y luego:
   ```bash
   sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -runFirstLaunch
   brew install cocoapods
   ```
4. **Docker Desktop**: descárgalo de https://www.docker.com/products/docker-desktop/, instálalo y ábrelo. En **Settings → Resources** dale al menos **6 GB de memoria**.
5. **Android Studio** (solo si vas a usar el emulador de Android): descárgalo de https://developer.android.com/studio. En el primer arranque deja que instale el **Android SDK**. Luego, en **Settings → Languages & Frameworks → Android SDK → SDK Tools**, marca **Android SDK Command-line Tools** y acepta las licencias:
   ```bash
   flutter doctor --android-licenses
   ```
6. Comprueba que todo esté bien. Las líneas de Android, Xcode y macOS deben salir con ✓:
   ```bash
   flutter doctor
   ```

### 2. Descargar el proyecto

```bash
cd ~/Documents
git clone https://github.com/Jair-Roman-Mauricio/thomi-movil.git
cd thomi-movil
flutter pub get
```

### 3. Claves

```bash
cp env.example.json env.json
open -e env.json
```

Completa `DEEPSEEK_API_KEY` con tu clave de https://platform.deepseek.com (sección *API keys*). Las demás pueden quedar como están. Guarda y cierra.

### 4. Levantar la voz y el oído (Docker)

Con Docker Desktop abierto:

```bash
docker compose -f tts-server/docker-compose.yml up -d --build
```

La primera vez tarda varios minutos: construye la imagen de Piper y Whisper descarga su modelo (unos 500 MB). Para comprobar que están listos:

```bash
curl http://127.0.0.1:5050/voices                                  # voz: responde un JSON
curl -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9000/docs   # oído: responde 200
```

Si el oído responde `000`, espera un minuto: todavía está descargando el modelo. Puedes seguirlo con `docker logs -f thomy-stt`.

### 5a. Ejecutar como app de macOS

```bash
flutter run -d macos --dart-define-from-file=env.json
```

La primera vez, macOS pide permiso para usar el micrófono: acéptalo. Si lo rechazaste, actívalo en **Ajustes del Sistema → Privacidad y seguridad → Micrófono → thomy**.

Para generar la app instalable (queda en `build/macos/Build/Products/Release/thomy.app`):

```bash
flutter build macos --release --dart-define-from-file=env.json
```

### 5b. Ejecutar en el emulador de Android

1. Crea un emulador: en Android Studio, **More Actions → Virtual Device Manager → Create Device**. Elige un **Pixel**, una imagen **API 35 o superior** (arm64), y en *Advanced settings* dale **3 GB de RAM**.
2. Dale permiso de micrófono a la Terminal: **Ajustes del Sistema → Privacidad y seguridad → Micrófono → Terminal** (o Android Studio, si lanzas el emulador desde ahí). Sin este permiso el emulador recibe solo silencio.
3. Arranca el emulador con el audio del micrófono de la Mac activado:
   ```bash
   ~/Library/Android/sdk/emulator/emulator -list-avds                       # ve el nombre de tu emulador
   ~/Library/Android/sdk/emulator/emulator -avd <nombre> -allow-host-audio &
   ```
4. Con el emulador ya encendido, en otra pestaña de la Terminal:
   ```bash
   flutter devices                                     # debe aparecer emulator-5554
   flutter run -d emulator-5554 --dart-define-from-file=env.json
   ```
5. Al abrir la app, acepta el permiso de micrófono.

---

## Instalación en Windows

Para Windows 10 (21H2 o superior) y Windows 11, de 64 bits. Los comandos son para **PowerShell**.

> La versión de escritorio para Windows compila desde el mismo código, pero no se ha probado en una máquina Windows real. La ruta más probada en Windows es el emulador de Android (paso 5b).

### 1. Herramientas

1. **Git**: descárgalo de https://git-scm.com/download/win e instálalo con las opciones por defecto.
2. **Flutter**:
   1. Descarga el SDK (zip) de https://docs.flutter.dev/get-started/install/windows/desktop.
   2. Descomprímelo en `C:\src\flutter`. Evita `C:\Program Files`, porque necesita permisos de escritura.
   3. Agrégalo al PATH: busca *"Editar las variables de entorno de tu cuenta"* → **Path → Editar → Nuevo** → `C:\src\flutter\bin` → Aceptar.
   4. Cierra y vuelve a abrir PowerShell y comprueba la versión. Debe ser 3.41 o superior:
      ```powershell
      flutter --version
      ```
3. **Visual Studio 2022 Community** (para la app de escritorio de Windows): descárgalo de https://visualstudio.microsoft.com/es/downloads/. En el instalador marca la carga de trabajo **"Desarrollo para el escritorio con C++"**. Visual Studio Code no sirve para esto.
4. **Docker Desktop**: descárgalo de https://www.docker.com/products/docker-desktop/. Durante la instalación deja marcado **"Use WSL 2"**; si te lo pide, reinicia la PC. Ábrelo y, en **Settings → Resources**, dale al menos **6 GB de memoria**.
5. **Android Studio** (solo para el emulador): descárgalo de https://developer.android.com/studio. En el primer arranque deja que instale el **Android SDK**. Luego, en **Settings → Languages & Frameworks → Android SDK → SDK Tools**, marca **Android SDK Command-line Tools** y acepta las licencias:
   ```powershell
   flutter doctor --android-licenses
   ```
6. Activa el **Modo de desarrollador**, que Flutter necesita para los plugins: **Configuración → Privacidad y seguridad → Para programadores → Modo de desarrollador**.
7. Comprueba que todo esté bien. Las líneas de Windows, Visual Studio y Android deben salir con ✓:
   ```powershell
   flutter doctor
   ```

### 2. Descargar el proyecto

```powershell
cd $HOME\Documents
git clone https://github.com/Jair-Roman-Mauricio/thomi-movil.git
cd thomi-movil
flutter pub get
```

### 3. Claves

```powershell
Copy-Item env.example.json env.json
notepad env.json
```

Completa `DEEPSEEK_API_KEY` con tu clave de https://platform.deepseek.com (sección *API keys*). Guarda y cierra el Bloc de notas.

### 4. Levantar la voz y el oído (Docker)

Con Docker Desktop abierto (el ícono de la ballena debe estar quieto, no animado):

```powershell
docker compose -f tts-server/docker-compose.yml up -d --build
```

La primera vez tarda varios minutos: construye la imagen de Piper y Whisper descarga su modelo (unos 500 MB). Para comprobar que están listos:

```powershell
curl.exe http://127.0.0.1:5050/voices                                   # voz: responde un JSON
curl.exe -o NUL -w "%{http_code}\n" http://127.0.0.1:9000/docs          # oído: responde 200
```

Si el oído responde `000`, espera un minuto mientras descarga el modelo. Puedes seguirlo con `docker logs -f thomy-stt`.

### 5a. Ejecutar como app de Windows

```powershell
flutter run -d windows --dart-define-from-file=env.json
```

- **Micrófono:** ve a **Configuración → Privacidad y seguridad → Micrófono** y activa *"Acceso al micrófono"* y *"Permitir que las aplicaciones de escritorio accedan al micrófono"*.
- **Escena 3D:** usa **Microsoft Edge WebView2**, que ya viene en Windows 10/11. Si la escena queda en blanco, instálalo desde https://developer.microsoft.com/microsoft-edge/webview2/.
- **Firewall:** si Windows pregunta, permite el acceso a redes privadas.

Para generar la app instalable (queda en `build\windows\x64\runner\Release\`; copia la carpeta completa, no solo el `.exe`):

```powershell
flutter build windows --release --dart-define-from-file=env.json
```

### 5b. Ejecutar en el emulador de Android

1. Activa la virtualización: en **Activar o desactivar las características de Windows** marca **Plataforma del hipervisor de Windows** y reinicia. Si la PC no la soporta, actívala en la BIOS (Intel VT-x o AMD-V).
2. Crea un emulador: en Android Studio, **More Actions → Virtual Device Manager → Create Device**. Elige un **Pixel**, una imagen **API 35 o superior (x86_64)**, y en *Advanced settings* dale **3 GB de RAM**.
3. Arranca el emulador con el micrófono de la PC activado:
   ```powershell
   & "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -list-avds
   & "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -avd <nombre> -allow-host-audio
   ```
   Además, en **Configuración → Privacidad y seguridad → Micrófono**, deja activadas las aplicaciones de escritorio.
4. Con el emulador encendido, en otra ventana de PowerShell dentro de la carpeta `thomi-movil`:
   ```powershell
   flutter devices                                     # debe aparecer emulator-5554
   flutter run -d emulator-5554 --dart-define-from-file=env.json
   ```
5. Al abrir la app, acepta el permiso de micrófono.

---

## Uso

1. En el **Tablero**, toca **Entrar al aula**, o ve a **Profesor IA → Jaime Farfán → Comenzar clase**.
2. En la pantalla de inicio verás la voz y el oído conectados, por ejemplo `Voz: Piper · es_MX-ald (Docker) · oído: Whisper (Docker)`. Pulsa **Comenzar**.
3. El profesor explica cada diapositiva: camina, señala elementos, hace zoom y avanza solo.
4. **Para preguntar:** mantén presionado el botón del micrófono (abajo a la derecha) mientras hablas y suéltalo al terminar.
   - Al presionarlo, el profesor se calla al instante y lo que dices aparece transcrito en vivo.
   - Al soltarlo, responde. Si es una pregunta, empieza con "Buena pregunta, …, la responderé.".
5. **Cuando el profesor pregunta algo**, el subtítulo dice "Mantén presionado el micrófono para responder". Si no respondes en 20 segundos, continúa.
6. También puedes **escribir** la pregunta (botón del teclado) o **pausar** la clase.

Usa audífonos si puedes, sobre todo en el emulador, que no cancela el eco.

## Teléfono Android físico

1. El teléfono y la PC deben estar en la misma red Wi-Fi.
2. Averigua la IP de tu PC: en macOS, `ipconfig getifaddr en0`; en Windows, `ipconfig` (busca "Dirección IPv4").
3. En `env.json`, pon esa IP:
   ```json
   "PIPER_URL": "http://192.168.1.50:5050",
   "STT_URL": "http://192.168.1.50:9000"
   ```
4. Activa la *Depuración USB* en el teléfono, conéctalo por cable y ejecuta `flutter run --dart-define-from-file=env.json`.
5. Si no conecta, permite los puertos 5050 y 9000 en el firewall de la PC.

## Configuración (`env.json`)

| Variable | Uso |
|---|---|
| `DEEPSEEK_API_KEY` | Cerebro del profesor (obligatoria) |
| `VOICE_ENGINE` | `piper` (por defecto), `kokoro`, `elevenlabs` o `device` |
| `PIPER_URL` / `STT_URL` | Opcional: otro host para la voz o el oído |
| `KOKORO_URL` / `KOKORO_VOICE` | Opcional: voz Kokoro, más natural pero unas 15 veces más lenta en CPU. Se levanta con `docker compose -f tts-server/docker-compose.yml --profile kokoro up -d` |
| `ELEVENLABS_API_KEY` / `ELEVENLABS_VOICE_ID` | Opcional: voz clonada y transcripción (Scribe). La clave necesita los permisos Text to Speech, Speech to Text y Voices Read |

`env.json` está en `.gitignore`: nunca lo subas. Las claves que se compilan dentro de la app se pueden extraer del binario, así que para producción deben pasar por un backend propio.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| "El servidor de voz no responde; sigo con subtítulos" | Docker no está corriendo o `thomy-piper` está detenido. Ejecuta `docker compose -f tts-server/docker-compose.yml up -d`. |
| El profesor no dice nada y aparece un error de cerebro | Falta `DEEPSEEK_API_KEY` en `env.json`, la clave no tiene saldo, o ejecutaste sin `--dart-define-from-file=env.json`. |
| En el emulador, el micrófono no capta nada | Falta el permiso de micrófono de la app que lanzó el emulador (Terminal o Android Studio en macOS; aplicaciones de escritorio en Windows), o no se usó `-allow-host-audio`. Reinicia el emulador después de dar el permiso. |
| Después de un rato el emulador deja de oír | Falla del audio del emulador (en el registro aparece `inserting … us of silence`). La app reabre la grabación sola; si sigue sin captar, reinicia el emulador. En un teléfono real no ocurre. |
| La PC va muy lenta | Whisper usa hasta 3 núcleos al transcribir. Cierra otros programas pesados y dale al emulador 3 núcleos y 3 GB. |
| `docker compose` dice que el puerto 5050 o 9000 está en uso | Otro programa usa ese puerto. Cambia el número de la izquierda en `tts-server/docker-compose.yml` (por ejemplo `5051:5000`) y pon la URL nueva en `PIPER_URL` o `STT_URL`. |
| La escena 3D queda en blanco en Windows | Instala Microsoft Edge WebView2 Runtime. |

## La escena en el navegador (sin la app)

```bash
python3 -m http.server 8765 -d assets
# abre http://127.0.0.1:8765/classroom/index.html?demo=1
```

## Estructura

```
lib/
  screens/        tablero, curso, profesor IA, aula holográfica
  services/       brain (DeepSeek), voice (Piper/Kokoro/ElevenLabs/dispositivo), ears (micrófono + Whisper),
                  script_parser (frases y gestos), lesson_director (orquesta la clase), asset_server
  ui/             tokens y vidrio líquido (blanco + azul)
assets/
  classroom/      escena three.js: holograma, proyección, IK de brazos, lip-sync
  lessons/        diapositivas de la clase en JSON
  icon/           ícono de la app (fuente en tools/icon.html)
tools/blender/    rig automático del modelo (59 huesos, dedos, mandíbula, 13 animaciones)
tts-server/       docker compose de la voz (Piper) y el oído (Whisper)
```

### Volver a riguear el modelo

```bash
blender -b -P tools/blender/rig_professor.py -- modelo.glb assets/classroom/models/jaime_farfan.glb
```
