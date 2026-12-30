import 'dart:ui' show PathMetric;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/design/ui/ui.dart';
import '../../../core/export/models/export_bundle.dart';
import '../../../core/export/oc_package_service.dart';
import '../../../providers/character_provider.dart';
import '../../../providers/database_provider.dart';
import '../../../providers/group_provider.dart';
import '../../../providers/lore_provider.dart';
import '../../../providers/relation_provider.dart';
import '../../../providers/story_provider.dart';
import '../../../providers/timeline_provider.dart';
import '../../../providers/world_provider.dart';

/// 3.0 Import share package dialog (`e3-06`～`e3-08`: 导入分享包).
class OcPackageImportDialog extends ConsumerStatefulWidget {
  final int? targetWorldId;
  final PackageInspectionResult? initialInspection;
  final String? initialFileName;
  final String? initialErrorMessage;
  final bool initialChecking;

  const OcPackageImportDialog({
    super.key,
    this.targetWorldId,
    this.initialInspection,
    this.initialFileName,
    this.initialErrorMessage,
    this.initialChecking = false,
  });

  static Future<void> show(BuildContext context, {int? targetWorldId}) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => OcPackageImportDialog(targetWorldId: targetWorldId),
    );
  }

  @override
  ConsumerState<OcPackageImportDialog> createState() =>
      _OcPackageImportDialogState();
}

class _OcPackageImportDialogState extends ConsumerState<OcPackageImportDialog> {
  String? _selectedFilePath;
  String? _displayFileName;
  PackageInspectionResult? _inspection;
  bool _isChecking = false;
  bool _isImporting = false;
  String? _errorMessage;
  ConflictPolicy _conflictPolicy = ConflictPolicy.renameCopy;

  @override
  void initState() {
    super.initState();
    _inspection = widget.initialInspection;
    _displayFileName = widget.initialFileName;
    _errorMessage = widget.initialErrorMessage;
    _isChecking = widget.initialChecking;
  }

  Future<void> _pickAndInspectFile() async {
    setState(() {
      _errorMessage = null;
    });

    try {
      final result = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['ocpkg', 'zip'],
        dialogTitle: '选择要导入的 .ocpkg 分享包',
      );

      final path = result?.path;
      if (path == null) {
        return;
      }

      if (mounted) {
        setState(() {
          _isChecking = true;
          _errorMessage = null;
        });
      }

      final service = ref.read(ocPackageServiceProvider);
      final inspection = await service.inspectPackage(
        path,
        targetWorldId: widget.targetWorldId,
      );

      if (mounted) {
        setState(() {
          _selectedFilePath = path;
          _displayFileName = p.basename(path);
          _inspection = inspection;
          _isChecking = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isChecking = false;
          _inspection = null;
          _errorMessage = e.toString();
        });
      }
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final targetWorldLocked =
        widget.targetWorldId != null &&
        (ref.watch(worldByIdProvider(widget.targetWorldId!)).value?.isLocked ??
            false);

    if (targetWorldLocked) {
      return UiDialog(
        title: '导入分享包',
        body: const UiEmptyState(
          title: '这个世界观已锁定',
          description: '请先解除锁定，再导入分享包。',
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 32),
        ),
        actions: [
          UiButton.primary(
            label: '关闭',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }

    if (_isChecking) {
      return const UiDialog(
        title: '导入分享包',
        locked: true,
        body: UiLoadingBar(label: '正在检查文件…'),
      );
    }

    if (_isImporting) {
      return const UiDialog(
        title: '正在导入',
        locked: true,
        body: UiLoadingBar(label: '正在导入分享包…'),
      );
    }

    if (_errorMessage != null) {
      return UiDialog(
        title: '导入分享包',
        body: const UiEmptyState(
          title: '这个文件打不开',
          description: '可能下载不完整，或者不是 OC Manager 的分享包。您的内容没有受到影响。',
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 36),
        ),
        actions: [
          UiButton.quiet(
            label: '关闭',
            onPressed: () => Navigator.of(context).pop(),
          ),
          UiButton.primary(
            label: '换一个文件',
            onPressed: () {
              setState(() => _errorMessage = null);
              _pickAndInspectFile();
            },
          ),
        ],
      );
    }

    if (_inspection != null) {
      return UiDialog(
        title: '导入分享包',
        body: _buildInspectionBody(context, _inspection!),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(context).pop(),
          ),
          UiButton.primary(label: '导入', onPressed: _handleImport),
        ],
      );
    }

