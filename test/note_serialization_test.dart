import 'package:flutter_test/flutter_test.dart';
import 'package:mluvici_pristupny_poznamkovnik/note.dart';
import 'package:mluvici_pristupny_poznamkovnik/note_serialization.dart';
import 'package:mluvici_pristupny_poznamkovnik/note_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final createdAt = DateTime.utc(2024, 3, 15, 10, 30);

  Note sample({
    String id = 'n1',
    String content = 'Koupit mléko',
    bool isCompleted = false,
  }) =>
      Note(
        id: id,
        content: content,
        isCompleted: isCompleted,
        createdAt: createdAt,
      );

  group('NoteSerializer JSON', () {
    test('encode a decode zachová id, text, stav i datum', () {
      final json = NoteSerializer.encodeJson(
        [sample(isCompleted: true)],
        exportedAt: createdAt,
      );

      expect(json, contains('"version": 1'));
      expect(json, contains('"exportedAt": "2024-03-15T10:30:00.000Z"'));

      final decoded = NoteSerializer.decodeJson(json);
      expect(decoded, hasLength(1));
      expect(decoded.first.id, 'n1');
      expect(decoded.first.content, 'Koupit mléko');
      expect(decoded.first.isCompleted, isTrue);
      expect(decoded.first.createdAt, createdAt);
    });

    test('decodeJson umí i přímé pole poznámek', () {
      const raw = '''
[
  {"id": "a", "content": "Ahoj", "isCompleted": false, "createdAt": "2024-01-01T00:00:00.000Z"}
]
''';
      final decoded = NoteSerializer.decodeJson(raw);
      expect(decoded.single.content, 'Ahoj');
      expect(decoded.single.id, 'a');
    });

    test('prázdný soubor a neplatný JSON hlásí srozumitelnou chybu', () {
      expect(
        () => NoteSerializer.decodeJson('   '),
        throwsA(
          isA<NoteImportException>().having(
            (e) => e.message,
            'message',
            'Soubor je prázdný.',
          ),
        ),
      );
      expect(
        () => NoteSerializer.decodeJson('{nejson'),
        throwsA(isA<NoteImportException>()),
      );
      expect(
        () => NoteSerializer.decodeJson('{"notes":[]}'),
        throwsA(
          isA<NoteImportException>().having(
            (e) => e.message,
            'message',
            'Soubor neobsahuje žádné poznámky.',
          ),
        ),
      );
    });

    test('allowEmpty povolí prázdný seznam pro persistenci', () {
      final decoded = NoteSerializer.decodeJson(
        '{"version":1,"notes":[]}',
        allowEmpty: true,
      );
      expect(decoded, isEmpty);
    });

    test('položka bez textu se odmítne', () {
      expect(
        () => NoteSerializer.decodeJson(
          '{"notes":[{"id":"x","content":"  "}]}',
        ),
        throwsA(isA<NoteImportException>()),
      );
    });
  });

  group('NoteSerializer TXT', () {
    test('encodeTxt zapíše prefix stavu a zploští nové řádky', () {
      final txt = NoteSerializer.encodeTxt([
        sample(content: 'První\nřádek', isCompleted: false),
        sample(id: 'n2', content: 'Hotovo', isCompleted: true),
      ]);
      expect(txt, '[ ] První řádek\n[x] Hotovo');
    });

    test('decodeTxt rozpozná checkbox i markdown odrážku', () {
      const raw = '''
[ ] Nakoupit
[x] Splněno
- [X] Markdown
prostý text
''';
      final now = DateTime.utc(2024, 5, 1);
      final decoded = NoteSerializer.decodeTxt(raw, now: now);

      expect(decoded.map((n) => n.content).toList(), [
        'Nakoupit',
        'Splněno',
        'Markdown',
        'prostý text',
      ]);
      expect(decoded[0].isCompleted, isFalse);
      expect(decoded[1].isCompleted, isTrue);
      expect(decoded[2].isCompleted, isTrue);
      expect(decoded[3].isCompleted, isFalse);
      expect(decoded[0].id, startsWith('txt_'));
    });

    test('prázdný text vyhodí NoteImportException', () {
      expect(
        () => NoteSerializer.decodeTxt('\n  \n'),
        throwsA(isA<NoteImportException>()),
      );
    });
  });

  group('NoteSerializer.decodeAuto', () {
    test('volí JSON podle přípony i podle prvního znaku', () {
      final json = NoteSerializer.encodeJson([sample()], exportedAt: createdAt);
      expect(
        NoteSerializer.decodeAuto(raw: json, fileName: 'zaloha.json').single.id,
        'n1',
      );
      expect(
        NoteSerializer.decodeAuto(raw: json, fileName: 'bez_pripony').single.id,
        'n1',
      );
    });

    test('volí TXT podle přípony', () {
      final decoded = NoteSerializer.decodeAuto(
        raw: '[x] Úkol',
        fileName: 'poznamky.txt',
      );
      expect(decoded.single.content, 'Úkol');
      expect(decoded.single.isCompleted, isTrue);
    });
  });

  group('NoteSerializer.mergeNotes', () {
    test('replaceAll nahradí celý seznam', () {
      final result = NoteSerializer.mergeNotes(
        existing: [sample()],
        incoming: [sample(id: 'n2', content: 'Nová')],
        strategy: ImportConflictStrategy.replaceAll,
      );
      expect(result.notes.single.content, 'Nová');
      expect(result.addedCount, 1);
      expect(result.replacedCount, 1);
      expect(result.skippedDuplicatesCount, 0);
    });

    test('append přeskočí duplicitu podle id i podle textu a stavu', () {
      final existing = [
        sample(id: 'n1', content: 'Stejný text'),
        sample(id: 'n2', content: 'Jiný'),
      ];
      final incoming = [
        sample(id: 'n1', content: 'Změněný text stejného id'),
        sample(id: 'n3', content: 'Stejný text'),
        sample(id: 'n4', content: 'Úplně nová'),
      ];
      final result = NoteSerializer.mergeNotes(
        existing: existing,
        incoming: incoming,
        strategy: ImportConflictStrategy.appendSkipDuplicates,
      );
      expect(result.addedCount, 1);
      expect(result.skippedDuplicatesCount, 2);
      expect(result.notes.map((n) => n.id), ['n1', 'n2', 'n4']);
    });
  });

  group('NoteStore', () {
    test('uloží a znovu načte poznámky', () async {
      SharedPreferences.setMockInitialValues({});
      await NoteStore.instance.save([sample(isCompleted: true)]);
      final loaded = await NoteStore.instance.load();
      expect(loaded, hasLength(1));
      expect(loaded.single.content, 'Koupit mléko');
      expect(loaded.single.isCompleted, isTrue);
      expect(loaded.single.id, 'n1');
    });

    test('prázdné úložiště vrací prázdný seznam', () async {
      SharedPreferences.setMockInitialValues({});
      final loaded = await NoteStore.instance.load();
      expect(loaded, isEmpty);
    });
  });
}
