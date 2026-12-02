import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// Luz ambiente detrás del vidrio: dos manchas azules muy difusas que derivan despacio.
class AmbientBackdrop extends StatefulWidget {
  const AmbientBackdrop({super.key, required this.child, this.intensity = 1});
  final Widget child;
  final double intensity;

  @override
  State<AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<AmbientBackdrop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 26))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    return ColoredBox(
      color: T.fondo,
      child: Stack(children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final t = reduce ? 0.0 : Curves.easeInOut.transform(_c.value);
                return LayoutBuilder(builder: (context, box) {
                  final w = box.maxWidth, h = box.maxHeight;
                  return ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 80, sigmaY: 80, tileMode: TileMode.decal),
                    child: Stack(children: [
                      Positioned(
                        left: w * 0.28 + t * 90,
                        top: -h * 0.22 + t * 40,
                        child: _blob(w * 0.7, h * 0.42, 0.20 * widget.intensity),
                      ),
                      Positioned(
                        left: -w * 0.2 - t * 60,
                        bottom: -h * 0.3 + t * 30,
                        child: _blob(w * 0.5, w * 0.5, 0.10 * widget.intensity),
                      ),
                    ]),
                  );
                });
              },
            ),
          ),
        ),
        widget.child,
      ]),
    );
  }

  Widget _blob(double w, double h, double opacity) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          shape: BoxShape.rectangle,
          borderRadius: BorderRadius.all(Radius.elliptical(w / 2, h / 2)),
          color: T.acento.withValues(alpha: opacity),
        ),
      );
}

/// Panel de vidrio esmerilado claro. `edge` dibuja el filo de luz azul en el borde superior,
/// la firma de la familia Aula; se usa con moderación (un panel protagonista por vista).
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = T.radioPanel,
    this.edge = false,
    this.blur = 22,
    this.tint = 0.72,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool edge;
  final double blur;
  final double tint;

  @override
  Widget build(BuildContext context) {
    final br = BorderRadius.circular(radius);
    return Stack(clipBehavior: Clip.none, children: [
      DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: br,
          boxShadow: const [BoxShadow(color: Color(0x1A14285A), blurRadius: 40, offset: Offset(0, 16), spreadRadius: -12)],
        ),
        child: ClipRRect(
          borderRadius: br,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: br,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white.withValues(alpha: math.min(1, tint + 0.14)), Colors.white.withValues(alpha: tint)],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.9)),
              ),
              child: DecoratedBox(
                // borde interior oscuro muy tenue para separar del fondo blanco
                decoration: BoxDecoration(borderRadius: br, border: Border.all(color: T.linea)),
                child: Padding(padding: padding, child: child),
              ),
            ),
          ),
        ),
      ),
      if (edge)
        Positioned(
          left: 0,
          right: 0,
          top: -1,
          child: FractionallySizedBox(widthFactor: 0.72, child: const LightEdge()),
        ),
    ]);
  }
}

/// La barra de luz: degradado del acento con resplandor hacia arriba.
class LightEdge extends StatelessWidget {
  const LightEdge({super.key, this.height = 2});
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          gradient: const LinearGradient(colors: [Color(0x001F6BFF), T.acento, Color(0x001F6BFF)]),
          boxShadow: [BoxShadow(color: T.acento.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, -3))],
        ),
      );
}

enum PillKind { primary, ghost }

