import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mluvici_pristupny_poznamkovnik/import_export_screen.dart';
import 'package:mluvici_pristupny_poznamkovnik/note.dart';
import 'package:mluvici_pristupny_poznamkovnik/note_file_gateway.dart';
import 'package:mluvici_pristupny_poznamkovnik/note_serialization.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeNoteFileGateway implements NoteFileGateway {
  String? savedContent;
  String? savedName;
  NoteExportFormat? savedFormat;
  FileExportOutcome? saveOutcome;
  FileExportOutcome? shareOutcome;
  FileReadOutcome? nextPick;

  @override
  Future<FileExportOutcome> saveTextFile({
    required String suggestedFileName,
    required String content,
    required NoteExportFormat format,
  }) async {
    if (saveOutcome != null) return saveOutcome!;
    savedContent = content;
    savedName = suggestedFileName;
    savedFormat = format;
    return FileExportOutcome.saved(suggestedFileName);
  }

  @override
  Future<FileExportOutcome> shareTextFile({
    required String suggestedFileName,
    required String content,
    required NoteExportFormat format,
  }) async {
    return shareOutcome ?? FileExportOutcome.shared(suggestedFileName);
  }

  @override
  Future<FileReadOutcome?> pickAndReadTextFile() async {
    return nextPick;
  }
}