    // Pick state (`e3-06`)
    return UiDialog(
      title: '导入分享包',
      body: _DashedPickButton(onPressed: _pickAndInspectFile),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildInspectionBody(
    BuildContext context,
    PackageInspectionResult ins,
  ) {
    final c = context.uiColors;
    final counts = ins.manifest.entityCounts;
    final fileName = _displayFileName ?? '${ins.manifest.title}.ocpkg';
    final sizeText = _formatFileSize(ins.fileSizeBytes);
    final hasConflict =
        ins.hasWorldConflict || ins.existingConflictedCharacters.isNotEmpty;

    final charCount = counts['characters'] ?? ins.characterNames.length;
    final relCount = counts['relations'] ?? 0;
    final eventCount = counts['timelineEvents'] ?? 0;
    final mediaCount = ins.mediaCount;

    final conflictHeading = ins.hasWorldConflict
        ? '您已经有同名的世界观，怎么处理？'
        : '您已经有同名的人物，怎么处理？';
    final keepBothSubtitle = ins.hasWorldConflict
        ? '导入的会另存为“${ins.manifest.title} (导入)”，推荐'
        : '同名人物会加上“(导入)”，原内容不动，推荐';

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final cols = maxW >= 420 ? 4 : (maxW >= 290 ? 3 : 2);
        const gap = 14.0;
        final itemWidth = (maxW - gap * (cols - 1)) / cols;

        final statItems = [
          (value: '$charCount', label: '个人物'),
          (value: '$relCount', label: '条关系'),
          (value: '$eventCount', label: '件事'),
          (value: '$mediaCount', label: '张图片'),
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              ins.manifest.title,
              style: AppUiType.sectionTitle(c).copyWith(fontSize: 17.5),
            ),
            const SizedBox(height: 2),
            Text(
              '$fileName，$sizeText',
              style: AppUiType.body(c, color: c.mute),
            ),
            const SizedBox(height: AppUiSpace.s16),
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final item in statItems)
                  SizedBox(
                    width: itemWidth > 0 ? itemWidth : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.value,
                          style: TextStyle(
                            fontSize: 32,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(item.label, style: AppUiType.body(c)),
                      ],
                    ),
                  ),
              ],
            ),
            if (hasConflict) ...[
              const SizedBox(height: AppUiSpace.s22),
              Text(conflictHeading, style: AppUiType.sectionTitle(c)),
              const SizedBox(height: AppUiSpace.s8),
              UiRadio<ConflictPolicy>(
                label: '都保留',
                subtitle: keepBothSubtitle,
                value: ConflictPolicy.renameCopy,
                groupValue: _conflictPolicy,
                onChanged: (v) => setState(() => _conflictPolicy = v),
              ),
              UiRadio<ConflictPolicy>(
                label: '跳过同名人物',
                subtitle: '保留自己的，只导入没有的',
                value: ConflictPolicy.skip,
                groupValue: _conflictPolicy,
                onChanged: (v) => setState(() => _conflictPolicy = v),
              ),
              UiRadio<ConflictPolicy>(
                label: '覆盖同名人物',
                subtitle: '用文件里的内容替换自己的',
                value: ConflictPolicy.overwrite,
                groupValue: _conflictPolicy,
                onChanged: (v) => setState(() => _conflictPolicy = v),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _handleImport() async {
    final path = _selectedFilePath;
    if (path == null) {
      Navigator.of(context).pop();
      return;
    }

    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _isImporting = true);

    try {
      final service = ref.read(ocPackageServiceProvider);
      final result = await service.importPackage(
        packagePath: path,
        conflictPolicy: _conflictPolicy,
        targetWorldId: widget.targetWorldId,
      );

      container.invalidate(worldsProvider);
      final targetId = widget.targetWorldId;
      if (targetId != null) {
        container.invalidate(worldByIdProvider(targetId));
        container.invalidate(charactersByWorldProvider(targetId));
        container.invalidate(groupsByWorldProvider(targetId));
        container.invalidate(unassignedCharactersByWorldProvider(targetId));
        container.invalidate(relationsByWorldProvider(targetId));
        container.invalidate(loreEntitiesByWorldProvider(targetId));
        container.invalidate(loreEntitiesByTypeProvider);
        container.invalidate(worldLoreRelationsProvider(targetId));
        container.invalidate(worldLoreEntityRelationsProvider(targetId));
        container.invalidate(worldTimelineEventsProvider(targetId));
        container.invalidate(canvasesByWorldProvider(targetId));
        container.invalidate(worksByWorldProvider(targetId));
      }

      if (mounted) {
        Navigator.of(context).pop();
        showUiToast(context, '已导入 ${result.importedCharacters} 个人物');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isImporting = false;
          _errorMessage = e.toString();
        });
      }
    }
  }
}

class _DashedPickButton extends StatefulWidget {
  final VoidCallback onPressed;

  const _DashedPickButton({required this.onPressed});

  @override
  State<_DashedPickButton> createState() => _DashedPickButtonState();
}

class _DashedPickButtonState extends State<_DashedPickButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      button: true,
      label: '选择 .ocpkg 文件，导入前会先让您看看里面有什么',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: UiFocusRing(
            show: _focused,
            borderRadius: 14,
            child: CustomPaint(
              painter: _DashedRRectPainter(
                color: c.edge,
                radius: 14,
                strokeWidth: 2,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _hovered ? c.fill : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 150),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 24,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        UiIcon(UiIconName.plus, size: 22, color: c.ink),
                        const SizedBox(height: 6),
                        Text(
                          '选择 .ocpkg 文件',
                          textAlign: TextAlign.center,
                          style: AppUiType.body(c, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '导入前会先让您看看里面有什么',
                          textAlign: TextAlign.center,
                          style: AppUiType.caption(c),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double strokeWidth;

  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);

    const dashLen = 6.0;
    const gapLen = 5.0;
    for (final PathMetric metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + dashLen).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += dashLen + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth;
}
