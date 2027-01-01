import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;

import 'avatar_look.dart';
import 'avatar_painter.dart';

const _keyword = 'oc-avatar';
const _signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// The signature and the header chunk, which always comes first.
const _headerLength = 8 + 25;

/// Draws [look] as a 960x1200 PNG. The choices are kept inside the file as a
/// text chunk, so the avatar can be changed later without storing anything
/// else; to every other program it is an ordinary picture.
Future<Uint8List> renderAvatarPng(AvatarLook look) async {
  final size = avatarCanvasSize * 8;
  final recorder = ui.PictureRecorder();
  paintAvatar(ui.Canvas(recorder), size, look);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(
      size.width.round(),
      size.height.round(),
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('PNG encoding failed');
      final png = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      return (BytesBuilder(copy: false)
            ..add(Uint8List.sublistView(png, 0, _headerLength))
            ..add(_textChunk(look.encode()))
            ..add(Uint8List.sublistView(png, _headerLength)))
          .takeBytes();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Uint8List _textChunk(String text) {
  final body = latin1.encode('tEXt$_keyword\x00$text');
  final chunk = Uint8List(body.length + 8);
  ByteData.sublistView(chunk)
    ..setUint32(0, body.length - 4)
    ..setUint32(body.length + 4, getCrc32(body));
  chunk.setAll(4, body);
  return chunk;
}

/// The look kept in a picture made by [renderAvatarPng]; null for any other
/// picture.
Future<AvatarLook?> readAvatarLook(File file) async {
  final bytes = BytesBuilder(copy: false);
  try {
    await file.openRead(0, 4096).forEach(bytes.add);
  } on FileSystemException {
    return null;
  }
  return readAvatarLookFromBytes(bytes.takeBytes());
}

AvatarLook? readAvatarLookFromBytes(Uint8List bytes) {
  const start = _headerLength + 8;
  if (bytes.length < start) return null;
  for (var i = 0; i < _signature.length; i++) {
    if (bytes[i] != _signature[i]) return null;
  }
  final length = ByteData.sublistView(bytes).getUint32(_headerLength);
  if (length > bytes.length - start) return null;
  final type = latin1.decode(
    Uint8List.sublistView(bytes, _headerLength + 4, start),
  );
  final text = latin1.decode(
    Uint8List.sublistView(bytes, start, start + length),
  );
  if (type != 'tEXt' || !text.startsWith('$_keyword\x00')) return null;
  return AvatarLook.tryDecode(text.substring(_keyword.length + 1));
}
