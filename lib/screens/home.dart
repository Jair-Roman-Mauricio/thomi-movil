import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:record/record.dart';

import '../data/catalog.dart';
import '../ui/glass.dart';
import '../ui/tokens.dart';
import 'course_screen.dart';
import 'professor_screen.dart';

/// Contenedor principal: barra lateral en pantallas anchas, navegación inferior en el teléfono.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _Dest {
  const _Dest(this.label, this.icon, this.iconOn);
  final String label;
  final IconData icon;
  final IconData iconOn;
}

const _dests = [
  _Dest('Tablero', PhosphorIconsRegular.squaresFour, PhosphorIconsFill.squaresFour),
  _Dest('Cursos', PhosphorIconsRegular.books, PhosphorIconsFill.books),
  _Dest('Profesor IA', PhosphorIconsRegular.personSimpleTaiChi, PhosphorIconsFill.personSimpleTaiChi),
  _Dest('Bandeja', PhosphorIconsRegular.tray, PhosphorIconsFill.tray),
];

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    // El micrófono se pide apenas se abre la app: la clase holográfica es una conversación por voz
    WidgetsBinding.instance.addPostFrameCallback((_) => _askMicrophone());
  }

  Future<void> _askMicrophone() async {
    final rec = AudioRecorder();
    final granted = await rec.hasPermission(); // muestra el diálogo del sistema si aún no se decidió
    await rec.dispose();
    if (granted || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: T.tinta,
      duration: const Duration(seconds: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      content: Text(
        'Sin micrófono, el profesor no podrá escucharte. Actívalo en los ajustes del dispositivo para hablar en clase.',
        style: T.cuerpo(14, color: Colors.white),
      ),
    ));
  }

  void _go(int i) => setState(() => _tab = i);

  Widget _page() => switch (_tab) {
        0 => DashboardPage(onOpenProfessors: () => _go(2)),
        1 => const CoursesPage(),
        2 => const ProfessorPage(professor: jaimeFarfan, embedded: true),
        _ => const InboxPage(),
      };

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final page = AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: T.salida,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(position: Tween(begin: const Offset(0, 0.012), end: Offset.zero).animate(a), child: child),
      ),
      child: KeyedSubtree(key: ValueKey(_tab), child: _page()),
    );
    return Scaffold(
      backgroundColor: T.fondo,
      body: AmbientBackdrop(
        child: SafeArea(
          bottom: false,
          child: wide
              ? Row(children: [
                  Padding(padding: const EdgeInsets.fromLTRB(12, 12, 0, 12), child: _Sidebar(index: _tab, onSelect: _go)),
                  Expanded(child: page),
                ])
              : Column(children: [Expanded(child: page), _BottomNav(index: _tab, onSelect: _go)]),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 240,
        child: Glass(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const ThomyMark(size: 34),
              const SizedBox(width: 10),
              Text('THOMY', style: T.titulo(20, weight: FontWeight.w700)),
            ]),
            const SizedBox(height: 28),
            for (var i = 0; i < _dests.length; i++) _NavRow(dest: _dests[i], active: i == index, onTap: () => onSelect(i)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(T.radio), color: Colors.white.withValues(alpha: 0.6), border: Border.all(color: T.linea)),
              child: Row(children: [
                CircleAvatar(radius: 16, backgroundColor: T.acentoSuave, child: Text('J', style: T.cuerpo(14, weight: FontWeight.w600, color: T.acento))),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(studentName, style: T.cuerpo(14, weight: FontWeight.w600)),
                    Text('Ingeniería de Sistemas', style: T.cuerpo(12, color: T.texto3), overflow: TextOverflow.ellipsis),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      );
}

class _NavRow extends StatelessWidget {
  const _NavRow({required this.dest, required this.active, required this.onTap});
  final _Dest dest;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(T.radio),
            hoverColor: T.texto.withValues(alpha: 0.04),
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(T.radio),
                color: active ? Colors.white : Colors.transparent,
                border: Border.all(color: active ? T.linea : Colors.transparent),
                boxShadow: active ? const [BoxShadow(color: Color(0x1214285A), blurRadius: 12, offset: Offset(0, 4), spreadRadius: -4)] : null,
              ),
              child: Row(children: [
                Icon(active ? dest.iconOn : dest.icon, size: 19, color: active ? T.acento : T.texto2),
                const SizedBox(width: 12),
                Text(dest.label, style: T.cuerpo(14, weight: active ? FontWeight.w600 : FontWeight.w500, color: active ? T.texto : T.texto2)),
              ]),
            ),
          ),
        ),
      );
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, MediaQuery.paddingOf(context).bottom + 8),
        child: Glass(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          radius: 24,
          child: Row(children: [
            for (var i = 0; i < _dests.length; i++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: T.salida,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: i == index ? Colors.white : Colors.transparent),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(i == index ? _dests[i].iconOn : _dests[i].icon, size: 22, color: i == index ? T.acento : T.texto2),
                      const SizedBox(height: 3),
                      Text(_dests[i].label, style: T.cuerpo(11, weight: i == index ? FontWeight.w600 : FontWeight.w500, color: i == index ? T.texto : T.texto2)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- Tablero

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.onOpenProfessors});
  final VoidCallback onOpenProfessors;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final wide = w >= 1180;
    final pad = w < 600 ? 16.0 : 28.0;
    final cursos = _CourseGrid(columns: w >= 1500 ? 3 : (w >= 640 ? 2 : 1));
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(pad, pad, pad, 8),
        sliver: SliverList.list(children: [
          Text('Hola, $studentName', style: T.titulo(w < 600 ? 30 : 38, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('Ciclo 2026-II · tienes 4 pendientes esta semana', style: T.cuerpo(15, color: T.texto2)),
          const SizedBox(height: 24),
          _HologramInvite(onOpen: () => Navigator.of(context).push(_fade(const ProfessorPage(professor: jaimeFarfan)))),
          const SizedBox(height: 32),
        ]),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(pad, 0, pad, pad + 24),
        sliver: SliverToBoxAdapter(
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: cursos),
                  const SizedBox(width: 24),
                  const SizedBox(width: 340, child: _TodoPanel()),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [cursos, const SizedBox(height: 28), const _TodoPanel()]),
        ),
      ),
    ]);
  }
}

