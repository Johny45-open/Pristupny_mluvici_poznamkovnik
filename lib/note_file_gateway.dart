import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'accessibility_bridge.dart';
import 'note_serialization.dart';

/// Výsledek uložení souboru.
class FileSaveOutcome {
  final bool cancelled;
  final String? fileName;

  const FileSaveOutcome._({required this.cancelled, this.fileName});

  const FileSaveOutcome.cancelled() : this._(cancelled: true);

  const FileSaveOutcome.saved(String fileName)
      : this._(cancelled: false, fileName: fileName);
}

/// Výsledek načtení souboru.
class FileReadOutcome {
  final String fileName;
  final String content;

  const FileReadOutcome({required this.fileName, required this.content});
}

/// Abstrakce nad systémovým dialogem pro ukládání a výběr souborů.
///
/// Oddělení umožňuje testovat celý proces importu a exportu bez otevírání
/// nativních dialogů operačního systému.
abstract class NoteFileGateway {
  Future<FileSaveOutcome> saveTextFile({
    required String suggestedFileName,
    required String content,
    required NoteExportFormat format,
  });

  Future<FileReadOutcome?> pickAndReadTextFile();
}

/// Výchozí implementace využívající systémové dialogy (Android SAF / Windows).
class SystemNoteFileGateway implements NoteFileGateway {
  const SystemNoteFileGateway();

  @override
  Future<FileSaveOutcome> saveTextFile({
    required String suggestedFileName,
    required String content,
    required NoteExportFormat format,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final mimeType =
        format == NoteExportFormat.json ? 'application/json' : 'text/plain';

    final uri = await FilePicker.saveFile(
      dialogTitle: 'Uložit exportované poznámky',
      fileName: suggestedFileName,
      bytes: bytes,
      mimeType: mimeType,
    );
    await AccessibilityBridge().restoreFocus();

    if (uri == null) {
      return const FileSaveOutcome.cancelled();
    }

    return FileSaveOutcome.saved(
      _extractDisplayName(uri, suggestedFileName),
    );
  }

  @override
  Future<FileReadOutcome?> pickAndReadTextFile() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Vybrat soubor s poznámkami',
      type: FileType.custom,
      allowedExtensions: ['json', 'txt'],
    );
    await AccessibilityBridge().restoreFocus();

    if (files.isEmpty) {
      return null;
    }

    final picked = files.first;
    final bytes = await picked.readAsBytes();

    String decoded;
    try {
      decoded = utf8.decode(bytes);
    } on FormatException {
      throw const NoteImportException(
        'Soubor není v kódování UTF-8 nebo je poškozený.',
      );
    }

    // Odstranění případného UTF-8 BOM ze začátku souboru.
    if (decoded.startsWith('\uFEFF')) {
      decoded = decoded.substring(1);
    }

    return FileReadOutcome(
      fileName: picked.name,
      content: decoded,
    );
  }

  static String _extractDisplayName(Uri uri, String fallback) {
    if (uri.scheme == 'content') {
      return fallback;
    }
    final path = uri.path.replaceAll('\\', '/');
    final lastSlash = path.lastIndexOf('/');
    if (lastSlash == -1 || lastSlash == path.length - 1) {
      return fallback;
    }
    final name = Uri.decodeComponent(path.substring(lastSlash + 1));
    return name.isEmpty ? fallback : name;
  }
}
