import 'dart:convert';
import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';

import 'accessibility_bridge.dart';
import 'note_serialization.dart';

/// Výsledek exportu souboru.
class FileExportOutcome {
  final bool cancelled;
  final bool shared;
  final String? fileName;
  final String? folderPath;

  const FileExportOutcome._({
    required this.cancelled,
    this.shared = false,
    this.fileName,
    this.folderPath,
  });

  const FileExportOutcome.cancelled() : this._(cancelled: true);

  const FileExportOutcome.saved(String fileName, {String? folderPath})
      : this._(cancelled: false, fileName: fileName, folderPath: folderPath);

  const FileExportOutcome.shared(String fileName)
      : this._(cancelled: false, shared: true, fileName: fileName);
}

/// Výsledek načtení souboru.
class FileReadOutcome {
  final String fileName;
  final String content;

  const FileReadOutcome({required this.fileName, required this.content});
}

/// Abstrakce nad systémovým sdílením a výběrem souborů.
///
/// Oddělení umožňuje testovat celý proces importu a exportu bez otevírání
/// nativních dialogů operačního systému.
abstract class NoteFileGateway {
  Future<FileExportOutcome> saveTextFile({
    required String suggestedFileName,
    required String content,
    required NoteExportFormat format,
  });

  Future<FileExportOutcome> shareTextFile({
    required String suggestedFileName,
    required String content,
    required NoteExportFormat format,
  });

  Future<FileReadOutcome?> pickAndReadTextFile();
}

/// Výchozí implementace exportuje soubor přes systémovou nabídku sdílení.
class SystemNoteFileGateway implements NoteFileGateway {
  const SystemNoteFileGateway();

  @override
  Future<FileExportOutcome> saveTextFile({
    required String suggestedFileName,
    required String content,
    required NoteExportFormat format,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final mimeType =
        format == NoteExportFormat.json ? 'application/json' : 'text/plain';

    if (defaultTargetPlatform == TargetPlatform.windows) {
      final directoryPath = await FilePicker.getDirectoryPath(
        dialogTitle: 'Vybrat složku pro export poznámek',
        windowsOptions: const WindowsOptions(
          lockParentWindow: true,
          acceptLabel: 'Vybrat',
        ),
      );
      await AccessibilityBridge().restoreFocus();

      if (directoryPath == null || directoryPath.isEmpty) {
        return const FileExportOutcome.cancelled();
      }

      var targetName = suggestedFileName;
      var targetPath = '$directoryPath${Platform.pathSeparator}$targetName';
      var counter = 1;
      final dotIndex = suggestedFileName.lastIndexOf('.');
      final base = dotIndex > 0
          ? suggestedFileName.substring(0, dotIndex)
          : suggestedFileName;
      final ext = dotIndex > 0 ? suggestedFileName.substring(dotIndex) : '';
      while (File(targetPath).existsSync()) {
        targetName = '${base}_$counter$ext';
        targetPath = '$directoryPath${Platform.pathSeparator}$targetName';
        counter++;
      }

      await File(targetPath).writeAsBytes(bytes, flush: true);
      return FileExportOutcome.saved(targetName, folderPath: directoryPath);
    }

    final uri = await FilePicker.saveFile(
      dialogTitle: 'Uložit exportované poznámky',
      fileName: suggestedFileName,
      bytes: bytes,
      mimeType: mimeType,
      windowsOptions: const WindowsOptions(
        lockParentWindow: true,
        acceptLabel: 'Uložit',
      ),
    );
    await AccessibilityBridge().restoreFocus();

    if (uri == null) {
      return const FileExportOutcome.cancelled();
    }

    return FileExportOutcome.saved(
      _extractDisplayName(uri, suggestedFileName),
    );
  }

  @override
  Future<FileExportOutcome> shareTextFile({
    required String suggestedFileName,
    required String content,
    required NoteExportFormat format,
  }) async {
    final mimeType =
        format == NoteExportFormat.json ? 'application/json' : 'text/plain';
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(utf8.encode(content), mimeType: mimeType)],
        fileNameOverrides: [suggestedFileName],
        subject: 'Export poznámek',
      ),
    );
    if (result.status == ShareResultStatus.dismissed) {
      return const FileExportOutcome.cancelled();
    }
    return FileExportOutcome.shared(suggestedFileName);
  }

  @override
  Future<FileReadOutcome?> pickAndReadTextFile() async {
    var files = await FilePicker.pickFiles(
      dialogTitle: 'Vybrat soubor s poznámkami',
      type: FileType.custom,
      allowedExtensions: ['json', 'txt'],
      windowsOptions: const WindowsOptions(
        lockParentWindow: true,
        acceptLabel: 'Importovat',
      ),
    );
    // Obnova ztraceného výběru po ukončení procesu Androidem.
    if (files.isEmpty && defaultTargetPlatform == TargetPlatform.android) {
      final android = FilePickerAndroid();
      final lost = await android.retrieveLostData();
      files = lost?.files ?? [];
    }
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
