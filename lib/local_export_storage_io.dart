import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String> saveTextToWindowsDownloads({
  required String fileName,
  required String content,
}) async {
  if (!Platform.isWindows) {
    throw UnsupportedError('Automatické ukládání je dostupné jen ve Windows.');
  }

  final downloadsDirectory = await getDownloadsDirectory();
  if (downloadsDirectory == null) {
    throw FileSystemException('Složku Stažené soubory nelze najít.');
  }

  final exportDirectory = Directory(
    '${downloadsDirectory.path}${Platform.pathSeparator}Poznamkovnik',
  );
  await exportDirectory.create(recursive: true);

  final file = File(
    '${exportDirectory.path}${Platform.pathSeparator}$fileName',
  );
  await file.writeAsBytes(utf8.encode(content), flush: true);
  return file.absolute.path;
}
