import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/core/storage/image_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempBaseDir;

  setUpAll(() {
    tempBaseDir = Directory.systemTemp.createTempSync('oc_security_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return tempBaseDir.path;
        });
  });

  tearDownAll(() {
    try {
      if (tempBaseDir.existsSync()) {
        tempBaseDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('ImageStorageService Security & Sandbox Tests', () {
    test('should reject path traversal attempts (e.g., ../../evil)', () async {
      final service = ImageStorageService.instance;

      final result1 = await service.resolveImageFile('../../secret.txt');
      expect(result1, isNull);

      final result2 = await service.resolveImageFile(
        'avatars/../../windows/system32/cmd.exe',
      );
      expect(result2, isNull);
    });

    test('should reject non-image absolute file reads', () async {
      final service = ImageStorageService.instance;

      // Create a temporary non-image text file outside sandbox
      final secretFile = File('${Directory.systemTemp.path}/leak_me.txt');
      secretFile.writeAsStringSync('sensitive data');

      try {
        final result = await service.resolveImageFile(secretFile.path);
        // Should be blocked because it has .txt extension and not a valid image
        expect(result, isNull);
      } finally {
        if (secretFile.existsSync()) secretFile.deleteSync();
      }
    });

    test('should allow valid image inside application sandbox', () async {
      final service = ImageStorageService.instance;
      final baseDir = await service.getBaseDir();
      final avatarsDir = await service.getAvatarsDir();
      final validImg = File('${avatarsDir.path}/test_avatar.png');
      validImg.writeAsStringSync('dummy_png_bytes');

      try {
        final resolved = await service.resolveImageFile(
          'avatars/test_avatar.png',
        );
        expect(resolved, isNotNull);
        expect(resolved!.existsSync(), isTrue);

        // Absolute path strictly inside baseCanonical remains supported
        final resolvedAbs = await service.resolveImageFile(validImg.path);
        expect(resolvedAbs, isNotNull);
        expect(resolvedAbs!.existsSync(), isTrue);

        final resolvedSync = ImageStorageService.tryResolveSync(
          validImg.path,
          baseDir.path,
        );
        expect(resolvedSync, isNotNull);
      } finally {
        if (validImg.existsSync()) validImg.deleteSync();
      }
    });

    test(
      'C2: should reject external absolute image paths in resolve, tryResolveSync, and deleteImage',
      () async {
        final service = ImageStorageService.instance;
        final baseDir = await service.getBaseDir();

        final externalDir = Directory.systemTemp.createTempSync(
          'oc_external_img_',
        );
        final externalImg = File('${externalDir.path}/outside_secret.png');
        externalImg.writeAsBytesSync([137, 80, 78, 71, 13, 10, 26, 10]);

        try {
          expect(await service.resolveImageFile(externalImg.path), isNull);
          expect(
            ImageStorageService.tryResolveSync(externalImg.path, baseDir.path),
            isNull,
          );
          expect(
            ImageStorageService.tryResolveSync(externalImg.path, null),
            isNull,
          );
          expect(await service.deleteImage(externalImg.path), isFalse);
          expect(
            externalImg.existsSync(),
            isTrue,
            reason: 'External image file must never be deleted',
          );
        } finally {
          if (externalDir.existsSync()) {
            externalDir.deleteSync(recursive: true);
          }
        }
      },
    );

    test(
      'C2: should reject Windows UNC paths without resolving or deleting',
      () async {
        final service = ImageStorageService.instance;
        final baseDir = await service.getBaseDir();

        const uncPaths = [
          r'\\attacker-host\share\leak.png',
          '//attacker-host/share/leak.jpg',
          r'\\127.0.0.1\c$\Windows\win.png',
        ];

        for (final unc in uncPaths) {
          expect(await service.resolveImageFile(unc), isNull);
          expect(ImageStorageService.tryResolveSync(unc, baseDir.path), isNull);
          expect(ImageStorageService.tryResolveSync(unc, null), isNull);
          expect(await service.deleteImage(unc), isFalse);
        }
      },
    );

    test(
      'R2: rapid saves within the same millisecond must generate unique collision-free filenames',
      () async {
        final service = ImageStorageService.instance;
        final sourceFiles = <File>[];
        final savedAvatarPaths = <String>[];
        final savedGalleryPaths = <String>[];

        try {
          for (int i = 0; i < 15; i++) {
            final src = File('${tempBaseDir.path}/rapid_$i.png');
            src.writeAsStringSync('payload_$i');
            sourceFiles.add(src);
          }

          for (int i = 0; i < sourceFiles.length; i++) {
            savedAvatarPaths.add(
              await service.saveAvatarImage(
                sourcePath: sourceFiles[i].path,
                characterId: 42,
              ),
            );
            savedGalleryPaths.add(
              await service.saveGalleryImage(
                sourcePath: sourceFiles[i].path,
                characterId: 42,
              ),
            );
          }

          expect(savedAvatarPaths.toSet().length, equals(sourceFiles.length));
          expect(savedGalleryPaths.toSet().length, equals(sourceFiles.length));

          for (int i = 0; i < sourceFiles.length; i++) {
            final avatarFile = await service.resolveImageFile(
              savedAvatarPaths[i],
            );
            final galleryFile = await service.resolveImageFile(
              savedGalleryPaths[i],
            );
            expect(avatarFile, isNotNull);
            expect(galleryFile, isNotNull);
            expect(avatarFile!.readAsStringSync(), equals('payload_$i'));
            expect(galleryFile!.readAsStringSync(), equals('payload_$i'));
          }
        } finally {
          for (final p in [...savedAvatarPaths, ...savedGalleryPaths]) {
            await service.deleteImage(p);
          }
          for (final f in sourceFiles) {
            if (f.existsSync()) f.deleteSync();
          }
        }
      },
    );
  });
}
