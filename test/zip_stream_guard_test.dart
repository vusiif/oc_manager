import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/export/package/zip_stream_guard.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('oc_zip_'));
  tearDown(() => dir.delete(recursive: true));

  Future<Object?> openError(List<int> bytes, {int maxFileCount = 10}) async {
    final file = File('${dir.path}/a.zip');
    await file.writeAsBytes(bytes);
    try {
      await SafeZipSession(
        maxFileCount: maxFileCount,
        maxSingleFileBytes: 1024,
        maxTotalBytes: 4096,
      ).openAndRun(file.path, (_) async {});
      return null;
    } catch (e) {
      return e;
    }
  }

  Uint8List zip(List<ArchiveFile> files) {
    final archive = Archive();
    files.forEach(archive.addFile);
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  test(
    'C-02: symbolic links are rejected before their content is read',
    () async {
      final bytes = zip([
        ArchiveFile('link.png', 11, 'link-target'.codeUnits)
          ..mode = 0xa1ff
          ..compression = CompressionType.none,
      ]);
      // Damage the content: whoever reads it reports a damaged file instead.
      final at = String.fromCharCodes(bytes).indexOf('link-target');
      expect(at, greaterThan(0));
      bytes[at] ^= 0xff;
      // The archive library only follows links in archives made on Unix.
      for (var i = 0; i < bytes.length - 6; i++) {
        if (bytes[i] == 0x50 &&
            bytes[i + 1] == 0x4b &&
            bytes[i + 2] == 0x01 &&
            bytes[i + 3] == 0x02) {
          bytes[i + 5] = 3;
        }
      }

      final error = await openError(bytes);
      expect(error, isA<ZipSecurityException>());
      expect('$error', contains('符号链接'));
    },
  );

  test('entry count and declared size are limited', () async {
    final files = [
      for (var i = 0; i < 3; i++) ArchiveFile('$i.txt', 1, [i]),
    ];
    expect(await openError(zip(files)), isNull);
    expect('${await openError(zip(files), maxFileCount: 2)}', contains('文件数量'));
    expect(
      '${await openError(zip([ArchiveFile('big', 2048, Uint8List(2048))]))}',
      contains('单文件'),
    );
  });

  test('a truncated or foreign file is reported as damaged', () async {
    final bytes = zip([
      ArchiveFile('a.txt', 3, [1, 2, 3]),
    ]);
    expect(
      await openError(bytes.sublist(0, bytes.length - 10)),
      isA<FormatException>(),
    );
    expect(await openError([1, 2, 3]), isA<FormatException>());
  });
}
