import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive.dart';

/// Exception thrown when a ZIP archive violates security or resource limits.
class ZipSecurityException implements Exception {
  final String message;
  const ZipSecurityException(this.message);

  @override
  String toString() => 'ZipSecurityException: $message';
}

/// Discard-only [OutputStream] that counts decompressed bytes without buffering
/// the entry contents in RAM.
class CountingSinkOutputStream extends OutputStream {
  int _length = 0;

  CountingSinkOutputStream() : super(byteOrder: ByteOrder.littleEndian);

  @override
  int get length => _length;

  @override
  void clear() {
    _length = 0;
  }

  @override
  void flush() {}

  @override
  void writeByte(int value) {
    _length++;
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _length += length ?? bytes.length;
  }

  @override
  void writeStream(InputStream stream) {
    const chunkSize = 64 * 1024;
    while (!stream.isEOS) {
      final chunk = stream
          .readBytes(math.min(chunkSize, math.max(1, stream.length)))
          .toUint8List();
      if (chunk.isEmpty) break;
      writeBytes(chunk);
    }
  }

  @override
  void writeBackReference(int distance, int count) {
    _length += count;
  }

  @override
  Uint8List subset(int start, [int? end]) {
    throw UnsupportedError('CountingSinkOutputStream cannot be read back');
  }
}

/// [OutputStream] wrapper enforcing strict actual decompressed byte limits for
/// both a single entry and cumulative archive extraction.
class BoundedOutputStream extends OutputStream {
  final OutputStream _inner;
  final String entryName;
  final int maxSingleFileBytes;
  final int remainingTotalBytes;
  final String singleFileLimitMessage;
  final String totalLimitMessage;

  int writtenBytes = 0;
  String? violationMessage;

  BoundedOutputStream(
    this._inner, {
    required this.entryName,
    required this.maxSingleFileBytes,
    required this.remainingTotalBytes,
    required this.singleFileLimitMessage,
    required this.totalLimitMessage,
  }) : super(byteOrder: _inner.byteOrder);

  void _record(int count) {
    if (count < 0) {
      violationMessage = '安全拦截：检测到非法负字节计数 [$entryName]';
      throw ZipSecurityException(violationMessage!);
    }
    writtenBytes += count;
    if (writtenBytes > maxSingleFileBytes) {
      violationMessage = singleFileLimitMessage;
      throw ZipSecurityException(violationMessage!);
    }
    if (writtenBytes > remainingTotalBytes) {
      violationMessage = totalLimitMessage;
      throw ZipSecurityException(violationMessage!);
    }
  }

  @override
  int get length => _inner.length;

  @override
  bool get isOpen => _inner.isOpen;

  @override
  void open() => _inner.open();

  @override
  Future<void> close() => _inner.close();

  @override
  void closeSync() => _inner.closeSync();

  @override
  void clear() => _inner.clear();

  @override
  void flush() => _inner.flush();

  @override
  void writeByte(int value) {
    _record(1);
    _inner.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final count = length ?? bytes.length;
    _record(count);
    _inner.writeBytes(bytes, length: count);
  }

  @override
  void writeStream(InputStream stream) {
    const chunkSize = 64 * 1024;
    while (!stream.isEOS) {
      final chunk = stream
          .readBytes(math.min(chunkSize, math.max(1, stream.length)))
          .toUint8List();
      if (chunk.isEmpty) break;
      writeBytes(chunk);
    }
  }

  @override
  void writeBackReference(int distance, int count) {
    _record(count);
    _inner.writeBackReference(distance, count);
  }

  @override
  Uint8List subset(int start, [int? end]) => _inner.subset(start, end);
}

/// Streaming ZIP reader with strict symlink rejection, file count cap,
/// and actual decompressed byte limit tracking.
class SafeZipSession {
  final int maxFileCount;
  final int maxSingleFileBytes;
  final int maxTotalBytes;
  final String archiveLabel;

  int _totalDecompressedBytes = 0;

  SafeZipSession({
    required this.maxFileCount,
    required this.maxSingleFileBytes,
    required this.maxTotalBytes,
    this.archiveLabel = '压缩包',
  });

  int get totalDecompressedBytes => _totalDecompressedBytes;

  static bool isEntrySymbolicLink(ArchiveFile entry) {
    return entry.isSymbolicLink || (entry.mode & 0xf000) == 0xa000;
  }

  /// Opens [filePath] via [InputFileStream], decodes its ZIP directory with
  /// entry count and symlink guards, runs [action], and guarantees closing the
  /// underlying file stream in `finally`.
  ///
  /// Every entry's size and CRC32 are verified as it is read; damaged archives
  /// throw a [FormatException].
  Future<T> openAndRun<T>(
    String filePath,
    Future<T> Function(Archive archive) action,
  ) async {
    final inputStream = InputFileStream(filePath);
    try {
      _checkDirectory(inputStream);
      int seenEntries = 0;
      final archive = ZipDecoder().decodeStream(
        inputStream,
        // Without this, damaged entries are silently returned truncated or altered.
        verify: true,
        callback: (entry) {
          seenEntries++;
          if (seenEntries > maxFileCount) {
            throw ZipSecurityException(
              '$archiveLabel文件数量超出安全限制 ($seenEntries > $maxFileCount)',
            );
          }
          if (isEntrySymbolicLink(entry)) {
            throw ZipSecurityException(
              '安全拦截：$archiveLabel包含禁止的符号链接 [${entry.name}]',
            );
          }
          if (entry.size < 0 || entry.size > maxSingleFileBytes) {
            throw ZipSecurityException(_singleLimitMsg(entry.name));
          }
        },
      );

      // Re-verify all entries after decodeStream completes
      if (archive.files.length > maxFileCount) {
        throw ZipSecurityException(
          '$archiveLabel文件数量超出安全限制 (${archive.files.length} > $maxFileCount)',
        );
      }
      for (final f in archive.files) {
        if (isEntrySymbolicLink(f)) {
          throw ZipSecurityException('安全拦截：$archiveLabel包含禁止的符号链接 [${f.name}]');
        }
      }

      return await action(archive);
    } on ArchiveException catch (e) {
      throw FormatException('$archiveLabel已损坏或不完整，请换一份完整的文件重试（${e.message}）');
    } finally {
      await inputStream.close();
    }
  }

