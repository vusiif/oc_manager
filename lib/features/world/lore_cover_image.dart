import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../../core/storage/image_storage_service.dart';

class LoreCoverImage extends StatefulWidget {
  final String? imagePath;
  final BoxFit fit;
  final Widget? fallback;
  final int? cacheWidth;
  final int? cacheHeight;

  const LoreCoverImage({
    super.key,
    required this.imagePath,
    this.fit = BoxFit.cover,
    this.fallback,
    this.cacheWidth,
    this.cacheHeight,
  });

  @override
  State<LoreCoverImage> createState() => _LoreCoverImageState();
}

class _LoreCoverImageState extends State<LoreCoverImage> {
  File? _file;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  @override
  void didUpdateWidget(LoreCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imagePath != widget.imagePath) {
      _file = null;
      _loading = true;
      _loadFile();
    }
  }

  Future<void> _loadFile() async {
    final requestedPath = widget.imagePath;
    if (requestedPath == null || requestedPath.trim().isEmpty) {
      if (mounted && widget.imagePath == requestedPath) {
        setState(() {
          _file = null;
          _loading = false;
        });
      }
      return;
    }

    final file = await ImageStorageService.instance.resolveImageFile(
      requestedPath,
    );
    final exists = file != null && await file.exists();
    if (!mounted || widget.imagePath != requestedPath) return;
    setState(() {
      _file = exists ? file : null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox();
    }
    if (_file != null) {
      return Image.file(
        _file!,
        fit: widget.fit,
        cacheWidth: widget.cacheWidth ?? 512,
        cacheHeight: widget.cacheHeight,
        errorBuilder: (context, error, stackTrace) =>
            widget.fallback ?? const SizedBox(),
      );
    }
    return widget.fallback ?? const SizedBox();
  }
}