PageRoute<R> _fade<R>(Widget page) => PageRouteBuilder<R>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: T.salida),
        child: ScaleTransition(scale: Tween(begin: 0.985, end: 1.0).animate(CurvedAnimation(parent: a, curve: T.salida)), child: child),
      ),
    );

PageRoute<R> fadeRoute<R>(Widget page) => _fade<R>(page);

/// El único panel con filo de luz en el tablero: la invitación a la clase holográfica.
class _HologramInvite extends StatelessWidget {
  const _HologramInvite({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Glass(
      edge: true,
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: narrow ? 214 : 200,
        child: Stack(children: [
          Positioned(
            right: narrow ? -26 : 24,
            top: 14,
            bottom: -70,
            child: Opacity(
              opacity: narrow ? 0.55 : 1,
              child: ShaderMask(
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Colors.white, Color(0x00FFFFFF)],
                  stops: [0, 0.62, 0.9],
                ).createShader(r),
                blendMode: BlendMode.dstIn,
                child: Image.asset(jaimeFarfan.portrait, fit: BoxFit.contain),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(narrow ? 18 : 26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const PulseDot(color: T.acento, size: 7),
                const SizedBox(width: 4),
                Text('Clase holográfica disponible', style: T.cuerpo(13, weight: FontWeight.w600, color: T.acento)),
              ]),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: narrow ? 230 : 460),
                child: Text('Jaime Farfán te espera: del modelo relacional a la nube',
                    style: T.titulo(narrow ? 21 : 26, weight: FontWeight.w700), maxLines: 3),
              ),
              const Spacer(),
              Row(children: [
                Pill(label: 'Entrar al aula', icon: PhosphorIconsBold.arrowRight, onPressed: onOpen),
                if (!narrow) ...[
                  const SizedBox(width: 14),
                  Text('BD-302 · 25 min · 7 diapositivas', style: T.cuerpo(13, color: T.texto3)),
                ],
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _CourseGrid extends StatelessWidget {
  const _CourseGrid({required this.columns});
  final int columns;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Mis cursos', style: T.titulo(20, weight: FontWeight.w700)),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, box) {
          const gap = 16.0;
          final cw = (box.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(spacing: gap, runSpacing: gap, children: [for (final c in courses) SizedBox(width: cw, child: CourseCard(course: c))]);
        }),
      ]);
}

class CourseCard extends StatefulWidget {
  const CourseCard({super.key, required this.course});
  final Course course;

  @override
  State<CourseCard> createState() => _CourseCardState();
}

class _CourseCardState extends State<CourseCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(_fade(CourseScreen(course: c))),
        child: AnimatedSlide(
          offset: Offset(0, _hover ? -0.012 : 0),
          duration: const Duration(milliseconds: 220),
          curve: T.salida,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: const Color(0x1414285A), blurRadius: _hover ? 32 : 20, offset: Offset(0, _hover ? 14 : 8), spreadRadius: -10),
              ],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Banda de color del curso, como en Canvas, con un brillo de vidrio
              Container(
                height: 76,
                padding: const EdgeInsets.fromLTRB(16, 14, 14, 0),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color.lerp(c.color, Colors.white, 0.12)!, c.color, Color.lerp(c.color, Colors.black, 0.12)!],
                  ),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.code, style: T.dato(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.95))),
                  const Spacer(),
                  if (c.hasHologram)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: 0.35))),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(PhosphorIconsFill.personSimpleTaiChi, size: 13, color: Colors.white),
                        const SizedBox(width: 5),
                        Text('Profesor IA', style: T.cuerpo(11.5, weight: FontWeight.w600, color: Colors.white, height: 1)),
                      ]),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.name, style: T.titulo(17.5, weight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Text('${c.teacher} · ${c.term}', style: T.cuerpo(13, color: T.texto2)),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: c.progress, minHeight: 4, backgroundColor: T.linea, color: c.color),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('${(c.progress * 100).round()}%', style: T.dato(12, color: T.texto2)),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Icon(PhosphorIconsRegular.arrowBendDownRight, size: 15, color: T.texto3),
                    const SizedBox(width: 6),
                    Expanded(child: Text(c.next, style: T.cuerpo(13, color: T.texto2), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TodoPanel extends StatelessWidget {
  const _TodoPanel();

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Por hacer', style: T.titulo(20, weight: FontWeight.w700)),
        const SizedBox(height: 14),
        Glass(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            for (var i = 0; i < todos.length; i++) ...[
              if (i > 0) const Divider(height: 1, thickness: 1, color: T.linea, indent: 52),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                leading: Icon(PhosphorIconsRegular.notePencil, size: 20, color: todos[i].urgent ? T.alerta : T.texto2),
                title: Text(todos[i].title, style: T.cuerpo(14, weight: FontWeight.w500), maxLines: 2),
                subtitle: Text('${todos[i].course} · ${todos[i].due}', style: T.cuerpo(12.5, color: todos[i].urgent ? T.alerta : T.texto3)),
              ),
            ],
          ]),
        ),
      ]);
}

// ---------------------------------------------------------------- Cursos y bandeja

class CoursesPage extends StatelessWidget {
  const CoursesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final pad = w < 600 ? 16.0 : 28.0;
    return ListView(padding: EdgeInsets.all(pad), children: [
      Text('Cursos', style: T.titulo(w < 600 ? 30 : 38, weight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text('Ciclo 2026-II', style: T.cuerpo(15, color: T.texto2)),
      const SizedBox(height: 24),
      _CourseGrid(columns: w >= 1300 ? 3 : (w >= 640 ? 2 : 1)),
    ]);
  }
}

class InboxPage extends StatelessWidget {
  const InboxPage({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(PhosphorIconsRegular.tray, size: 40, color: T.texto3),
            const SizedBox(height: 14),
            Text('Sin mensajes nuevos', style: T.titulo(22, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Los avisos de tus profesores aparecerán aquí.', style: T.cuerpo(14, color: T.texto2), textAlign: TextAlign.center),
          ]),
        ),
      );
}
