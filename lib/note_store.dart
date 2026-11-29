import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'note.dart';
import 'note_serialization.dart';

/// Trvalé uložení seznamu poznámek do lokálního úložiště.
///
/// Používá stejný JSON formát jako export, aby záloha a restart
/// aplikace četly stejnou strukturu.
class NoteStore {
  NoteStore._();

  static final NoteStore instance = NoteStore._();

  static const String prefsKey = 'persisted_notes_json';

  /// Načte uložené poznámky. Při chybě nebo prázdném úložišti vrací [].
  Future<List<Note>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.trim().isEmpty) {
        return [];
      }
      return NoteSerializer.decodeJson(raw, allowEmpty: true);
    } catch (_) {
      return [];
    }
  }

  /// Uloží aktuální seznam poznámek.
  Future<void> save(List<Note> notes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, NoteSerializer.encodeJson(notes));
    } catch (_) {
      // Úložiště není k dispozici; seznam zůstává aspoň v paměti.
    }
  }
}
