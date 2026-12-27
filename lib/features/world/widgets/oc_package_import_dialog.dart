import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// Modal dialog for importing an .ocpkg file with pre-inspection & conflict resolution
class OcPackageImportDialog extends ConsumerStatefulWidget {
  final int? targetWorldId;

  const OcPackageImportDialog({super.key, this.targetWorldId});

  static Future<void> show(BuildContext context, {int? targetWorldId}) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => OcPackageImportDialog(targetWorldId: targetWorldId),
    );
  }

  @override
  ConsumerState<OcPackageImportDialog> createState() =>
      _OcPackageImportDialogState();
}

class _OcPackageImportDialogState extends ConsumerState<OcPackageImportDialog> {
  String? _selectedFilePath;
  PackageInspectionResult? _inspection;
  bool _isLoading = false;
  bool _isImporting = false;
  bool _isTargetWorldLocked = false;
  String? _errorMessage;

  ConflictPolicy _conflictPolicy = ConflictPolicy.renameCopy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initAndPickFile();
    });
  }

  Future<void> _initAndPickFile() async {
    if (widget.targetWorldId != null) {
      try {
        final world = await ref.read(
          worldByIdProvider(widget.targetWorldId!).future,
        );
        if (!mounted) return;
        if (world.isLocked) {
          setState(() {
            _isTargetWorldLocked = true;
            _isLoading = false;
          });
          return;
        }
      } catch (_) {
        // Proceed if world lookup fails; import service will validate.
      }
    }
    if (!mounted) return;
    await _pickAndInspectFile();
  }

  Future<void> _pickAndInspectFile() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final result = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['ocpkg', 'zip'],
        dialogTitle: '选择要导入的 .ocpkg 数据包',
      );

      final path = result?.path;
      if (path == null) {
        if (mounted) {
          Navigator.of(context).pop();
        }
        return;
      }

      final service = ref.read(ocPackageServiceProvider);
      final inspection = await service.inspectPackage(
        path,
        targetWorldId: widget.targetWorldId,
      );

      if (mounted) {
        setState(() {
          _selectedFilePath = path;
          _inspection = inspection;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetWorldLocked =
        _isTargetWorldLocked ||
        (widget.targetWorldId != null &&
            (ref
                    .watch(worldByIdProvider(widget.targetWorldId!))
                    .value
                    ?.isLocked ??
                false));

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.unarchive,
                      color: Theme.of(context).colorScheme.primary,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '导入数据分享包 (.ocpkg)',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '安全解析外部数据包并合并至当前知识库',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _isImporting
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Content Area
              Expanded(
                child: targetWorldLocked
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 48,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              '目标世界观已开启只读防误改锁定，无法导入数据包。\n请先解除锁定后再尝试导入。',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    : _isLoading
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text('正在解析数据包与安全校验...'),
                          ],
                        ),
                      )
                    : _errorMessage != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline,
                              size: 48,
                              color: Colors.red,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '解析失败：$_errorMessage',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: _pickAndInspectFile,
                              child: const Text('重新选择文件'),
                            ),
                          ],
                        ),
                      )
                    : _inspection != null
                    ? _buildInspectionView()
                    : const SizedBox.shrink(),
              ),

              const SizedBox(height: 16),

              // Bottom Actions
              if (targetWorldLocked)
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('关闭'),
                    ),
                  ],
                )
              else if (!_isLoading &&
                  _errorMessage == null &&
                  _inspection != null)
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _isImporting
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: _isImporting ? null : _handleImport,
                      icon: _isImporting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.download_done),
                      label: Text(_isImporting ? '导入合并中...' : '开始安全导入'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInspectionView() {
    final ins = _inspection!;
    final counts = ins.manifest.entityCounts;
    final hasConflict =
        ins.existingConflictedCharacters.isNotEmpty || ins.hasWorldConflict;

    return ListView(
      children: [
        // Summary Card
        Card(
          elevation: 0,
          color: Theme.of(
            context,
          ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.inventory_2_outlined, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      ins.manifest.title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '版本 ${ins.manifest.version}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (ins.manifest.description != null &&
                    ins.manifest.description!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    ins.manifest.description!,
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
                const Divider(height: 24),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    _buildStatPill('收录角色', '${counts['characters'] ?? 0} 位'),
                    _buildStatPill(
                      '编年事件',
                      '${counts['timelineEvents'] ?? 0} 条',
                    ),
                    _buildStatPill('关系纽带', '${counts['relations'] ?? 0} 条'),
                    _buildStatPill('包含画廊/图片', '${ins.mediaCount} 个文件'),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Characters in package
        const Text(
          '包内角色一览',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: ins.characterNames.map((name) {
            final isConflicted = ins.existingConflictedCharacters.contains(
              name,
            );
            return Chip(
              avatar: isConflicted
                  ? const Icon(Icons.warning, size: 16, color: Colors.amber)
                  : const Icon(Icons.person, size: 16),
              label: Text(name),
              backgroundColor: isConflicted
                  ? Colors.amber.withValues(alpha: 0.15)
                  : null,
            );
          }).toList(),
        ),
        const SizedBox(height: 20),

        // Conflict Warning & Policy selection
        if (hasConflict) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: Colors.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    ins.existingConflictedCharacters.isNotEmpty &&
                            ins.hasWorldConflict
                        ? '检测到世界观同名冲突，且包内有 ${ins.existingConflictedCharacters.length} 位角色与当前数据库同名。请选择冲突解决策略：'
                        : ins.existingConflictedCharacters.isNotEmpty
                        ? '检测到包内有 ${ins.existingConflictedCharacters.length} 位角色与当前数据库同名。请选择冲突解决策略：'
                        : '检测到包内世界观与当前已有世界观同名。请选择冲突解决策略：',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        const Text(
          '冲突处理策略',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
        RadioGroup<ConflictPolicy>(
          groupValue: _conflictPolicy,
          onChanged: (v) {
            if (!_isImporting && v != null) {
              setState(() => _conflictPolicy = v);
            }
          },
          child: const Column(
            children: [
              RadioListTile<ConflictPolicy>(
                title: Text('自动创建副本 (推荐)'),
                subtitle: Text('为同名角色添加「(导入)」后缀，自动重映射所有关系与外键，原数据不受任何影响'),
                value: ConflictPolicy.renameCopy,
              ),
              RadioListTile<ConflictPolicy>(
                title: Text('覆盖已有记录'),
                subtitle: Text('若发现同名角色，直接更新其基础小传与设定内容'),
                value: ConflictPolicy.overwrite,
              ),
              RadioListTile<ConflictPolicy>(
                title: Text('跳过同名记录'),
                subtitle: Text('若已存在同名角色，直接忽略包内的对应角色，仅导入新增角色'),
                value: ConflictPolicy.skip,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatPill(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label：',
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        Text(
          value,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Future<void> _handleImport() async {
    if (_selectedFilePath == null) return;

    // Outlives this dialog, which may be closed before the import finishes.
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _isImporting = true);

    try {
      final service = ref.read(ocPackageServiceProvider);
      final result = await service.importPackage(
        packagePath: _selectedFilePath!,
        conflictPolicy: _conflictPolicy,
        targetWorldId: widget.targetWorldId,
      );

      // Invalidate all affected providers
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '导入成功！共导入 ${result.importedCharacters} 位角色、${result.importedGalleries} 张相册立绘、${result.importedTimelineEvents} 条大事件。',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isImporting = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导入失败：$e')));
      }
    }
  }
}
