import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/graph_document.dart';
import '../../domain/pedigree_gender_rules.dart';
import '../../domain/relation_constants.dart'
    show
        defaultRelationTypes,
        familyRelationTypes,
        genderbendRelationTypes,
        spouseRelationTypes;
import 'relation_quick_create_dialog.dart';

export 'relation_quick_create_dialog.dart'
    show QuickCreateRelationInput, showQuickCreateRelationDialog;

sealed class RelationEditDialogResult {
  const RelationEditDialogResult();
}

class RelationEditUpdated extends RelationEditDialogResult {
  final GraphEdgeData updated;
  const RelationEditUpdated(this.updated);
}

class RelationEditDeleted extends RelationEditDialogResult {
  const RelationEditDeleted();
}

/// Modal to edit an existing relation's type, directionality, orientation,
/// or note, or request deletion.
Future<RelationEditDialogResult?> showEditRelationDialog({
  required BuildContext context,
  required GraphEdgeData edge,
  required String fromName,
  required String toName,
  bool isFamilyMode = false,
  String fromGender = '',
  String toGender = '',
}) {
  return showDialog<RelationEditDialogResult>(
    context: context,
    builder: (_) => _EditRelationDialog(
      edge: edge,
      fromName: fromName,
      toName: toName,
      isFamilyMode: isFamilyMode,
      fromGender: fromGender,
      toGender: toGender,
    ),
  );
}

class _EditRelationDialog extends StatefulWidget {
  final GraphEdgeData edge;
  final String fromName;
  final String toName;
  final bool isFamilyMode;
  final String fromGender;
  final String toGender;

  const _EditRelationDialog({
    required this.edge,
    required this.fromName,
    required this.toName,
    required this.isFamilyMode,
    required this.fromGender,
    required this.toGender,
  });

  @override
  State<_EditRelationDialog> createState() => _EditRelationDialogState();
}

