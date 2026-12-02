import 'package:flutter_test/flutter_test.dart';
import 'package:thomy/services/script_parser.dart';

void main() {
  test('separa frases y acciones aunque lleguen partidas', () {
    final p = ScriptParser();
    final out = [
      ...p.feed('¡Hola, Jair! [GES'),
      ...p.feed('TO:saludar] Hoy vemos bases de datos. Fíjate aquí [SEÑALAR:pk] en la clave'),
      ...p.feed(' primaria. ¿Ya? [SIGUIENTE]'),
      ...p.close(),
    ].map((b) => b.toString()).toList();
    expect(out, [
      'Say(¡Hola, Jair!)',
      'Act(GESTO:saludar)',
      'Say(Hoy vemos bases de datos.)',
      'Say(Fíjate aquí)',
      'Act(SEÑALAR:pk)',
      'Say(en la clave primaria.)',
      'Say(¿Ya?)',
      'Act(SIGUIENTE)',
    ]);
  });

  test('limpia markdown y emojis', () {
    final p = ScriptParser();
    final out = [...p.feed('Esto es **muy** importante 😄. '), ...p.close()];
    expect(out.map((b) => b.toString()), ['Say(Esto es muy importante .)']);
  });
}
