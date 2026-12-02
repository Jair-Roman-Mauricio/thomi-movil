import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/catalog.dart';
import '../ui/glass.dart';
import '../ui/tokens.dart';
import 'home.dart';
import 'professor_screen.dart';

class CourseScreen extends StatefulWidget {
  const CourseScreen({super.key, required this.course});
  final Course course;

  @override
  State<CourseScreen> createState() => _CourseScreenState();
}

class _CourseScreenState extends State<CourseScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    final w = MediaQuery.sizeOf(context).width;
    final pad = w < 600 ? 16.0 : 32.0;
    return Scaffold(
      body: AmbientBackdrop(
        intensity: 0.6,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Container(
              padding: EdgeInsets.fromLTRB(pad, MediaQuery.paddingOf(context).top + 12, pad, 26),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color.lerp(c.color, Colors.white, 0.1)!, c.color, Color.lerp(c.color, Colors.black, 0.18)!],
                ),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  tooltip: 'Volver',
                  style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.18)),
                  icon: const Icon(PhosphorIconsBold.arrowLeft, color: Colors.white, size: 20),
                ),
                const SizedBox(height: 18),
                Text(c.code, style: T.dato(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.9))),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Text(c.name, style: T.titulo(w < 600 ? 27 : 36, weight: FontWeight.w700, color: Colors.white)),
                ),
                const SizedBox(height: 8),
                Text('${c.teacher} · ${c.term}', style: T.cuerpo(15, color: Colors.white.withValues(alpha: 0.88))),
              ]),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 20, pad, 8),
            sliver: SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _Segmented(labels: const ['Módulos', 'Anuncios', 'Calificaciones'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 40),
            sliver: SliverToBoxAdapter(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: switch (_tab) {
                  0 => c.modules.isEmpty ? const _Empty('Tu profesor aún no publica módulos.') : Column(children: [for (final m in c.modules) _ModuleBlock(module: m, color: c.color)]),
                  1 => const _Empty('No hay anuncios en este curso.'),
                  _ => const _Empty('Las calificaciones se publican al cierre de cada unidad.'),
                },
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: T.texto.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < labels.length; i++)
            GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: T.salida,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: i == index ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: i == index ? const [BoxShadow(color: Color(0x1A14285A), blurRadius: 8, offset: Offset(0, 2))] : null,
                ),
                child: Text(labels[i], style: T.cuerpo(13.5, weight: i == index ? FontWeight.w600 : FontWeight.w500, color: i == index ? T.texto : T.texto2)),
              ),
            ),
        ]),
      );
}

class _ModuleBlock extends StatelessWidget {
  const _ModuleBlock({required this.module, required this.color});
  final Module module;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Glass(
          padding: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
              child: Text(module.title, style: T.titulo(17, weight: FontWeight.w700)),
            ),
            for (final it in module.items) _ItemRow(item: it),
            const SizedBox(height: 6),
          ]),
        ),
      );
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});
  final ModuleItem item;

  @override
  Widget build(BuildContext context) {
    final holo = item.kind == ItemKind.hologram;
    final open = holo ? () => Navigator.of(context).push(fadeRoute(const ProfessorPage(professor: jaimeFarfan))) : null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: open,
        child: Container(
          margin: holo ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4) : EdgeInsets.zero,
          padding: EdgeInsets.symmetric(horizontal: holo ? 12 : 18, vertical: 12),
          decoration: holo
              ? BoxDecoration(color: T.acentoSuave, borderRadius: BorderRadius.circular(T.radio), border: Border.all(color: T.acento.withValues(alpha: 0.25)))
              : const BoxDecoration(border: Border(top: BorderSide(color: T.linea))),
          child: Row(children: [
            Icon(item.icon, size: 21, color: holo ? T.acento : T.texto2),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, style: T.cuerpo(14.5, weight: holo ? FontWeight.w600 : FontWeight.w500)),
                if (item.meta.isNotEmpty) Text(item.meta, style: T.cuerpo(12.5, color: holo ? T.acento : T.texto3)),
              ]),
            ),
            if (holo)
              Pill(label: 'Entrar', icon: PhosphorIconsBold.play, onPressed: open)
            else if (item.done)
              const Icon(PhosphorIconsFill.checkCircle, size: 20, color: T.ok),
          ]),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Center(child: Text(text, style: T.cuerpo(15, color: T.texto2), textAlign: TextAlign.center)),
      );
}