/// Botón píldora. El primario es tinta oscura con el azul asomando por los lados,
/// como luz atrapada en el cristal (inverso del primario claro de Aula sobre negro).
class Pill extends StatefulWidget {
  const Pill({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.kind = PillKind.primary,
    this.busy = false,
    this.large = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final PillKind kind;
  final bool busy;
  final bool large;

  @override
  State<Pill> createState() => _PillState();
}

class _PillState extends State<Pill> {
  bool _down = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.busy;
    final primary = widget.kind == PillKind.primary;
    final fg = primary ? Colors.white : T.texto;
    final h = widget.large ? 52.0 : 40.0;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onPressed?.call())},
        child: GestureDetector(
          onTapDown: enabled ? (_) => setState(() => _down = true) : null,
          onTapCancel: () => setState(() => _down = false),
          onTapUp: enabled
              ? (_) {
                  setState(() => _down = false);
                  HapticFeedback.selectionClick();
                  widget.onPressed?.call();
                }
              : null,
          child: AnimatedScale(
            scale: _down ? 0.97 : 1,
            duration: const Duration(milliseconds: 140),
            curve: T.salida,
            child: AnimatedOpacity(
              opacity: enabled || widget.busy ? 1 : 0.42,
              duration: const Duration(milliseconds: 160),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: h,
                padding: EdgeInsets.symmetric(horizontal: widget.large ? 26 : 18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: primary ? T.tinta : Colors.white.withValues(alpha: _hover ? 0.95 : 0.7),
                  gradient: primary
                      ? LinearGradient(colors: [
                          Color.lerp(T.tinta, T.acento, _hover ? 0.55 : 0.42)!,
                          T.tinta,
                          T.tinta,
                          Color.lerp(T.tinta, T.acento, _hover ? 0.55 : 0.42)!,
                        ], stops: const [0, 0.22, 0.78, 1])
                      : null,
                  border: Border.all(color: primary ? Colors.white.withValues(alpha: 0.12) : T.lineaFuerte),
                  boxShadow: primary
                      ? [BoxShadow(color: T.acento.withValues(alpha: _hover ? 0.42 : 0.3), blurRadius: 24, offset: const Offset(0, 8), spreadRadius: -8)]
                      : const [BoxShadow(color: Color(0x0F14285A), blurRadius: 12, offset: Offset(0, 4), spreadRadius: -4)],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.busy)
                    SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                  else if (widget.icon != null)
                    Icon(widget.icon, size: widget.large ? 20 : 17, color: fg),
                  if (widget.busy || widget.icon != null) const SizedBox(width: 9),
                  Text(widget.label, style: T.cuerpo(widget.large ? 16 : 14, weight: FontWeight.w600, color: fg, height: 1)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Marca de THOMY: la "T" cromada con su línea de luz azul, del mismo linaje que el icono de Aula.
class ThomyMark extends StatelessWidget {
  const ThomyMark({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.28),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white, Color(0xFFE6EAF2)]),
          border: Border.all(color: T.lineaFuerte),
          boxShadow: const [BoxShadow(color: Color(0x2214285A), blurRadius: 14, offset: Offset(0, 6), spreadRadius: -6)],
        ),
        child: Stack(alignment: Alignment.center, children: [
          ShaderMask(
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF9AA3B5), Color(0xFF3B4252), Color(0xFFB9C0CE)],
            ).createShader(r),
            child: Text('T', style: T.titulo(size * 0.66, weight: FontWeight.w800, color: Colors.white).copyWith(height: 1)),
          ),
          Positioned(
            left: size * 0.16,
            right: size * 0.16,
            top: size * 0.53,
            child: Container(
              height: math.max(1.5, size * 0.05),
              decoration: BoxDecoration(
                color: T.acento,
                borderRadius: BorderRadius.circular(4),
                boxShadow: [BoxShadow(color: T.acento.withValues(alpha: 0.8), blurRadius: size * 0.2)],
              ),
            ),
          ),
        ]),
      );
}

/// Punto de estado que late (escuchando / explicando).
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, required this.color, this.active = true, this.size = 8});
  final Color color;
  final bool active;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = widget.active ? _c.value : 0.0;
          return SizedBox(
            width: widget.size * 2.4,
            height: widget.size * 2.4,
            child: Stack(alignment: Alignment.center, children: [
              Container(
                width: widget.size * (1 + t * 1.4),
                height: widget.size * (1 + t * 1.4),
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.35 * (1 - t))),
              ),
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color, boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.6), blurRadius: 8)]),
              ),
            ]),
          );
        },
      );
}
