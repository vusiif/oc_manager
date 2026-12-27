import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

/// Generates an export with [write] and lets the user choose where to save it.
///
/// The export is written to a temporary file first, so a failed export never
/// touches a file the user picked to replace. The export is never loaded into
/// memory as a whole: Android streams the temporary file to the chosen
/// location, and on desktop it is copied there.
///
/// [extensions] are the accepted extensions without a leading dot.
///
/// Returns a user-facing location (a path on desktop, the file name when the
/// platform only exposes a `content://` URI), or `null` if the user cancelled.
Future<String?> saveExportFile({
  required String dialogTitle,
  required String fileName,
  required List<String> extensions,
  required Future<void> Function(String tempPath) write,
}) async {
  final tempDir = await Directory.systemTemp.createTemp('oc_export_');
  try {
    final tempFile = File(p.join(tempDir.path, fileName));
    await write(tempFile.path);

    final Uri? saved;
    if (FilePicker.supportsSaveFileFromStream) {
      saved = await FilePicker.saveFileFromStream(
        dialogTitle: dialogTitle,
        fileName: fileName,
        data: tempFile.openRead().map(
          (chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
        ),
      );
    } else {
      saved = await FilePicker.saveFile(
        dialogTitle: dialogTitle,
        fileName: fileName,
        // Only asks for the location and creates an empty file there.
        bytes: Uint8List(0),
        windowsOptions: WindowsOptions(saveExtensions: extensions),
      );
      if (saved != null) await _copyTo(tempFile, saved.toFilePath());
    }

    if (saved == null) return null;
    return saved.isScheme('file') ? saved.toFilePath() : fileName;
  } finally {
    try {
      await tempDir.delete(recursive: true);
    } on FileSystemException {
      // A leftover temp file must not turn a finished export into a failure.
    }
  }
}

Future<void> _copyTo(File source, String path) async {
  try {
    await source.copy(path);
  } catch (_) {
    // Do not leave an empty or partial file that looks like a finished export.
    try {
      await File(path).delete();
    } on FileSystemException {
      // The original error is the one to report.
    }
    rethrow;
  }
}