class _EditRelationDialogState extends State<_EditRelationDialog> {
  late final bool _isSelfLoop;
  late String _selectedType;
  late bool _isCustomType;
  late bool _isBidirectional;
  bool _reversed = false;
  late final TextEditingController _customController;
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _isSelfLoop = widget.edge.fromCharacterId == widget.edge.toCharacterId;
    final initialPresets = widget.isFamilyMode
        ? PedigreeGenderRules.allowedPedigreeRelationTypes(
            fromGender: widget.fromGender,
            toGender: widget.toGender,
            isSelfLoop: _isSelfLoop,
          )
        : defaultRelationTypes;
    final isPreset = initialPresets.contains(widget.edge.relationType);
    _selectedType = isPreset ? widget.edge.relationType : initialPresets.first;
    _isCustomType = !isPreset;
    _isBidirectional = widget.edge.isBidirectional;
    _customController = TextEditingController(
      text: isPreset ? '' : widget.edge.relationType,
    );
    _noteController = TextEditingController(text: widget.edge.note ?? '');
  }

  @override
  void dispose() {
    _customController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentFromGender = _reversed ? widget.toGender : widget.fromGender;
    final currentToGender = _reversed ? widget.fromGender : widget.toGender;
    final currentFromName = _reversed ? widget.toName : widget.fromName;
    final currentToName = _reversed ? widget.fromName : widget.toName;

    final allowedPresets = widget.isFamilyMode
        ? PedigreeGenderRules.allowedPedigreeRelationTypes(
            fromGender: currentFromGender,
            toGender: currentToGender,
            isSelfLoop: _isSelfLoop,
          )
        : defaultRelationTypes;

    // Preserve user intent instead of silently mutating selectedType to
    // allowedPresets.first (e.g. '亲子') when endpoints/genders do not match.
    final isPresetIncompatible =
        widget.isFamilyMode &&
        !_isCustomType &&
        !allowedPresets.contains(_selectedType);
    final displayPresets = <String>[
      ...allowedPresets,
      if (isPresetIncompatible) _selectedType,
    ];

    final effectiveType = _isCustomType
        ? _customController.text.trim()
        : _selectedType;
    final isFamilyType = familyRelationTypes.contains(effectiveType);

    final isDirectionGenderMismatch =
        widget.isFamilyMode &&
        !_isSelfLoop &&
        !_isBidirectional &&
        effectiveType.isNotEmpty &&
        PedigreeGenderRules.shouldSwapEndpointsForParentChild(
          fromGender: currentFromGender,
          toGender: currentToGender,
          relationType: effectiveType,
        );

    final hasGenderMismatch = isPresetIncompatible || isDirectionGenderMismatch;
    final blocksSaveForGenderMismatch =
        isPresetIncompatible || (!_isCustomType && isDirectionGenderMismatch);

    final suggestedParentChildType = widget.isFamilyMode
        ? PedigreeGenderRules.inferParentChildType(
            parentGender: currentFromGender,
            childGender: currentToGender,
          )
        : null;

    return AlertDialog(
      title: const Text('编辑关系'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RelationDirectionHeader(
              fromName: currentFromName,
              toName: currentToName,
              isSelfLoop: _isSelfLoop,
              isFamilyType: isFamilyType,
              isBidirectional: _isBidirectional,
              onReverse: () => setState(() => _reversed = !_reversed),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('关系类型', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final t in displayPresets)
                  ChoiceChip(
                    avatar: isPresetIncompatible && t == _selectedType
                        ? const Icon(
                            Icons.warning_amber_rounded,
                            size: 14,
                            color: AppColors.warning,
                          )
                        : null,
                    label: Text(t, style: const TextStyle(fontSize: 12)),
                    selected: !_isCustomType && _selectedType == t,
                    onSelected: (_) => setState(() {
                      _selectedType = t;
                      _isCustomType = false;
                      if (widget.isFamilyMode && allowedPresets.contains(t)) {
                        if (spouseRelationTypes.contains(t) ||
                            genderbendRelationTypes.contains(t)) {
                          _isBidirectional = true;
                        } else if (familyRelationTypes.contains(t)) {
                          _isBidirectional = false;
                          if (!_isSelfLoop &&
                              PedigreeGenderRules.shouldSwapEndpointsForParentChild(
                                fromGender: currentFromGender,
                                toGender: currentToGender,
                                relationType: t,
                              )) {
                            _reversed = !_reversed;
                          }
                        }
                      }
                    }),
                  ),
                ChoiceChip(
                  label: const Text('自定义', style: TextStyle(fontSize: 12)),
                  selected: _isCustomType,
                  onSelected: (_) => setState(() => _isCustomType = true),
                ),
              ],
            ),
            if (hasGenderMismatch) ...[
              const SizedBox(height: AppSpacing.sm),
              _RelationGenderMismatchBanner(
                selectedLabel: effectiveType,
                fromName: currentFromName,
                toName: currentToName,
                isPresetIncompatible: isPresetIncompatible,
                isCustomType: _isCustomType,
                suggestedType:
                    suggestedParentChildType != null &&
                        suggestedParentChildType != effectiveType &&
                        allowedPresets.contains(suggestedParentChildType)
                    ? suggestedParentChildType
                    : null,
                showNeutralFallback:
                    suggestedParentChildType != '亲子' &&
                    effectiveType != '亲子' &&
                    allowedPresets.contains('亲子'),
                onApplyPreset: (nextType) => setState(() {
                  _selectedType = nextType;
                  _isCustomType = false;
                  _isBidirectional = false;
                }),
                onConvertToCustom: !_isCustomType
                    ? () => setState(() {
                        _isCustomType = true;
                        _customController.text = _selectedType;
                      })
                    : null,
              ),
            ],
            if (_isCustomType) ...[
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _customController,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: '自定义关系名称'),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('双向关系'),
              value: _isBidirectional,
              onChanged: (v) => setState(() => _isBidirectional = v),
            ),
            if (isFamilyType) const FamilyBidirectionalHint(),
            TextField(
              controller: _noteController,
              maxLength: 200,
              decoration: const InputDecoration(labelText: '备注（可选）'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          onPressed: () async {
            final confirmed = await showDeleteRelationsConfirmDialog(
              context: context,
              count: 1,
              isFamilyGroup: false,
            );
            if (confirmed && context.mounted) {
              Navigator.pop(context, const RelationEditDeleted());
            }
          },
          child: const Text('删除'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: effectiveType.isEmpty || blocksSaveForGenderMismatch
              ? null
              : () {
                  final note = _noteController.text.trim();
                  Navigator.pop(
                    context,
                    RelationEditUpdated(
                      widget.edge.copyWith(
                        fromCharacterId: _reversed
                            ? widget.edge.toCharacterId
                            : widget.edge.fromCharacterId,
                        toCharacterId: _reversed
                            ? widget.edge.fromCharacterId
                            : widget.edge.toCharacterId,
                        relationType: effectiveType,
                        isBidirectional: _isBidirectional,
                        note: note.isEmpty ? null : note,
                        clearNote: note.isEmpty,
                      ),
                    ),
                  );
                },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _RelationGenderMismatchBanner extends StatelessWidget {
  final String selectedLabel;
  final String fromName;
  final String toName;
  final bool isPresetIncompatible;
  final bool isCustomType;
  final String? suggestedType;
  final bool showNeutralFallback;
  final ValueChanged<String> onApplyPreset;
  final VoidCallback? onConvertToCustom;

  const _RelationGenderMismatchBanner({
    required this.selectedLabel,
    required this.fromName,
    required this.toName,
    required this.isPresetIncompatible,
    required this.isCustomType,
    required this.suggestedType,
    required this.showNeutralFallback,
    required this.onApplyPreset,
    required this.onConvertToCustom,
  });

  @override
  Widget build(BuildContext context) {
    final message = isPresetIncompatible
        ? '当前预设关系「$selectedLabel」与双方性别不匹配，请重新选择有效关系类型，或转为自定义关系。'
        : isCustomType
        ? '提示：当前自定义关系「$selectedLabel」与方向及性别（$fromName → $toName）可能不匹配，请确认是否继续保存。'
        : '当前关系类型「$selectedLabel」与当前方向及性别（$fromName → $toName）不匹配，请重新选择有效关系类型、再次反转方向，或转为自定义关系。';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.14),
        borderRadius: AppRadius.radiusSm,
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 16,
                color: AppColors.warning,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          if (suggestedType != null ||
              showNeutralFallback ||
              onConvertToCustom != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                if (suggestedType != null)
                  ActionChip(
                    label: Text(
                      '改用「$suggestedType」',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () => onApplyPreset(suggestedType!),
                  ),
                if (showNeutralFallback)
                  ActionChip(
                    label: const Text('改用「亲子」', style: TextStyle(fontSize: 12)),
                    onPressed: () => onApplyPreset('亲子'),
                  ),
                if (onConvertToCustom != null)
                  ActionChip(
                    label: const Text('转为自定义', style: TextStyle(fontSize: 12)),
                    onPressed: onConvertToCustom,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Explicit confirmation before deleting real world-level relation rows.
Future<bool> showDeleteRelationsConfirmDialog({
  required BuildContext context,
  required int count,
  required bool isFamilyGroup,
}) async {
  final title = isFamilyGroup ? '删除整个家谱组？' : '删除人物关系？';
  final body = isFamilyGroup
      ? '将删除该家谱组包含的 $count 条亲子关系（影响当前世界观所有画布），删除后可通过撤销恢复。'
      : '将从当前世界观删除所选的 $count 条人物关系（影响所有画布），删除后可通过撤销恢复。';

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('确认删除'),
        ),
      ],
    ),
  );
  return confirmed == true;
}