void main() {
  const MethodChannel ttsChannel = MethodChannel('flutter_tts');
  const MethodChannel a11yChannel =
      MethodChannel('com.example.mluvici_pristupny_poznamkovnik/accessibility');

  final note = Note(
    id: 'n1',
    content: 'Koupit chleba',
    createdAt: DateTime.utc(2024, 1, 2, 8),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> mockChannels(
    WidgetTester tester, {
    List<String>? spokenMessages,
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ttsChannel,
      (MethodCall call) async {
        if (call.method == 'speak' && spokenMessages != null) {
          final arguments = call.arguments;
          if (arguments is String) {
            spokenMessages.add(arguments);
          } else if (arguments is Map && arguments['text'] is String) {
            spokenMessages.add(arguments['text'] as String);
          }
        }
        return 1;
      },
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      a11yChannel,
      (MethodCall call) async {
        if (call.method == 'screenReaderActive') return false;
        return null;
      },
    );
  }

  Future<void> tapImportButton(WidgetTester tester) async {
    final importButton = find.text('Importovat poznámky ze souboru');
    await tester.scrollUntilVisible(
      importButton,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(importButton);
  }

  testWidgets('obrazovka ohlásí počet poznámek a sémantické nadpisy',
      (WidgetTester tester) async {
    await mockChannels(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: [note],
          onNotesChanged: (_) {},
          fileGateway: FakeNoteFileGateway(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Import a export'), findsOneWidget);
    expect(find.text('Aktuálně v poznámkovníku: 1 poznámku.'), findsOneWidget);
    expect(find.text('Export poznámek'), findsOneWidget);
    expect(find.text('Import poznámek'), findsOneWidget);
    expect(find.text('Uložit do souboru'), findsOneWidget);
    expect(find.text('Sdílet export'), findsOneWidget);
    expect(find.text('Importovat poznámky ze souboru'), findsOneWidget);
  });

  testWidgets('export do JSON uloží serializovaný obsah do souboru',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: [note],
          onNotesChanged: (_) {},
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Uložit do souboru'));
    await tester.pumpAndSettle();

    expect(gateway.savedFormat, NoteExportFormat.json);
    expect(gateway.savedContent, contains('Koupit chleba'));
    expect(find.textContaining('Exportováno 1 poznámku'), findsOneWidget);
    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Uložit do souboru'),
    );
    expect(saveButton.focusNode?.hasFocus, isTrue);
    expect(
      tester
          .getSemantics(
            find.textContaining('Exportováno 1 poznámku'),
          )
          .label,
      contains('Stav operace:'),
    );
  });

  testWidgets('export nabídne soubor ke sdílení nebo uložení',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway()
      ..shareOutcome = const FileExportOutcome.shared('poznamky.json');
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: [note],
          onNotesChanged: (_) {},
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Sdílet export'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Soubor poznamky.json s exportem 1 poznámku je připraven '
        'ke sdílení nebo uložení.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('výběr TXT přečte popis jeho obsahu',
      (WidgetTester tester) async {
    final spokenMessages = <String>[];
    await mockChannels(tester, spokenMessages: spokenMessages);
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: [note],
          onNotesChanged: (_) {},
          fileGateway: FakeNoteFileGateway(),
        ),
      ),
    );
    await tester.pump();

    const description =
        'TXT uloží každou poznámku na jeden řádek jako čitelný text.';
    final txtSemantics = tester
        .getSemantics(find.text('TXT (čistý text)'))
        .getSemanticsData();
    expect(txtSemantics.tooltip, description);

    await tester.tap(find.text('TXT (čistý text)'));
    await tester.pumpAndSettle();

    expect(find.text(description), findsOneWidget);
    expect(spokenMessages, contains(description));
  });

  testWidgets('prázdný seznam při exportu ohlásí, že není co ukládat',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: const [],
          onNotesChanged: (_) {},
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Uložit do souboru'));
    await tester.pumpAndSettle();

    expect(gateway.savedContent, isNull);
    expect(find.text('Nemáte žádné poznámky k exportu.'), findsOneWidget);
  });

  testWidgets('import do prázdného seznamu přidá poznámky bez dialogu',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway()
      ..nextPick = const FileReadOutcome(
        fileName: 'zaloha.json',
        content: '''
{
  "version": 1,
  "notes": [
    {
      "id": "imp1",
      "content": "Importovaná",
      "isCompleted": false,
      "createdAt": "2024-01-01T00:00:00.000Z"
    }
  ]
}
''',
      );
    List<Note>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: const [],
          onNotesChanged: (notes) => changed = notes,
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tapImportButton(tester);
    await tester.pumpAndSettle();

    expect(changed, isNotNull);
    expect(changed!.single.content, 'Importovaná');
    expect(find.text('Importováno 1 poznámku.'), findsOneWidget);
    expect(find.text('Aktuálně v poznámkovníku: 1 poznámku.'), findsOneWidget);
  });

  testWidgets('při konfliktu lze přidat ke stávajícím a přeskočit duplicity',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway()
      ..nextPick = FileReadOutcome(
        fileName: 'zaloha.json',
        content: NoteSerializer.encodeJson([
          note,
          Note(
            id: 'n2',
            content: 'Nová z importu',
            createdAt: DateTime.utc(2024, 2, 1),
          ),
        ]),
      );
    List<Note>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: [note],
          onNotesChanged: (notes) => changed = notes,
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tapImportButton(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('V seznamu už máte poznámky'), findsOneWidget);
    await tester.tap(find.text('Přidat ke stávajícím'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(changed, isNotNull);
    expect(changed!.map((n) => n.content), [
      'Koupit chleba',
      'Nová z importu',
    ]);
    expect(find.textContaining('Importováno 1 poznámku'), findsOneWidget);
  });

  testWidgets('při konfliktu lze nahradit všechny stávající poznámky',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway()
      ..nextPick = FileReadOutcome(
        fileName: 'zaloha.json',
        content: NoteSerializer.encodeJson([
          Note(
            id: 'n2',
            content: 'Jen nová poznámka',
            createdAt: DateTime.utc(2024, 2, 1),
          ),
        ]),
      );
    List<Note>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: [note],
          onNotesChanged: (notes) => changed = notes,
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tapImportButton(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Nahradit vše'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(changed, isNotNull);
    expect(changed!.map((n) => n.content), ['Jen nová poznámka']);
    expect(
      find.textContaining('Původní seznam byl nahrazen'),
      findsOneWidget,
    );
  });

  testWidgets('zrušení výběru souboru nezmění poznámky a ohlásí zrušení',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway()..nextPick = null;
    List<Note>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: [note],
          onNotesChanged: (notes) => changed = notes,
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tapImportButton(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(changed, isNull);
    expect(find.text('Stav operace: Import byl zrušen.'), findsNothing);
    expect(find.text('Import byl zrušen.'), findsOneWidget);
  });

  testWidgets('zrušení konfliktního dialogu nezmění poznámky',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway()
      ..nextPick = FileReadOutcome(
        fileName: 'zaloha.json',
        content: NoteSerializer.encodeJson([
          Note(
            id: 'n2',
            content: 'Nová z importu',
            createdAt: DateTime.utc(2024, 2, 1),
          ),
        ]),
      );
    List<Note>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: [note],
          onNotesChanged: (notes) => changed = notes,
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tapImportButton(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('V seznamu už máte poznámky'), findsOneWidget);
    await tester.tap(find.text('Zrušit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(changed, isNull);
    expect(find.text('Import byl zrušen.'), findsOneWidget);
  });

  testWidgets('opakované importování více souborů za sebou funguje správně',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway()
      ..nextPick = FileReadOutcome(
        fileName: 'prvni.json',
        content: NoteSerializer.encodeJson([
          Note(
            id: 'n1',
            content: 'První',
            createdAt: DateTime.utc(2024, 1, 1),
          ),
        ]),
      );
    List<Note>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: ImportExportScreen(
          notes: const [],
          onNotesChanged: (notes) => changed = notes,
          fileGateway: gateway,
        ),
      ),
    );
    await tester.pump();

    await tapImportButton(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(changed!.map((n) => n.content), ['První']);

    gateway.nextPick = FileReadOutcome(
      fileName: 'druhy.json',
      content: NoteSerializer.encodeJson([
        Note(
          id: 'n2',
          content: 'Druhá',
          createdAt: DateTime.utc(2024, 1, 2),
        ),
      ]),
    );

    await tapImportButton(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Přidat ke stávajícím'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(changed!.map((n) => n.content), ['První', 'Druhá']);
  });

  testWidgets(
      'návrat ze simulovaného importu a exportu zachová sémantiku hlavní obrazovky',
      (WidgetTester tester) async {
    await mockChannels(tester);
    final gateway = FakeNoteFileGateway()
      ..nextPick = FileReadOutcome(
        fileName: 'import.json',
        content: NoteSerializer.encodeJson([
          Note(
            id: 'imp1',
            content: 'Importovaná poznámka',
            createdAt: DateTime.utc(2024, 1, 3),
          ),
        ]),
      );

    List<Note> homeNotes = [note];

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setHomeState) => Scaffold(
            appBar: AppBar(title: const Text('Hlavní seznam')),
            body: Column(
              children: [
                ElevatedButton(
                  onPressed: () async {
                    List<Note>? pending;
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ImportExportScreen(
                          notes: homeNotes,
                          onNotesChanged: (updated) => pending = updated,
                          fileGateway: gateway,
                        ),
                      ),
                    );
                    if (pending != null) {
                      setHomeState(() => homeNotes = pending!);
                    }
                  },
                  child: const Text('Otevřít import a export'),
                ),
                for (final n in homeNotes) Text(n.content),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Otevřít import a export'));
    await tester.pumpAndSettle();

    // Simulovaný export
    await tester.tap(find.text('Uložit do souboru'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Exportováno 1 poznámku'), findsOneWidget);

    // Simulovaný import
    await tapImportButton(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Přidat ke stávajícím'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Návrat zpět na hlavní obrazovku
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Hlavní seznam'), findsOneWidget);
    expect(find.text('Koupit chleba'), findsOneWidget);
    expect(find.text('Importovaná poznámka'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Otevřít import a export')).label,
      contains('Otevřít import a export'),
    );
  });
}
