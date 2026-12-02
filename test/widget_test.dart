import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mluvici_pristupny_poznamkovnik/announcer.dart';
import 'package:mluvici_pristupny_poznamkovnik/app_settings.dart';
import 'package:mluvici_pristupny_poznamkovnik/main.dart';
import 'package:mluvici_pristupny_poznamkovnik/note.dart';
import 'package:mluvici_pristupny_poznamkovnik/note_store.dart';
import 'package:mluvici_pristupny_poznamkovnik/settings_screen.dart';
import 'package:mluvici_pristupny_poznamkovnik/tts_service.dart';

void main() {
  const MethodChannel ttsChannel = MethodChannel('flutter_tts');
  const MethodChannel a11yChannel =
      MethodChannel('com.example.mluvici_pristupny_poznamkovnik/accessibility');
  final List<String> spoken = [];
  /// Hlášky předané čtečce přes nativní kanál (používá se na Windows).
  final List<String> announced = [];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  /// Po každém testu vrátí nastavení do původního stavu,
  /// aby se nehodnoty nešířily mezi testy.
  tearDown(() {
    AppSettings.instance.setScreenReaderMode(ScreenReaderMode.auto);
    TtsService.instance.resetScreenReaderDetection();
    Announcer.instance.reset();
    spoken.clear();
    announced.clear();
  });

  /// Nahradí TTS kanál falešnou verzí a zachytí všechna čtená hlášení.
  Future<void> mockTts(WidgetTester tester) async {
    spoken.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ttsChannel,
      (MethodCall call) async {
        if (call.method == 'speak') {
          spoken.add(call.arguments as String);
        }
        return 1;
      },
    );
  }

  /// Nahradí kanál přístupnosti falešnou verzí.
  /// [screenReaderActive] rozhoduje, zda čtečka obrazovky „běží“,
  /// [announceSucceeds] zda předání hlášky na ni dopadne.
  void mockAccessibility(
    WidgetTester tester, {
    required bool screenReaderActive,
    bool announceSucceeds = true,
  }) {
    announced.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      a11yChannel,
      (MethodCall call) async {
        if (call.method == 'screenReaderActive') return screenReaderActive;
        if (call.method == 'announce') {
          final args = call.arguments as Map<Object?, Object?>;
          announced.add(args['text'] as String);
          return announceSucceeds;
        }
        return null;
      },
    );
  }

  /// Detekce čtečky, která nikdy nedoběhne (simulace zaseknutého nativu).
  void mockHangingDetection(WidgetTester tester) {
    announced.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      a11yChannel,
      (MethodCall call) async {
        if (call.method == 'screenReaderActive') {
          return Completer<bool?>().future;
        }
        return null;
      },
    );
  }

  /// Zadeje a přidá novou poznámku přes existující UI.
  Future<void> addNote(WidgetTester tester, String content) async {
    await tester
        .enterText(find.widgetWithText(TextField, 'Nová poznámka'), content);
    await tester.tap(find.byTooltip('Přidat poznámku'));
    await tester.pump();
  }

  test('countOccurrences počítá výskyty bez ohledu na velikost písmen', () {
    expect(countOccurrences('Kolo KOLE kolo', 'kolo'), 2);
    expect(countOccurrences('kolé KOLÉ kola', 'kolé'), 2);
    expect(countOccurrences('xy xyxy', 'xy'), 3);
    expect(countOccurrences('Kolo KOLE kolo', 'lole'), 0);
    expect(countOccurrences('x', 'x'), 1);
    expect(countOccurrences('libovolný text', ''), 0);
  });

  test('czechNoun vrací správný tvar podle počtu', () {
    expect(czechNoun(1, 'výskyt', 'výskyty', 'výskytů'), 'výskyt');
    expect(czechNoun(2, 'výskyt', 'výskyty', 'výskytů'), 'výskyty');
    expect(czechNoun(4, 'výskyt', 'výskyty', 'výskytů'), 'výskyty');
    expect(czechNoun(5, 'výskyt', 'výskyty', 'výskytů'), 'výskytů');
    expect(czechNoun(7, 'výskyt', 'výskyty', 'výskytů'), 'výskytů');
  });

  test('Starší přepínač „Hlášení přes čtečku“ se převede na režim', () async {
    // Vypnutý přepínač = režim vypnuto (stejné chování: vždy hlas).
    SharedPreferences.setMockInitialValues({
      'screenReaderAnnouncements': false,
    });
    await AppSettings.instance.load();
    expect(AppSettings.instance.screenReaderMode, ScreenReaderMode.off);

    // Zapnutý přepínač = režim automaticky (hlášky čtečce, jinak hlas).
    SharedPreferences.setMockInitialValues({
      'screenReaderAnnouncements': true,
    });
    await AppSettings.instance.load();
    expect(AppSettings.instance.screenReaderMode, ScreenReaderMode.auto);

    // Nový klíč má přednost před starým.
    SharedPreferences.setMockInitialValues({'screenReaderMode': 'on'});
    await AppSettings.instance.load();
    expect(AppSettings.instance.screenReaderMode, ScreenReaderMode.on);

    // Neznámá hodnota spadne na výchozí režim.
    SharedPreferences.setMockInitialValues({'screenReaderMode': 'blbost'});
    await AppSettings.instance.load();
    expect(AppSettings.instance.screenReaderMode, ScreenReaderMode.auto);
  });

  testWidgets('Přidá a zobrazí novou poznámku a nahlas to oznámí',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    await tester.pumpWidget(const MyApp());

    await addNote(tester, 'Koupit koláčky');

    expect(find.text('Koupit koláčky'), findsOneWidget);
    expect(
      spoken.join(' | '),
      contains('Poznámka přidána: Koupit koláčky'),
    );
  });

  testWidgets('Hledání najde poznámku, ohlásí místo a počet výskytů',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    await tester.pumpWidget(const MyApp());

    await addNote(tester, 'Koupit koláčky a mléko');
    await addNote(tester, 'Láhev na vodu pro kino');

    await tester.enterText(find.widgetWithText(TextField, 'Hledat'), 'ko');
    await tester.tap(find.byTooltip('Hledat'));
    await tester.pump();

    // Zobrazí se jen poznámka, která výraz obsahuje.
    expect(find.text('Koupit koláčky a mléko'), findsOneWidget);
    expect(find.text('Láhev na vodu pro kino'), findsNothing);
    expect(find.text('Zrušit'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Hledat'), findsNothing);

    // Souhrn je vidět a nahlas čtená forma říká, kde a kolikrát.
    // (Ko ve Koupit, koláčky a mléko.)
    expect(
      find.text('Nalezeno: 1 poznámka, celkem 3 výskyty.'),
      findsOneWidget,
    );
    expect(
      spoken.join(' | '),
      contains('Výraz ko byl nalezen v 1 poznámce, celkem 3 výskyty.'),
    );

    // Sémantický popisek zná svou pozici i počet výskytů v té poznámce.
    // Pohneme se nahoru semantickým stromem, dokud nenajdeme uzel,
    // který tenhle popisek drží.
    var node = tester.getSemantics(find.text('Koupit koláčky a mléko'));
    while (node.parent != null && !node.label.contains('Výsledek 1 z 1')) {
      node = node.parent!;
    }
    expect(node.label, contains('Výsledek 1 z 1'));
    expect(node.label, contains('vyskytuje 3x'));
    expect(node.label, contains('Poznámka: Koupit koláčky a mléko'));

    // Po zrušení hledání se vrátí celý seznam.
    await tester.tap(find.text('Zrušit'));
    await tester.pump();

    expect(find.text('Koupit koláčky a mléko'), findsOneWidget);
    expect(find.text('Láhev na vodu pro kino'), findsOneWidget);
    expect(
      spoken.join(' | '),
      contains('Vyhledávání zrušeno, zobrazuji všechny poznámky.'),
    );
  });

  testWidgets('Prázdný výsledek hledání se čte a dá se zrušit',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    await tester.pumpWidget(const MyApp());

    await addNote(tester, 'Káva se mlékem');

    await tester.enterText(find.widgetWithText(TextField, 'Hledat'), 'čokoláda');
    await tester.tap(find.byTooltip('Hledat'));
    await tester.pump();

    expect(find.text('Káva se mlékem'), findsNothing);
    // Hláška sedí dvakrát: v souhrnu nad seznamem a ve středovém prázdném stavu.
    expect(
      find.text('Výraz «čokoláda» nebyl nalezen v žádné poznámce.'),
      findsNWidgets(2),
    );
    expect(
      spoken.join(' | '),
      contains('Výraz čokoláda nebyl nalezen v žádné poznámce.'),
    );

    await tester.tap(find.text('Zrušit'));
    await tester.pump();
    expect(find.text('Káva se mlékem'), findsOneWidget);
  });

  testWidgets(
      'Režim automaticky a běžící čtečka: hláška jde čtečce, ne TTS',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: true);
    // Výchozí režim je automaticky.

    await tester.pumpWidget(const MyApp());
    await addNote(tester, 'Zpráva pro čtečku');

    expect(
      Announcer.instance.text,
      contains('Poznámka přidána: Zpráva pro čtečku'),
    );
    expect(
      spoken,
      isNot(contains('Poznámka přidána: Zpráva pro čtečku')),
    );
  });

  testWidgets('Režim automaticky a neběžící čtečka: hláška je hlasem',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);

    await tester.pumpWidget(const MyApp());
    await addNote(tester, 'Zpět na hlas');

    expect(
      spoken,
      contains('Poznámka přidána: Zpět na hlas'),
    );
    expect(
      Announcer.instance.text,
      isNot(contains('Poznámka přidána: Zpět na hlas')),
    );
  });

  testWidgets(
      'Režim zapnuto: hláška jde čtečce, i když čtečka neprávě neběží',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    AppSettings.instance.setScreenReaderMode(ScreenReaderMode.on);

    await tester.pumpWidget(const MyApp());
    await addNote(tester, 'Pro čtečku i bez ní');

    expect(
      Announcer.instance.text,
      contains('Poznámka přidána: Pro čtečku i bez ní'),
    );
    expect(spoken, isEmpty);
  });

  testWidgets(
      'Režim vypnuto: hláška je hlasem, i když čtečka běží',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: true);
    AppSettings.instance.setScreenReaderMode(ScreenReaderMode.off);

    await tester.pumpWidget(const MyApp());
    await addNote(tester, 'Jen vestavěný hlas');

    expect(
      spoken,
      contains('Poznámka přidána: Jen vestavěný hlas'),
    );
    expect(
      Announcer.instance.text,
      isNot(contains('Poznámka přidána: Jen vestavěný hlas')),
    );
  });

  testWidgets(
      'Režim automaticky a ještě nedoběhlá detekce: aplikace mlčí',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockHangingDetection(tester);

    await tester.pumpWidget(const MyApp());
    await addNote(tester, 'Němá hláška');
    // Dost času na vypršení čekání na detekci (500 ms).
    await tester.pump(const Duration(seconds: 1));

    expect(spoken, isEmpty);
    expect(
      Announcer.instance.text,
      isNot(contains('Poznámka přidána')),
    );
  });

  testWidgets(
      'Na Windows selže UIA oznámení: zkusí se znovu, živá oblast se nepoužije',
      (WidgetTester tester) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    await mockTts(tester);
    mockAccessibility(
      tester,
      screenReaderActive: true,
      announceSucceeds: false,
    );
    AppSettings.instance.setScreenReaderMode(ScreenReaderMode.on);

    await tester.pumpWidget(const MyApp());
    await addNote(tester, 'Selhalo UIA');

    // Nativní kanál se zkusí dvakrát (jedno opakování při selhání).
    expect(announced, contains('Poznámka přidána: Selhalo UIA'));
    expect(
      announced.where((text) => text == 'Poznámka přidána: Selhalo UIA'),
      hasLength(2),
    );
    // Na Windows živá oblast NVDA stejně nečte (engine nepředává
    // live region do UIA), takže se na ni hláška nepřepíná –
    // jediný kanál zůstává nativní UIA notifikační událost.
    expect(
      Announcer.instance.text,
      isNot(contains('Poznámka přidána: Selhalo UIA')),
    );
    expect(spoken, isEmpty);
  });

  testWidgets('Přidání poznámky má pro čtečku popisky a odezvu',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    await tester.pumpWidget(const MyApp());

    // Pole i tlačítko jsou v accessible stromě – čtečka vidí jejich text.
    expect(find.text('Nová poznámka'), findsOneWidget);
    expect(find.byTooltip('Přidat poznámku'), findsOneWidget);

    // Prázdné pole: stisk buttonu se nesmí ztratit v tichu.
    // Bez odezvy by nevidící uživatel netušil, že nic se nestalo.
    await tester.tap(find.byTooltip('Přidat poznámku'));
    await tester.pump();
    expect(
      spoken.join(' | '),
      contains('Nejdřív zadejte text poznámky.'),
    );
    // Žádná notifikace se neobjeví – jen TTS hláška.
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('V nastavení se režim čtečky přepíná a nahlas hlásí',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    AppSettings.instance.setScreenReaderMode(ScreenReaderMode.auto);

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();

    expect(find.text('Nastavení'), findsOneWidget);
    expect(find.text('Režim čtečky obrazovky'), findsOneWidget);
    expect(find.text('Čtečka obrazovky: neaktivní'), findsOneWidget);

    // Zapnuto → hláška jde čtečce (živá oblast), ne hlasem.
    await tester.tap(find.text('Zapnuto'));
    await tester.pump();
    expect(AppSettings.instance.screenReaderMode, ScreenReaderMode.on);
    expect(
      Announcer.instance.text,
      contains('Režim čtečky: zapnuto'),
    );

    // Vypnuto → hlášku čte vestavěný hlas.
    await tester.tap(find.text('Vypnuto'));
    await tester.pump();
    expect(AppSettings.instance.screenReaderMode, ScreenReaderMode.off);
    expect(
      spoken.join(' | '),
      contains('Režim čtečky: vypnuto'),
    );

    // Zpět na automaticky → čtečka neběží, takže hlasem.
    await tester.tap(find.text('Automaticky'));
    await tester.pump();
    expect(AppSettings.instance.screenReaderMode, ScreenReaderMode.auto);
    expect(
      spoken.join(' | '),
      contains('Režim čtečky: automaticky'),
    );
  });

  testWidgets(
      'Po vyhledání přejde fokus klávesnice na první výsledek a je viditelný pro čtečku',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: true);
    await tester.pumpWidget(const MyApp());

    await addNote(tester, 'Nakoupit rohlíky');
    await addNote(tester, 'Zavolat lékaři');

    await tester.enterText(find.widgetWithText(TextField, 'Hledat'), 'lékař');
    await tester.tap(find.byTooltip('Hledat'));
    await tester.pump();
    await tester.pump();

    // Fokus klávesnice je na první nalezené poznámce a její sémantický uzel je fokusovaný.
    var node = tester.getSemantics(find.text('Zavolat lékaři'));
    while (node.parent != null && !node.label.contains('Výsledek 1 z 1')) {
      node = node.parent!;
    }
    expect(node.label, contains('Výsledek 1 z 1'));
    expect(node.flagsCollection.isFocused, Tristate.isTrue);

    // Tlačítko pro předčtení poznámky zůstává v sémantickém stromu viditelné.
    final speakNode =
        tester.getSemantics(find.byTooltip('Předčíst poznámku'));
    expect(speakNode.flagsCollection.isButton, isTrue);
    expect(speakNode.tooltip, 'Předčíst poznámku');

    // Po zrušení hledání se fokus vrátí do pole Hledat.
    await tester.tap(find.text('Zrušit'));
    await tester.pump();
    await tester.pump();

    final searchField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Hledat'),
    );
    expect(searchField.focusNode?.hasFocus, isTrue);
  });

  testWidgets('Přepnutí splnění aktualizuje sémantiku checked a hlas',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    await tester.pumpWidget(const MyApp());

    await addNote(tester, 'Zavřít okno');

    var node = tester.getSemantics(find.text('Zavřít okno'));
    while (node.parent != null && !node.label.contains('Poznámka: Zavřít okno')) {
      node = node.parent!;
    }
    expect(node.label, contains('Nesplněno, je potřeba dokončit.'));
    expect(node.flagsCollection.isChecked.toString(), contains('isFalse'));

    await tester.tap(find.text('Zavřít okno'));
    await tester.pump();

    node = tester.getSemantics(find.text('Zavřít okno'));
    while (node.parent != null && !node.label.contains('Poznámka: Zavřít okno')) {
      node = node.parent!;
    }
    expect(node.label, contains('Splněno.'));
    expect(node.flagsCollection.isChecked.toString(), contains('isTrue'));
    expect(
      spoken.join(' | '),
      contains('Poznámka Zavřít okno je nyní splněno'),
    );
  });

  testWidgets('Poznámky se po restartu obrazovky znovu načtou z úložiště',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    await tester.pumpWidget(const MyApp());

    await addNote(tester, 'Přežije restart');
    await tester.pump();
    // Dokončí asynchronní zápis do SharedPreferences.
    await tester.pump(const Duration(milliseconds: 50));

    await tester.pumpWidget(const SizedBox.shrink());
    final loaded = await NoteStore.instance.load();
    expect(loaded.single.content, 'Přežije restart');

    await tester.pumpWidget(MyApp(initialNotes: loaded));
    expect(find.text('Přežije restart'), findsOneWidget);
  });

  testWidgets('MyApp zobrazí poznámky předané z trvalého úložiště',
      (WidgetTester tester) async {
    await mockTts(tester);
    mockAccessibility(tester, screenReaderActive: false);
    await tester.pumpWidget(
      MyApp(
        initialNotes: [
          Note(
            id: 'stored',
            content: 'Uložená poznámka',
            isCompleted: true,
            createdAt: DateTime(2024, 6, 1, 12),
          ),
        ],
      ),
    );

    expect(find.text('Uložená poznámka'), findsOneWidget);
    var node = tester.getSemantics(find.text('Uložená poznámka'));
    while (node.parent != null &&
        !node.label.contains('Poznámka: Uložená poznámka')) {
      node = node.parent!;
    }
    expect(node.flagsCollection.isChecked.toString(), contains('isTrue'));
  });
}
