import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/catalog.dart';
import '../models/lesson.dart';
import '../services/asset_server.dart';
import '../services/lesson_director.dart';
import '../ui/glass.dart';
import '../ui/tokens.dart';

/// El aula holográfica: la escena three.js (proyección + holograma) y, encima, solo lo necesario
/// para hablar con el profesor. La interfaz no compite con la proyección.
class ClassroomScreen extends StatefulWidget {
  const ClassroomScreen({super.key, required this.professor, required this.lesson});
  final AiProfessor professor;
  final LessonRef lesson;

  @override
  State<ClassroomScreen> createState() => _ClassroomScreenState();
}

class _ClassroomScreenState extends State<ClassroomScreen> {
  InAppWebViewController? _web;
  Uri? _url;
  LessonDirector? _director;
  bool _sceneReady = false;
  bool _started = false;
  String? _fatal;
  final _pending = <Map<String, dynamic>>[];
  final _question = TextEditingController();
  bool _typing = false;

  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    if (_mobile) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    _boot();
  }

  Future<void> _boot() async {
    try {
      final server = await AssetServer.start();
      final lesson = await Lesson.load(widget.lesson.asset);
      final d = LessonDirector(lesson: lesson, send: _send);
      d.notice.addListener(() => _toast(d.notice.value));
      setState(() {
        _url = server.url('assets/classroom/index.html');
        _director = d;
      });
      await d.init();
      if (mounted) setState(() {});
    } catch (e) {
      setState(() => _fatal = 'No se pudo preparar el aula: $e');
    }
  }

  void _send(Map<String, dynamic> cmd) {
    if (!_sceneReady || _web == null) {
      _pending.add(cmd);
      return;
    }
    _web!.evaluateJavascript(source: 'window.classroom && window.classroom.cmd(${jsonEncode(cmd)});');
  }

  void _onSceneEvent(Map<String, dynamic> e) {
    switch (e['type']) {
      case 'ready':
        setState(() => _sceneReady = true);
        final queued = List.of(_pending);
        _pending.clear();
        queued.forEach(_send);
      case 'error':
        debugPrint('[aula] ${e['message']}');
    }
  }

  void _toast(String? msg) {
    if (msg == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: T.cuerpo(14, color: Colors.white)),
      backgroundColor: T.tinta,
      behavior: SnackBarBehavior.floating,
      width: 520,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ));
  }

  @override
  void dispose() {
    _director?.dispose();
    _question.dispose();
    if (_mobile) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _director;
    return Scaffold(
      // El teclado no debe encoger la escena 3D: solo sube la barra de pregunta.
      resizeToAvoidBottomInset: false,
      backgroundColor: T.fondo,
      body: Stack(children: [
        if (_url != null)
          Positioned.fill(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(_url.toString())),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                mediaPlaybackRequiresUserGesture: false,
                allowsInlineMediaPlayback: true,
                supportZoom: false,
                disableContextMenu: true,
                disableHorizontalScroll: true,
                disableVerticalScroll: true,
                transparentBackground: false,
                useHybridComposition: true,
                isInspectable: kDebugMode,
              ),
              onWebViewCreated: (c) {
                _web = c;
                c.addJavaScriptHandler(
                  handlerName: 'thomy',
                  callback: (args) {
                    if (args.isNotEmpty) _onSceneEvent(jsonDecode(args.first as String) as Map<String, dynamic>);
                  },
                );
              },
              onConsoleMessage: (_, m) => debugPrint('[aula:js] ${m.message}'),
              onReceivedError: (_, req, err) => debugPrint('[aula] ${req.url}: ${err.description}'),
            ),
          ),
        if (_fatal != null) Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(_fatal!, style: T.cuerpo(15, color: T.texto2)))),
        if (d != null) Positioned.fill(child: SafeArea(child: _Hud(director: d, onAskTyped: () {
          setState(() => _typing = true);
          if (_started) d.hold();
        }))),
        if (d != null && !_started) _StartGate(director: d, ready: _sceneReady, onStart: () {
          setState(() => _started = true);
          d.start();
        }),
        if (_typing && d != null)
          _TypeQuestion(
            controller: _question,
            onClose: () {
              setState(() => _typing = false);
              if (_started && d.state.value == ClassState.listening) d.resume();
            },
            onSend: (t) {
              setState(() => _typing = false);
              _question.clear();
              d.ask(t);
            },
          ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ capa de controles

class _Hud extends StatelessWidget {
  const _Hud({required this.director, required this.onAskTyped});
  final LessonDirector director;
  final VoidCallback onAskTyped;

  @override
  Widget build(BuildContext context) {
    final d = director;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(children: [
        Row(children: [
          _RoundGlass(icon: PhosphorIconsBold.arrowLeft, tooltip: 'Salir del aula', onTap: () => Navigator.of(context).maybePop()),
          const SizedBox(width: 10),
          Flexible(
            child: ValueListenableBuilder(
              valueListenable: d.slide,
              builder: (_, i, _) => Glass(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                radius: 99,
                child: Text('${d.lesson.title} · ${i + 1} de ${d.lesson.slides.length}',
                    style: T.cuerpo(13, weight: FontWeight.w600), overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
          const Spacer(),
          ValueListenableBuilder(valueListenable: d.state, builder: (_, s, _) => _StatusChip(state: s)),
        ]),
        const Spacer(),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: _Captions(director: d)),
          const SizedBox(width: 12),
          _Controls(director: d, onAskTyped: onAskTyped),
        ]),
      ]),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.state});
  final ClassState state;

  @override
  Widget build(BuildContext context) {
    final (label, color, live) = switch (state) {
      ClassState.talking => ('Explicando', T.acento, true),
      ClassState.listening => ('Te escucha', T.ok, true),
      ClassState.thinking => ('Pensando', T.alerta, true),
      ClassState.paused => ('En pausa', T.texto3, false),
      ClassState.finished => ('Clase terminada', T.texto3, false),
      ClassState.error => ('Sin conexión', T.alerta, false),
      _ => ('Listo', T.texto3, false),
    };
    return Glass(
      padding: const EdgeInsets.fromLTRB(6, 4, 14, 4),
      radius: 99,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        PulseDot(color: color, active: live, size: 7),
        Text(label, style: T.cuerpo(13, weight: FontWeight.w600)),
      ]),
    );
  }
}

