import 'package:flutter/foundation.dart';

import 'local_export_storage_stub.dart'
    if (dart.library.io) 'local_export_storage_io.dart' as implementation;

bool get supportsAutomaticWindowsSave =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

Future<String> saveTextToWindowsDownloads({
  required String fileName,
  required String content,
}) {
  return implementation.saveTextToWindowsDownloads(
    fileName: fileName,
    content: content,
  );
}
