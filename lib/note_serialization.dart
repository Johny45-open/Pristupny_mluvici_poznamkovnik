import 'dart:convert';

import 'note.dart';

/// Podporované formáty pro export a import poznámek.
enum NoteExportFormat {
  /// Úplná záloha včetně identifikátoru, stavu splnění a data vytvoření.
  json,

  /// Čitelný prostý text (jedna poznámka na řádek se značkou stavu).
  txt,
}

/// Způsob řešení situace, kdy aplikace již obsahuje poznámky.
enum ImportConflictStrategy {
  /// Přidat importované poznámky ke stávajícím a přeskočit duplicity.
  appendSkipDuplicates,

  /// Nahradit celý stávající seznam importovanými poznámkami.
  replaceAll,
}

/// Chyba při importu poznámek se srozumitelným textem pro hlasové oznámení.
class NoteImportException implements Exception {
  final String message;

  const NoteImportException(this.message);

  @override
  String toString() => message;
}

/// Výsledek sloučení stávajících a importovaných poznámek.
class MergeNotesResult {
  final List<Note> notes;
  final int addedCount;
  final int skippedDuplicatesCount;
  final int replacedCount;

  const MergeNotesResult({
    required this.notes,
    required this.addedCount,
    required this.skippedDuplicatesCount,
    required this.replacedCount,
  });
}

/// Serializace a deserializace poznámek do JSON a TXT.
class NoteSerializer {
  static const int currentSchemaVersion = 1;

  /// Převede seznam poznámek na formátovaný JSON řetězec.
  static String encodeJson(List<Note> notes, {DateTime? exportedAt}) {
    final payload = {
      'version': currentSchemaVersion,
      'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
      'notes': notes.map((note) => note.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Načte poznámky z JSON řetězce.
  ///
  /// Podporuje objekt s klíčem `notes` i přímé JSON pole poznámek.
  /// [allowEmpty] povolí prázdný seznam (pro interní persistenci).
  static List<Note> decodeJson(String raw, {bool allowEmpty = false}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const NoteImportException('Soubor je prázdný.');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const NoteImportException('Soubor neobsahuje platný formát JSON.');
    }

    final List<dynamic> rawNotes;
    if (decoded is Map<String, dynamic>) {
      final list = decoded['notes'];
      if (list is! List<dynamic>) {
        throw const NoteImportException(
          'V souboru JSON chybí seznam poznámek.',
        );
      }
      rawNotes = list;
    } else if (decoded is List<dynamic>) {
      rawNotes = decoded;
    } else {
      throw const NoteImportException(
        'Soubor JSON nemá očekávanou strukturu poznámek.',
      );
    }

    final parsed = <Note>[];
    for (var i = 0; i < rawNotes.length; i++) {
      final item = rawNotes[i];
      if (item is! Map<String, dynamic>) {
        throw NoteImportException(
          'Položka číslo ${i + 1} v souboru nemá platný formát poznámky.',
        );
      }
      try {
        parsed.add(Note.fromJson(item));
      } on FormatException {
        throw NoteImportException(
          'Položka číslo ${i + 1} nemá platný text poznámky.',
        );
      }
    }

    if (parsed.isEmpty && !allowEmpty) {
      throw const NoteImportException('Soubor neobsahuje žádné poznámky.');
    }
    return parsed;
  }

  /// Převede poznámky na čitelný čistý text (jedna poznámka na řádek).
  static String encodeTxt(List<Note> notes) {
    return notes
        .map((note) {
          final prefix = note.isCompleted ? '[x]' : '[ ]';
          // Víceřádkový obsah zploštíme na jeden řádek, aby při zpětném
          // importu zůstal jednou poznámkou.
          final singleLine = note.content.replaceAll(RegExp(r'\r?\n+'), ' ').trim();
          return '$prefix $singleLine';
        })
        .join('\n');
  }

  /// Načte poznámky z prostého textu.
  ///
  /// Rozpozná volitelné prefixy `[x] `, `[ ] `, `- [x] `, `- [ ] `.
  static List<Note> decodeTxt(String raw, {DateTime? now}) {
    final baseTime = now ?? DateTime.now();
    final lines = const LineSplitter().convert(raw);
    final parsed = <Note>[];

    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim();
      if (line.isEmpty) continue;

      var isCompleted = false;
      final checkboxMatch =
          RegExp(r'^(?:-\s*)?\[([xX ])\]\s+(.+)$').firstMatch(line);
      if (checkboxMatch != null) {
        isCompleted = checkboxMatch.group(1)!.toLowerCase() == 'x';
        line = checkboxMatch.group(2)!.trim();
      }
      if (line.isEmpty) continue;

      parsed.add(
        Note(
          id: 'txt_${baseTime.microsecondsSinceEpoch}_$i',
          content: line,
          isCompleted: isCompleted,
          createdAt: baseTime.add(Duration(milliseconds: i)),
        ),
      );
    }

    if (parsed.isEmpty) {
      throw const NoteImportException('Soubor neobsahuje žádné poznámky.');
    }
    return parsed;
  }

  /// Rozpozná formát podle přípony nebo obsahu a načte poznámky.
  static List<Note> decodeAuto({
    required String raw,
    String? fileName,
  }) {
    final lowerName = (fileName ?? '').toLowerCase();
    final trimmed = raw.trimLeft();

    if (lowerName.endsWith('.json')) {
      return decodeJson(raw);
    }
    if (lowerName.endsWith('.txt')) {
      return decodeTxt(raw);
    }
    // Záložní detekce podle prvního znaku, pokud přípona chybí.
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return decodeJson(raw);
    }
    return decodeTxt(raw);
  }

  /// Sloučí nebo nahradí poznámky podle zvolené strategie.
  static MergeNotesResult mergeNotes({
    required List<Note> existing,
    required List<Note> incoming,
    required ImportConflictStrategy strategy,
  }) {
    if (strategy == ImportConflictStrategy.replaceAll) {
      return MergeNotesResult(
        notes: List<Note>.from(incoming),
        addedCount: incoming.length,
        skippedDuplicatesCount: 0,
        replacedCount: existing.length,
      );
    }

    final result = List<Note>.from(existing);
    final existingIds = existing.map((n) => n.id).toSet();
    final existingSignatures = existing
        .map((n) => _signature(n.content, n.isCompleted))
        .toSet();

    var added = 0;
    var skipped = 0;

    for (final note in incoming) {
      final signature = _signature(note.content, note.isCompleted);
      if (existingIds.contains(note.id) ||
          existingSignatures.contains(signature)) {
        skipped++;
        continue;
      }
      result.add(note);
      existingIds.add(note.id);
      existingSignatures.add(signature);
      added++;
    }

    return MergeNotesResult(
      notes: result,
      addedCount: added,
      skippedDuplicatesCount: skipped,
      replacedCount: 0,
    );
  }

  static String _signature(String content, bool isCompleted) =>
      '${content.trim().toLowerCase()}|$isCompleted';
}
