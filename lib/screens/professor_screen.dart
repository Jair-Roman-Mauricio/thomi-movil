import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../config/env.dart';
import '../data/catalog.dart';
import '../ui/glass.dart';
import '../ui/tokens.dart';
import 'classroom_screen.dart';

/// Módulo "Profesor IA": el estudiante elige con quién seguir estudiando y qué clase tomar.
class ProfessorPage extends StatelessWidget {
  const ProfessorPage({super.key, required this.professor, this.embedded = false});
  final AiProfessor professor;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final wide = w >= 860;
    final pad = w < 600 ? 16.0 : 32.0;
    final body = ListView(padding: EdgeInsets.fromLTRB(pad, embedded ? pad : 8, pad, 40), children: [
      if (embedded) ...[
        Text('Profesor IA', style: T.titulo(w < 600 ? 30 : 38, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Elige a tu profesor para seguir estudiando', style: T.cuerpo(15, color: T.texto2)),
        const SizedBox(height: 24),
      ],
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 340, child: _Stage(professor: professor, height: 470)),
                const SizedBox(width: 28),
                Expanded(child: _Details(professor: professor)),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _Stage(professor: professor, height: 330),
                const SizedBox(height: 22),
                _Details(professor: professor),
              ]),
      ),
      const SizedBox(height: 28),
      Row(children: [
        Icon(PhosphorIconsRegular.usersThree, size: 18, color: T.texto3),
        const SizedBox(width: 8),
        Flexible(child: Text('Más profesores de tu facultad se sumarán pronto.', style: T.cuerpo(13.5, color: T.texto3))),
      ]),
    ]);
    if (embedded) return body;
    return Scaffold(
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: EdgeInsets.fromLTRB(pad - 8, 8, pad, 0),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.of(context).maybePop(), tooltip: 'Volver', icon: const Icon(PhosphorIconsBold.arrowLeft, size: 20)),
                const SizedBox(width: 4),
                Text('Profesor IA', style: T.cuerpo(15, weight: FontWeight.w600)),
              ]),
            ),
            Expanded(child: body),
          ]),
        ),
      ),
    );
  }
}

/// El "proyector": el retrato sobre una base de luz, como se verá en el aula.
class _Stage extends StatelessWidget {
  const _Stage({required this.professor, required this.height});
  final AiProfessor professor;
  final double height;

  @override
  Widget build(BuildContext context) => Glass(
        edge: true,
        padding: EdgeInsets.zero,
        child: SizedBox(
          height: height,
          child: Stack(alignment: Alignment.bottomCenter, children: [
            Positioned(bottom: 18, child: CustomPaint(size: Size(height * 0.52, height * 0.1), painter: _BasePainter())),
            Positioned(
              top: 20,
              bottom: 26,
              child: Image.asset(professor.portrait, fit: BoxFit.contain, semanticLabel: 'Holograma de ${professor.name}'),
            ),
          ]),
        ),
      );
}

class _BasePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final r = Offset.zero & s;
    canvas.drawOval(r, Paint()..shader = RadialGradient(colors: [T.acento.withValues(alpha: 0.22), T.acento.withValues(alpha: 0)]).createShader(r));
    canvas.drawOval(
      r.deflate(s.height * 0.12),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = T.acento
        ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 3),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Details extends StatelessWidget {
  const _Details({required this.professor});
  final AiProfessor professor;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final voice = switch (Env.voiceEngine) {
      'elevenlabs' => 'Voz clonada (ElevenLabs)',
      'device' => 'Voz del dispositivo',
      _ => 'Voz de demostración · la voz clonada llega pronto',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(professor.name, style: T.titulo(w < 600 ? 32 : 44, weight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(professor.areas, style: T.cuerpo(15.5, weight: FontWeight.w500, color: T.acento)),
      const SizedBox(height: 16),
      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Text(professor.bio, style: T.cuerpo(15.5, color: T.texto2, height: 1.55))),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final t in professor.traits)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(99), border: Border.all(color: T.linea)),
            child: Text(t, style: T.cuerpo(13, weight: FontWeight.w500)),
          ),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        Icon(PhosphorIconsRegular.waveform, size: 17, color: T.texto3),
        const SizedBox(width: 8),
        Flexible(child: Text(voice, style: T.cuerpo(13.5, color: T.texto3))),
      ]),
      const SizedBox(height: 28),
      Text('Clases disponibles', style: T.titulo(19, weight: FontWeight.w700)),
      const SizedBox(height: 12),
      for (final l in professor.lessons)
        Glass(
          padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 14,
            spacing: 16,
            children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(l.title, style: T.cuerpo(16, weight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text('${l.slides} diapositivas · ${l.duration} · puedes interrumpir y preguntar', style: T.cuerpo(13, color: T.texto3)),
              ]),
              Pill(
                label: 'Comenzar clase',
                icon: PhosphorIconsBold.play,
                large: true,
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ClassroomScreen(professor: professor, lesson: l))),
              ),
            ],
          ),
        ),
    ]);
  }
}
