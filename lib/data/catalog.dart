import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Contenido de demostración del tablero (en producción vendría del LMS).
class Course {
  const Course({
    required this.code,
    required this.name,
    required this.teacher,
    required this.term,
    required this.color,
    required this.progress,
    required this.next,
    this.modules = const [],
    this.hasHologram = false,
  });
  final String code;
  final String name;
  final String teacher;
  final String term;
  final Color color;
  final double progress;
  final String next;
  final List<Module> modules;
  final bool hasHologram;
}

class Module {
  const Module(this.title, this.items);
  final String title;
  final List<ModuleItem> items;
}

enum ItemKind { page, slides, assignment, quiz, hologram }

class ModuleItem {
  const ModuleItem(this.kind, this.title, {this.meta = '', this.done = false, this.lessonAsset});
  final ItemKind kind;
  final String title;
  final String meta;
  final bool done;
  final String? lessonAsset;

  IconData get icon => switch (kind) {
        ItemKind.page => PhosphorIconsRegular.article,
        ItemKind.slides => PhosphorIconsRegular.presentationChart,
        ItemKind.assignment => PhosphorIconsRegular.notePencil,
        ItemKind.quiz => PhosphorIconsRegular.listChecks,
        ItemKind.hologram => PhosphorIconsRegular.personSimpleTaiChi,
      };
}

class Todo {
  const Todo(this.title, this.course, this.due, {this.urgent = false});
  final String title;
  final String course;
  final String due;
  final bool urgent;
}

class AiProfessor {
  const AiProfessor({
    required this.id,
    required this.name,
    required this.areas,
    required this.bio,
    required this.traits,
    required this.portrait,
    required this.lessons,
  });
  final String id;
  final String name;
  final String areas;
  final String bio;
  final List<String> traits;
  final String portrait;
  final List<LessonRef> lessons;
}

class LessonRef {
  const LessonRef({required this.asset, required this.title, required this.duration, required this.slides});
  final String asset;
  final String title;
  final String duration;
  final int slides;
}

const studentName = 'Jair';

const jaimeFarfan = AiProfessor(
  id: 'jaime-farfan',
  name: 'Jaime Farfán',
  areas: 'Bases de datos · Arquitectura · Nube',
  bio: 'Especialista en diseño y administración de bases de datos relacionales y NoSQL, arquitectura de software '
      'y migración de sistemas a la nube: modelado, SQL, rendimiento, alta disponibilidad y réplicas.',
  traits: ['Modelado entidad-relación', 'SQL y optimización', 'PostgreSQL y MySQL', 'NoSQL', 'Arquitectura de software', 'AWS y Azure', 'Alta disponibilidad'],
  portrait: 'assets/images/jaime_portrait.png',
  lessons: [
    LessonRef(asset: 'assets/lessons/bd_nube.json', title: 'Del modelo relacional a la nube', duration: '25 min', slides: 7),
  ],
);

const aiProfessors = [jaimeFarfan];

const courses = [
  Course(
    code: 'BD-302',
    name: 'Bases de Datos y Arquitectura en la Nube',
    teacher: 'Jaime Farfán',
    term: '2026-II',
    color: Color(0xFF1F6BFF),
    progress: 0.42,
    next: 'Clase holográfica: del modelo relacional a la nube',
    hasHologram: true,
    modules: [
      Module('Módulo 1 · Fundamentos', [
        ModuleItem(ItemKind.page, '¿Por qué existen las bases de datos?', meta: 'Lectura · 8 min', done: true),
        ModuleItem(ItemKind.slides, 'Diapositivas: datos, información y conocimiento', meta: 'PPT · 14 diapositivas', done: true),
        ModuleItem(ItemKind.quiz, 'Cuestionario 1', meta: '10 preguntas · 17/20', done: true),
      ]),
      Module('Módulo 2 · Modelado relacional', [
        ModuleItem(ItemKind.page, 'Entidades, atributos y relaciones', meta: 'Lectura · 12 min', done: true),
        ModuleItem(ItemKind.assignment, 'Tarea: modelo ER de una clínica', meta: 'Entregada · 18/20', done: true),
      ]),
      Module('Módulo 3 · De la tabla a la nube', [
        ModuleItem(ItemKind.hologram, 'Clase con Jaime Farfán (holograma)', meta: 'Profesor IA · 25 min', lessonAsset: 'assets/lessons/bd_nube.json'),
        ModuleItem(ItemKind.slides, 'Diapositivas: del modelo relacional a la nube', meta: 'PPT · 7 diapositivas'),
        ModuleItem(ItemKind.assignment, 'Reto: modelo ER de una biblioteca universitaria', meta: 'Vence el viernes 4 · 23:59'),
      ]),
      Module('Módulo 4 · Alta disponibilidad', [
        ModuleItem(ItemKind.page, 'Réplicas, failover y backups', meta: 'Se habilita el lunes 7'),
      ]),
    ],
  ),
  Course(
    code: 'IS-210',
    name: 'Ingeniería de Software II',
    teacher: 'Lucía Paredes',
    term: '2026-II',
    color: Color(0xFF0F9F8F),
    progress: 0.58,
    next: 'Sprint review · jueves 3',
  ),
  Course(
    code: 'MA-205',
    name: 'Estadística Aplicada',
    teacher: 'Carlos Huamán',
    term: '2026-II',
    color: Color(0xFFB0532E),
    progress: 0.35,
    next: 'Práctica calificada 3',
  ),
  Course(
    code: 'RC-301',
    name: 'Redes y Comunicaciones',
    teacher: 'Ana Quispe',
    term: '2026-II',
    color: Color(0xFF6B4FD8),
    progress: 0.5,
    next: 'Laboratorio: subnetting',
  ),
];

const todos = [
  Todo('Reto: modelo ER de una biblioteca', 'BD-302', 'Vie 4 · 23:59', urgent: true),
  Todo('Sprint review: historia de usuario 12', 'IS-210', 'Jue 3 · 10:00'),
  Todo('Práctica calificada 3', 'MA-205', 'Lun 7 · 08:00'),
  Todo('Laboratorio de subnetting', 'RC-301', 'Mar 8 · 14:00'),
];
