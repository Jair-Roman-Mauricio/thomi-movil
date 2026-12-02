import 'package:flutter_test/flutter_test.dart';
import 'package:thomy/services/lesson_director.dart';

void main() {
  const said = 'La clave primaria identifica cada fila de la tabla. Observa que no puede repetirse ni quedar vacía.';

  test('el eco de su propia voz no lo interrumpe', () {
    expect(LessonDirector.isStudent('identifica cada fila de la tabla', said), isFalse);
    // Whisper oye el eco con errores: palabras cortadas o mal escritas siguen contando como eco
    expect(LessonDirector.isStudent('observa que no puede repetirse ni quedar vacia', said), isFalse);
    expect(LessonDirector.isStudent('la clave primaria identifica', said), isFalse);
  });

  test('la voz del estudiante sí lo interrumpe', () {
    expect(LessonDirector.isStudent('profe una pregunta, ¿y si uso el correo como clave?', said), isTrue);
    expect(LessonDirector.isStudent('disculpe profesor no entendí lo de las foráneas', said), isTrue);
  });

  test('el estudiante hablando encima del eco también cuenta', () {
    expect(LessonDirector.isStudent('cada fila profe espere tengo una duda sobre índices', said), isTrue);
  });
}