  /// Applies the limits to the entry list alone, without touching any content.
  ///
  /// [ZipDecoder] reads the target of a symbolic link into memory before it
  /// calls back, so links have to be rejected before it runs.
  void _checkDirectory(InputStream input) {
    final heldByteOrder = input.byteOrder;
    input.byteOrder = ByteOrder.littleEndian;
    try {
      var count = 0;
      final headers = ZipDirectory().headers(input, verify: true, files: false);
      for (final header in headers) {
        if (++count > maxFileCount) {
          throw ZipSecurityException(
            '$archiveLabel文件数量超出安全限制 ($count > $maxFileCount)',
          );
        }
        if ((header.externalFileAttributes >> 16) & 0xf000 == 0xa000) {
          throw ZipSecurityException(
            '安全拦截：$archiveLabel包含禁止的符号链接 [${header.filename}]',
          );
        }
        if (header.uncompressedSize < 0 ||
            header.uncompressedSize > maxSingleFileBytes) {
          throw ZipSecurityException(_singleLimitMsg(header.filename));
        }
      }
    } on RangeError {
      throw FormatException('$archiveLabel已损坏或不完整，请换一份完整的文件重试');
    } finally {
      input.byteOrder = heldByteOrder;
    }
  }

  /// Decompresses [entry] into memory while enforcing actual single-file and
  /// cumulative byte limits. Intended for bounded metadata/JSON entries.
  Uint8List readEntryBytes(ArchiveFile entry) {
    _assertNotSymlink(entry);
    final memOut = OutputMemoryStream();
    final bounded = _wrapBounded(entry, memOut);
    entry.writeContent(bounded, freeMemory: true);
    _finalizeBounded(bounded);
    return memOut.getBytes();
  }

  /// Streams [entry] directly to [destinationPath] on disk while enforcing
  /// actual single-file and cumulative byte limits.
  int extractEntryToFile(ArchiveFile entry, String destinationPath) {
    _assertNotSymlink(entry);
    final destFile = File(destinationPath);
    if (!destFile.parent.existsSync()) {
      destFile.parent.createSync(recursive: true);
    }
    final fileOut = OutputFileStream(destinationPath);
    final bounded = _wrapBounded(entry, fileOut);
    try {
      entry.writeContent(bounded, freeMemory: true);
      _finalizeBounded(bounded);
      return bounded.writtenBytes;
    } catch (_) {
      try {
        fileOut.closeSync();
      } catch (_) {}
      try {
        if (destFile.existsSync()) {
          destFile.deleteSync();
        }
      } catch (_) {}
      rethrow;
    } finally {
      try {
        fileOut.closeSync();
      } catch (_) {}
    }
  }

  /// Streams [entry] through a discard-only counting sink to verify its actual
  /// decompressed size against single-file and cumulative limits without
  /// holding the contents in RAM.
  int verifyEntryActualSize(ArchiveFile entry) {
    _assertNotSymlink(entry);
    if (entry.isDirectory) return 0;
    final sink = CountingSinkOutputStream();
    final bounded = _wrapBounded(entry, sink);
    entry.writeContent(bounded, freeMemory: true);
    _finalizeBounded(bounded);
    return bounded.writtenBytes;
  }

  void _assertNotSymlink(ArchiveFile entry) {
    if (isEntrySymbolicLink(entry)) {
      throw ZipSecurityException('安全拦截：$archiveLabel包含禁止的符号链接 [${entry.name}]');
    }
  }

  BoundedOutputStream _wrapBounded(ArchiveFile entry, OutputStream inner) {
    final remaining = maxTotalBytes - _totalDecompressedBytes;
    return BoundedOutputStream(
      inner,
      entryName: entry.name,
      maxSingleFileBytes: maxSingleFileBytes,
      remainingTotalBytes: remaining,
      singleFileLimitMessage: _singleLimitMsg(entry.name),
      totalLimitMessage: _totalLimitMsg(),
    );
  }

  void _finalizeBounded(BoundedOutputStream bounded) {
    if (bounded.violationMessage != null) {
      throw ZipSecurityException(bounded.violationMessage!);
    }
    _totalDecompressedBytes += bounded.writtenBytes;
    if (_totalDecompressedBytes > maxTotalBytes) {
      throw ZipSecurityException(_totalLimitMsg());
    }
  }

  String _singleLimitMsg(String entryName) {
    final maxMb = (maxSingleFileBytes / (1024 * 1024)).toStringAsFixed(0);
    return '$archiveLabel内单文件 [$entryName] 实际解压体积超出安全限制 (超过 $maxMb MB)';
  }

  String _totalLimitMsg() {
    final maxMb = (maxTotalBytes / (1024 * 1024)).toStringAsFixed(0);
    return '$archiveLabel解压总体积超出安全上限 (超过 $maxMb MB)';
  }
}