class _Captions extends StatelessWidget {
  const _Captions({required this.director});
  final LessonDirector director;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([director.caption, director.heard, director.state, director.pressing]),
        builder: (context, _) {
          final listening = director.state.value == ClassState.listening || director.state.value == ClassState.thinking;
          final text = listening ? director.heard.value : director.caption.value;
          final show = text.isNotEmpty || director.state.value == ClassState.listening;
          return AnimatedOpacity(
            opacity: show ? 1 : 0,
            duration: const Duration(milliseconds: 220),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Glass(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  tint: 0.82,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(listening ? 'Tú' : 'Jaime Farfán', style: T.cuerpo(12, weight: FontWeight.w600, color: listening ? T.ok : T.acento)),
                    const SizedBox(height: 2),
                    Text(
                      text.isEmpty ? (director.pressing.value ? 'Te escucho…' : 'Mantén presionado el micrófono para responder') : text,
                      style: T.cuerpo(15.5, weight: FontWeight.w500, height: 1.35, color: text.isEmpty ? T.texto3 : T.texto),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}

class _Controls extends StatelessWidget {
  const _Controls({required this.director, required this.onAskTyped});
  final LessonDirector director;
  final VoidCallback onAskTyped;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([director.state, director.micLevel, director.pressing]),
        builder: (context, _) {
          final s = director.state.value;
          final paused = s == ClassState.paused;
          return Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
            _MicMeter(level: director.micLevel.value),
            const SizedBox(width: 8),
            _RoundGlass(icon: PhosphorIconsBold.keyboard, tooltip: 'Escribir una pregunta', onTap: onAskTyped),
            const SizedBox(width: 8),
            _RoundGlass(
              icon: paused ? PhosphorIconsFill.play : PhosphorIconsFill.pause,
              tooltip: paused ? 'Continuar' : 'Pausar',
              onTap: paused ? director.resume : director.pause,
            ),
            const SizedBox(width: 12),
            _TalkButton(pressing: director.pressing.value, level: director.micLevel.value, onDown: director.pressTalk, onUp: director.releaseTalk),
          ]);
        },
      );
}

/// Tres barras muestran en vivo lo que oye el micrófono.
class _MicMeter extends StatelessWidget {
  const _MicMeter({required this.level});
  final double level;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Nivel del micrófono',
        child: Glass(
          padding: const EdgeInsets.fromLTRB(11, 11, 13, 11),
          radius: 99,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(PhosphorIconsFill.microphone, size: 18, color: T.acento),
            const SizedBox(width: 7),
            for (final k in const [0.15, 0.4, 0.7])
              AnimatedContainer(
                duration: const Duration(milliseconds: 90),
                width: 3,
                height: 5 + 12 * (level > k ? ((level - k) / (1 - k)).clamp(0.3, 1.0) : 0.0),
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(color: level > k ? T.acento : T.linea, borderRadius: BorderRadius.circular(2)),
              ),
          ]),
        ),
      );
}

