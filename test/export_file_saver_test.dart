import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/services/export_file_saver.dart';
import 'package:path/path.dart' as p;

class _FakePicker extends FilePickerPlatform {
  _FakePicker({this.result, this.streaming = false, this.createsFile = true});

  final Uri? result;
  final bool streaming;
  final bool createsFile;
  int saveCalls = 0;
  int streamCalls = 0;
  Uint8List? savedBytes;
  WindowsOptions? savedWindowsOptions;

  @override
  bool get supportsSaveFileFromStream => streaming;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saveCalls++;
    savedBytes = bytes;
    savedWindowsOptions = windowsOptions;
    // The real implementations create the chosen file.
    if (createsFile && result != null) {
      await File.fromUri(result!).writeAsBytes(bytes);
    }
    return result;
  }

  @override
  Future<Uri?> saveFileFromStream({
    required String fileName,
    required Stream<Uint8List> data,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    streamCalls++;
    final builder = BytesBuilder();
    await data.forEach(builder.add);
    savedBytes = builder.takeBytes();
    return result;
  }
}

void main() {
  group('saveExportFile', () {
    late String tempPath;

    Future<String?> export() => saveExportFile(
      dialogTitle: '保存',
      fileName: '备份.zip',
      extensions: const ['zip', 'ocproject'],
      write: (path) async {
        tempPath = path;
        await File(path).writeAsString('内容');
      },
    );

    final expectedBytes = Uint8List.fromList([
      0xE5, 0x86, 0x85, 0xE5, 0xAE, 0xB9, //
    ]);

    test('copies the export on desktop and returns the chosen path', () async {
      final dir = await Directory.systemTemp.createTemp('oc_saver_test_');
      addTearDown(() => dir.delete(recursive: true));
      final target = p.join(dir.path, '我的 备份.zip');
      final picker = _FakePicker(result: Uri.file(target));
      FilePickerPlatform.instance = picker;

      expect(await export(), target);
      expect(picker.saveCalls, 1);
      expect(picker.savedBytes, isEmpty, reason: 'must not load the export');
      expect(await File(target).readAsBytes(), expectedBytes);
      expect(picker.savedWindowsOptions?.saveExtensions, ['zip', 'ocproject']);
      expect(File(tempPath).parent.existsSync(), isFalse);
    });

    test('reports a failed copy instead of returning a path', () async {
      final dir = await Directory.systemTemp.createTemp('oc_saver_test_');
      addTearDown(() => dir.delete(recursive: true));
      FilePickerPlatform.instance = _FakePicker(
        createsFile: false,
        result: Uri.file(p.join(dir.path, 'missing', 'a.zip')),
      );

      await expectLater(export(), throwsA(isA<FileSystemException>()));
      expect(File(tempPath).parent.existsSync(), isFalse);
    });

    test(
      'streams on Android and shows the file name for content URIs',
      () async {
        final picker = _FakePicker(
          streaming: true,
          result: Uri.parse('content://com.android.providers/document/42'),
        );
        FilePickerPlatform.instance = picker;

        expect(await export(), '备份.zip');
        expect(picker.streamCalls, 1);
        expect(picker.saveCalls, 0);
        expect(picker.savedBytes, expectedBytes);
        expect(File(tempPath).parent.existsSync(), isFalse);
      },
    );

    test('returns null and cleans up when the user cancels', () async {
      FilePickerPlatform.instance = _FakePicker();

      expect(await export(), isNull);
      expect(File(tempPath).parent.existsSync(), isFalse);
    });

    test('never opens the save dialog when the export fails', () async {
      final picker = _FakePicker(result: Uri.file('unused'));
      FilePickerPlatform.instance = picker;
      late String failedPath;

      await expectLater(
        saveExportFile(
          dialogTitle: '保存',
          fileName: 'a.db',
          extensions: const ['db'],
          write: (path) async {
            failedPath = path;
            throw StateError('disk');
          },
        ),
        throwsStateError,
      );
      expect(picker.saveCalls, 0);
      expect(File(failedPath).parent.existsSync(), isFalse);
    });
  });

  testWidgets('go_router builds Material pages under material_ui MaterialApp', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const Text('home'))],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    final route = ModalRoute.of(tester.element(find.text('home')));
    expect(route?.settings, isA<MaterialPage<void>>());
  });
}
