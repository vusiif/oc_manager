import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../../storage/image_storage_service.dart';
import '../design_tokens.dart';

/// Reusable character avatar widget supporting both local image files and fallback letter badge.
class OcAvatar extends StatefulWidget {
  final String? avatarPath;
  final String name;
  final String gender;
  final double size;
  final BoxShape shape;
  final double borderRadius;
  final bool isDraft;
  final bool solidFallback;

  /// Shown instead of the first letter when there is no image.
  final Widget? fallback;

  const OcAvatar({
    super.key,
    required this.avatarPath,
    required this.name,
    this.gender = '',
    this.size = 40.0,
    this.shape = BoxShape.circle,
    this.borderRadius = 8.0,
    this.isDraft = false,
    this.solidFallback = false,
    this.fallback,
  });

  @override
  State<OcAvatar> createState() => _OcAvatarState();
}

class _OcAvatarState extends State<OcAvatar> {
  File? _resolvedFile;

  @override
  void initState() {
    super.initState();
    _checkAvatarFile();
  }

  @override
  void didUpdateWidget(OcAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarPath != widget.avatarPath) {
      _resolvedFile = null;
      _checkAvatarFile();
    }
  }

  Future<void> _checkAvatarFile() async {
    final requestedPath = widget.avatarPath;
    if (requestedPath == null || requestedPath.trim().isEmpty) {
      if (mounted && widget.avatarPath == requestedPath) {
        setState(() => _resolvedFile = null);
      }
      return;
    }
    final file = await ImageStorageService.instance.resolveImageFile(
      requestedPath,
    );
    if (!mounted || widget.avatarPath != requestedPath) return;
    setState(() {
      _resolvedFile = file;
    });
  }

  Color _getGenderColor(String gender) {
    if (gender == '男') return AppColors.genderMale;
    if (gender == '女') return AppColors.genderFemale;
    if (gender.isNotEmpty) return AppColors.genderOther;
    return Colors.grey;
  }

  @override
  Widget build(BuildContext context) {
    final genderColor = _getGenderColor(widget.gender);
    final initial = widget.name.isNotEmpty ? widget.name[0] : '?';

    Widget child;

    if (_resolvedFile != null) {
      final pixelSize = (widget.size * 2).toInt().clamp(48, 512);
      child = Image.file(
        _resolvedFile!,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        // Portraits are taller than wide and the face is at the top. Setting
        // the height as well would squash them into a square.
        alignment: Alignment.topCenter,
        cacheWidth: pixelSize,
        errorBuilder: (context, error, stackTrace) =>
            _buildFallback(genderColor, initial),
      );
    } else {
      child = _buildFallback(genderColor, initial);
    }

    final clipped = widget.shape == BoxShape.circle
        ? ClipOval(
            child: SizedBox(
              width: widget.size,
              height: widget.size,
              child: child,
            ),
          )
        : ClipRRect(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            child: SizedBox(
              width: widget.size,
              height: widget.size,
              child: child,
            ),
          );

    return Semantics(
      image: true,
      excludeSemantics: true,
      label: widget.name.isNotEmpty ? '${widget.name} 头像' : '角色头像',
      child: clipped,
    );
  }

  Widget _buildFallback(Color genderColor, String initial) {
    if (widget.fallback != null) return widget.fallback!;
    if (widget.solidFallback) {
      final baseColor = widget.isDraft ? Colors.grey.shade500 : genderColor;
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              baseColor,
              Color.lerp(baseColor, Colors.black, 0.22) ?? baseColor,
            ],
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: widget.size * 0.44,
            fontWeight: FontWeight.bold,
            color: Colors.white,
            shadows: const [
              Shadow(
                color: Colors.black26,
                blurRadius: 2,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
      );
    }

    final bgColor = widget.isDraft
        ? Colors.grey.shade400
        : genderColor.withValues(alpha: 0.15);
    final textColor = widget.isDraft ? Colors.white : genderColor;

    return Container(
      width: widget.size,
      height: widget.size,
      color: bgColor,
      alignment: Alignment.center,
      child: Text(
        initial,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: widget.size * 0.42,
          fontWeight: FontWeight.bold,
          color: textColor,
        ),
      ),
    );
  }
}