/// Mantener presionado para hablar: el profesor se calla y te escucha; al soltar, responde.
class _TalkButton extends StatelessWidget {
  const _TalkButton({required this.pressing, required this.level, required this.onDown, required this.onUp});
  final bool pressing;
  final double level;
  final VoidCallback onDown;
  final VoidCallback onUp;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Mantén presionado para hablar',
        // Listener (no GestureDetector): reacciona al tocar, sin esperar a distinguir un toque de un arrastre
        child: Listener(
          onPointerDown: (_) {
            HapticFeedback.mediumImpact();
            onDown();
          },
          onPointerUp: (_) => onUp(),
          onPointerCancel: (_) => onUp(),
          child: AnimatedScale(
            scale: pressing ? 1.12 : 1,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: pressing ? T.acento : T.tinta,
                boxShadow: [
                  BoxShadow(
                    color: T.acento.withValues(alpha: pressing ? 0.35 + level * 0.4 : 0.3),
                    blurRadius: pressing ? 18 + level * 26 : 20,
                    spreadRadius: pressing ? level * 8 : -4,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(PhosphorIconsFill.microphone, color: Colors.white, size: 27),
            ),
          ),
        ),
      );
}

class _RoundGlass extends StatelessWidget {
  const _RoundGlass({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: GestureDetector(
          onTap: onTap,
          child: Glass(
            padding: const EdgeInsets.all(11),
            radius: 99,
            child: Icon(icon, size: 20, color: T.texto),
          ),
        ),
      );
}

class _StartGate extends StatelessWidget {
  const _StartGate({required this.director, required this.ready, required this.onStart});
  final LessonDirector director;
  final bool ready;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: ColoredBox(
          color: T.fondo.withValues(alpha: 0.55),
          child: Center(
            child: Glass(
              edge: true,
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: ValueListenableBuilder(
                  valueListenable: director.state,
                  builder: (_, s, _) {
                    final canStart = ready && s == ClassState.ready;
                    return Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(director.lesson.title, style: T.titulo(22, weight: FontWeight.w700), textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      Text(
                        'Para preguntar, mantén presionado el botón del micrófono mientras hablas y suéltalo al terminar. También puedes escribir tu pregunta.',
                        style: T.cuerpo(14, color: T.texto2),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      ValueListenableBuilder(
                        valueListenable: director.voiceLabel,
                        builder: (_, v, _) => Text(v.isEmpty ? 'Conectando la voz…' : 'Voz: $v', style: T.cuerpo(12.5, color: T.texto3)),
                      ),
                      const SizedBox(height: 18),
                      Pill(
                        label: canStart ? 'Comenzar clase' : 'Preparando el aula…',
                        icon: PhosphorIconsBold.play,
                        large: true,
                        busy: !canStart,
                        onPressed: canStart ? onStart : null,
                      ),
                    ]);
                  },
                ),
              ),
            ),
          ),
        ),
      );
}

class _TypeQuestion extends StatelessWidget {
  const _TypeQuestion({required this.controller, required this.onClose, required this.onSend});
  final TextEditingController controller;
  final VoidCallback onClose;
  final ValueChanged<String> onSend;

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: GestureDetector(
          onTap: onClose,
          child: ColoredBox(
            color: Colors.black.withValues(alpha: 0.12),
            child: SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(14, 14, 14, 14 + MediaQuery.viewInsetsOf(context).bottom),
                  child: GestureDetector(
                    onTap: () {},
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Glass(
                        tint: 0.9,
                        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                        radius: 99,
                        child: Row(children: [
                          Expanded(
                            child: TextField(
                              controller: controller,
                              autofocus: true,
                              textInputAction: TextInputAction.send,
                              onSubmitted: onSend,
                              style: T.cuerpo(15),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: 'Escribe tu pregunta para el profesor',
                                hintStyle: T.cuerpo(15, color: T.texto3),
                              ),
                            ),
                          ),
                          Pill(label: 'Preguntar', icon: PhosphorIconsBold.paperPlaneRight, onPressed: () => onSend(controller.text)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
