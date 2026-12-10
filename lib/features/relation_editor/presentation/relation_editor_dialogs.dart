import 'package:flutter/material.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../analysis/pedigree_analyzer.dart';
import '../analysis/relation_advanced_analysis.dart' show AutoLayoutMode;
import '../domain/pedigree_gender_rules.dart';
import '../domain/relation_constants.dart'
    show
        defaultRelationTypes,
        familyRelationTypes,
        genderbendRelationTypes,
        relationGenderIcon,
        spouseRelationTypes;
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../export/scene_exporter.dart';

typedef CanvasNameDialogInput = ({String name, String? description});

enum ExportFormat {
  png('PNG 图像'),
  svg('SVG 矢量图');

  final String label;
  const ExportFormat(this.label);
}

typedef ExportDialogResult = ({
  ExportFormat format,
  ExportScope scope,
  bool includeBackground,
});

typedef QuickCreateRelationInput = ({
  String relationType,
  bool isBidirectional,
  String? note,
  bool reversed,
});

typedef CreateFamilyGroupInput = ({
  List<int> parentIds,
  List<int> childIds,
  String? note,
  bool alsoCreateSpouse,
  bool allowSelfLoop,
});

typedef CreateGenderbendInput = ({
  String name,
  String targetGender,
  bool copyAvatar,
});

typedef CreateSelfLoopInput = ({String relationType, String? note});

enum RelativeRoleKind {
  parents('父母', '添加父母'),
  spouse('配偶', '添加配偶'),
  children('子女', '添加子女');

  final String shortLabel;
  final String dialogActionTitle;
  const RelativeRoleKind(this.shortLabel, this.dialogActionTitle);
}

typedef QuickAddRelativeResult = ({
  List<int> selectedExistingIds,
  ({String name, String gender})? newCharacter,
  List<int> coParentIds,
  bool alsoCreateSpouse,
  bool allowSelfLoop,
  String? note,
});

typedef QuickAddSpouseInput = ({
  int spouseId,
  String relationType,
  String? note,
});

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

/// Quick modal to confirm relation type, directionality, and optional note
/// right after connecting two character nodes on the canvas.
Future<QuickCreateRelationInput?> showQuickCreateRelationDialog({
  required BuildContext context,
  required String fromName,
  required String toName,
  String fromGender = '',
  String toGender = '',
  bool isSelfLoop = false,
  bool isFamilyMode = false,
}) async {
  if (isFamilyMode) {
    final naturalOptions = PedigreeGenderRules.buildNaturalRelationOptions(
      fromName: fromName,
      toName: toName,
      fromGender: fromGender,
      toGender: toGender,
      isSelfLoop: isSelfLoop,
    );
    String selectedType = naturalOptions.first.relationType;
    bool reversed = false;
    bool isBidirectional = false;
    final customController = TextEditingController();
    final noteController = TextEditingController();

    final result = await showDialog<QuickCreateRelationInput>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final effectiveType = customController.text.trim().isNotEmpty
              ? customController.text.trim()
              : selectedType;
          final curFrom = reversed ? toName : fromName;
          final curTo = reversed ? fromName : toName;

          return AlertDialog(
            title: const Text('选择他们之间的关系'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '点击下方任意一项即可立即建立关系',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    for (final opt in naturalOptions)
                      Card(
                        margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.radiusMd,
                          side: BorderSide(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.lightBorder,
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: AppRadius.radiusMd,
                          ),
                          title: Text(
                            opt.title,
                            style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            opt.subtitle,
                            style: Theme.of(ctx).textTheme.labelSmall,
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.brand.withValues(alpha: 0.12),
                              borderRadius: AppRadius.radiusSm,
                            ),
                            child: Text(
                              opt.badge,
                              style: Theme.of(ctx).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.brand,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                          onTap: () => Navigator.pop(ctx, (
                            relationType: opt.relationType,
                            isBidirectional: opt.isBidirectional,
                            note: null,
                            reversed: opt.reversed,
                          )),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.xs),
                    Theme(
                      data: Theme.of(
                        ctx,
                      ).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        initiallyExpanded: false,
                        title: Text(
                          '自定义称谓或添加备注',
                          style: Theme.of(ctx).textTheme.labelLarge,
                        ),
                        children: [
                          if (!isSelfLoop)
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    isBidirectional
                                        ? '$curFrom ↔ $curTo'
                                        : '父母：$curFrom → 子女：$curTo',
                                    style: Theme.of(ctx).textTheme.bodySmall,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () =>
                                      setState(() => reversed = !reversed),
                                  icon: const Icon(Icons.swap_horiz, size: 16),
                                  label: const Text('反转方向'),
                                ),
                              ],
                            ),
                          TextField(
                            controller: customController,
                            maxLength: 50,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: '自定义关系名称（可选）',
                              hintText: '如：养父子、义母女、契约绑定…',
                              isDense: true,
                            ),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text('双向关系'),
                            value: isBidirectional,
                            onChanged: (v) =>
                                setState(() => isBidirectional = v),
                          ),
                          TextField(
                            controller: noteController,
                            maxLength: 200,
                            decoration: const InputDecoration(
                              labelText: '备注（可选）',
                              hintText: '补充背景或羁绊说明',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: effectiveType.isEmpty
                                  ? null
                                  : () {
                                      final note = noteController.text.trim();
                                      Navigator.pop(ctx, (
                                        relationType: effectiveType,
                                        isBidirectional: isBidirectional,
                                        note: note.isEmpty ? null : note,
                                        reversed: reversed,
                                      ));
                                    },
                              child: const Text('创建自定义关系'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
            ],
          );
        },
      ),
    );

    customController.dispose();
    noteController.dispose();
    return result;
  }

  final presetTypes = defaultRelationTypes;
  String selectedType = presetTypes.first;
  bool isCustomType = false;
  bool reversed = false;
  bool isBidirectional = true;
  final customController = TextEditingController();
  final noteController = TextEditingController();

  bool autoDisabledBidirectionalForFamily = false;

  final result = await showDialog<QuickCreateRelationInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final effectiveType = isCustomType
            ? customController.text.trim()
            : selectedType;
        final isFamilyType = familyRelationTypes.contains(effectiveType);
        final currentFromName = reversed ? toName : fromName;
        final currentToName = reversed ? fromName : toName;
        final headerText = isSelfLoop
            ? '$fromName ↻ $fromName（自回环）'
            : (isFamilyType && !isBidirectional
                  ? '父母：$currentFromName → 子女：$currentToName'
                  : '$currentFromName ${isBidirectional ? "↔" : "→"} $currentToName');

        return AlertDialog(
          title: const Text('创建人物关系'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        headerText,
                        style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                          color: AppColors.brand,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!isSelfLoop)
                      TextButton.icon(
                        onPressed: () => setState(() => reversed = !reversed),
                        icon: const Icon(Icons.swap_horiz, size: 18),
                        label: const Text('反转方向'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text('关系类型', style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final t in presetTypes)
                      ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: !isCustomType && selectedType == t,
                        onSelected: (_) => setState(() {
                          selectedType = t;
                          isCustomType = false;
                          if (familyRelationTypes.contains(t)) {
                            isBidirectional = false;
                          }
                        }),
                      ),
                    ChoiceChip(
                      label: const Text('自定义', style: TextStyle(fontSize: 12)),
                      selected: isCustomType,
                      onSelected: (_) => setState(() => isCustomType = true),
                    ),
                  ],
                ),
                if (isCustomType) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: customController,
                    maxLength: 50,
                    onChanged: (val) => setState(() {
                      final trimmed = val.trim();
                      if (familyRelationTypes.contains(trimmed) &&
                          !autoDisabledBidirectionalForFamily) {
                        isBidirectional = false;
                        autoDisabledBidirectionalForFamily = true;
                      }
                    }),
                    decoration: const InputDecoration(
                      labelText: '自定义关系名称',
                      hintText: '如：宿敌、同门、契约者',
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('双向关系'),
                  subtitle: Text(
                    isBidirectional
                        ? '双方互为该关系'
                        : '仅 $currentFromName 单向指向 $currentToName',
                  ),
                  value: isBidirectional,
                  onChanged: (v) => setState(() => isBidirectional = v),
                ),
                if (isFamilyType) ...[
                  Text(
                    '提示：亲子/家谱类关系建议关闭“双向关系”，箭头方向表示 父母 → 子女',
                    style: Theme.of(
                      ctx,
                    ).textTheme.bodySmall?.copyWith(color: AppColors.warning),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                TextField(
                  controller: noteController,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: '备注（可选）',
                    hintText: '补充背景或羁绊说明',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: effectiveType.isEmpty
                  ? null
                  : () {
                      final note = noteController.text.trim();
                      Navigator.pop(ctx, (
                        relationType: effectiveType,
                        isBidirectional: isBidirectional,
                        note: note.isEmpty ? null : note,
                        reversed: reversed,
                      ));
                    },
              child: const Text('创建'),
            ),
          ],
        );
      },
    ),
  );

  customController.dispose();
  noteController.dispose();
  return result;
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
}) async {
  final isSelfLoop = edge.fromCharacterId == edge.toCharacterId;
  final initialPresets = isFamilyMode
      ? PedigreeGenderRules.allowedPedigreeRelationTypes(
          fromGender: fromGender,
          toGender: toGender,
          isSelfLoop: isSelfLoop,
        )
      : defaultRelationTypes;
  final isPreset = initialPresets.contains(edge.relationType);
  String selectedType = isPreset ? edge.relationType : initialPresets.first;
  bool isCustomType = !isPreset;
  bool isBidirectional = edge.isBidirectional;
  bool reversed = false;
  final customController = TextEditingController(
    text: isPreset ? '' : edge.relationType,
  );
  final noteController = TextEditingController(text: edge.note ?? '');

  final result = await showDialog<RelationEditDialogResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final currentFromGender = reversed ? toGender : fromGender;
        final currentToGender = reversed ? fromGender : toGender;
        final activePresets = isFamilyMode
            ? PedigreeGenderRules.allowedPedigreeRelationTypes(
                fromGender: currentFromGender,
                toGender: currentToGender,
                isSelfLoop: isSelfLoop,
                currentType: isCustomType ? null : selectedType,
                includeCurrentType: false,
              )
            : defaultRelationTypes;
        if (!isCustomType && !activePresets.contains(selectedType)) {
          selectedType = activePresets.first;
        }
        final effectiveType = isCustomType
            ? customController.text.trim()
            : selectedType;
        final isFamilyType = familyRelationTypes.contains(effectiveType);
        final currentFromName = reversed ? toName : fromName;
        final currentToName = reversed ? fromName : toName;

        return AlertDialog(
          title: const Text('编辑关系'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isSelfLoop
                            ? '$currentFromName ↻ $currentToName（自回环）'
                            : (isFamilyType && !isBidirectional
                                  ? '父母：$currentFromName → 子女：$currentToName'
                                  : '$currentFromName ${isBidirectional ? "↔" : "→"} $currentToName'),
                        style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                          color: AppColors.brand,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!isSelfLoop)
                      TextButton.icon(
                        onPressed: () => setState(() => reversed = !reversed),
                        icon: const Icon(Icons.swap_horiz, size: 18),
                        label: const Text('反转方向'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text('关系类型', style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final t in activePresets)
                      ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: !isCustomType && selectedType == t,
                        onSelected: (_) => setState(() {
                          selectedType = t;
                          isCustomType = false;
                          if (isFamilyMode) {
                            if (spouseRelationTypes.contains(t) ||
                                genderbendRelationTypes.contains(t)) {
                              isBidirectional = true;
                            } else if (familyRelationTypes.contains(t)) {
                              isBidirectional = false;
                              if (!isSelfLoop &&
                                  PedigreeGenderRules.shouldSwapEndpointsForParentChild(
                                    fromGender: currentFromGender,
                                    toGender: currentToGender,
                                    relationType: t,
                                  )) {
                                reversed = !reversed;
                              }
                            }
                          }
                        }),
                      ),
                    ChoiceChip(
                      label: const Text('自定义', style: TextStyle(fontSize: 12)),
                      selected: isCustomType,
                      onSelected: (_) => setState(() => isCustomType = true),
                    ),
                  ],
                ),
                if (isCustomType) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: customController,
                    maxLength: 50,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: '自定义关系名称'),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('双向关系'),
                  value: isBidirectional,
                  onChanged: (v) => setState(() => isBidirectional = v),
                ),
                if (isFamilyType) ...[
                  Text(
                    '提示：亲子/家谱类关系建议关闭“双向关系”，箭头方向表示 父母 → 子女',
                    style: Theme.of(
                      ctx,
                    ).textTheme.bodySmall?.copyWith(color: AppColors.warning),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                TextField(
                  controller: noteController,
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
                  context: ctx,
                  count: 1,
                  isFamilyGroup: false,
                );
                if (confirmed && ctx.mounted) {
                  Navigator.pop(ctx, const RelationEditDeleted());
                }
              },
              child: const Text('删除'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: effectiveType.isEmpty
                  ? null
                  : () {
                      final note = noteController.text.trim();
                      Navigator.pop(
                        ctx,
                        RelationEditUpdated(
                          edge.copyWith(
                            fromCharacterId: reversed
                                ? edge.toCharacterId
                                : edge.fromCharacterId,
                            toCharacterId: reversed
                                ? edge.fromCharacterId
                                : edge.toCharacterId,
                            relationType: effectiveType,
                            isBidirectional: isBidirectional,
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
      },
    ),
  );

  customController.dispose();
  noteController.dispose();
  return result;
}

/// Modal to create a multi-parent / multi-child family pedigree group,
/// supporting consanguineous unions, genderbend self-unions, and causal/self loops.
Future<CreateFamilyGroupInput?> showCreateFamilyGroupDialog({
  required BuildContext context,
  required List<Character> characters,
  List<GraphEdgeData> existingEdges = const [],
  List<int>? lockedParentIds,
  List<int>? lockedChildIds,
  List<int>? initialParentIds,
  String? title,
}) async {
  final lockedParents = (lockedParentIds ?? const <int>[]).toSet();
  final lockedChildren = (lockedChildIds ?? const <int>[]).toSet();
  final parentIds = <int>{...lockedParents, ...?initialParentIds}
    ..removeAll(lockedChildren);
  final childIds = <int>{...lockedChildren}..removeAll(parentIds);
  bool allowSelfLoop = false;
  bool alsoCreateSpouse = true;
  bool userTouchedSpouseCheckbox = false;
  final searchController = TextEditingController();
  final noteController = TextEditingController();
  final disambiguatedNames = PedigreeGenderRules.buildDisambiguatedNameMap(
    characters,
  );
  final nameCounts = <String, int>{};
  for (final c in characters) {
    final k = c.name.trim();
    nameCounts[k] = (nameCounts[k] ?? 0) + 1;
  }

  final baselineAnalysis = existingEdges.isEmpty
      ? null
      : PedigreeAnalyzer.analyze(
          characterIds: [for (final c in characters) c.id],
          edges: existingEdges,
        );

  bool hasExistingSpouseBetween(int a, int b) {
    for (final e in existingEdges) {
      if (!e.isSpouseEdge) continue;
      if ((e.fromCharacterId == a && e.toCharacterId == b) ||
          (e.fromCharacterId == b && e.toCharacterId == a)) {
        return true;
      }
    }
    return false;
  }

  final result = await showDialog<CreateFamilyGroupInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final query = searchController.text.trim().toLowerCase();
        final visibleChars = query.isEmpty
            ? characters
            : characters
                  .where((c) => c.name.toLowerCase().contains(query))
                  .toList(growable: false);
        final canSubmit = parentIds.isNotEmpty && childIds.isNotEmpty;

        int? pairA;
        int? pairB;
        if (parentIds.length == 2) {
          final sortedP = parentIds.toList()..sort();
          pairA = sortedP[0];
          pairB = sortedP[1];
        }
        final needSpouseOffer =
            pairA != null &&
            pairB != null &&
            !hasExistingSpouseBetween(pairA, pairB);
        final isDirectLinealPair =
            pairA != null &&
            pairB != null &&
            baselineAnalysis != null &&
            ((baselineAnalysis.ancestorsOf[pairA]?.contains(pairB) ?? false) ||
                (baselineAnalysis.ancestorsOf[pairB]?.contains(pairA) ??
                    false));
        if (!userTouchedSpouseCheckbox && pairA != null && pairB != null) {
          alsoCreateSpouse = !isDirectLinealPair;
        }

        // Compute live pedigree classification tags for the current unit draft.
        final previewBadges = <String>[];
        if (parentIds.isNotEmpty && childIds.isNotEmpty) {
          final hasSelfOverlap = parentIds.intersection(childIds).isNotEmpty;
          final syntheticEdges = <GraphEdgeData>[
            ...existingEdges,
            for (final pid in parentIds)
              for (final cid in childIds)
                GraphEdgeData(
                  relationId: -10000 - pid * 100 - cid,
                  fromCharacterId: pid,
                  toCharacterId: cid,
                  relationType: '亲子',
                  isBidirectional: false,
                  relationGroupId: 'family_preview',
                ),
            if (needSpouseOffer && alsoCreateSpouse)
              GraphEdgeData(
                relationId: -99999,
                fromCharacterId: pairA,
                toCharacterId: pairB,
                relationType: '配偶',
                isBidirectional: true,
              ),
          ];
          final previewAnalysis = PedigreeAnalyzer.analyze(
            characterIds: [for (final c in characters) c.id],
            edges: syntheticEdges,
          );
          final sortedP = parentIds.toList()..sort();
          final uKey = PedigreeAnalyzer.parentKeyFor(sortedP);
          final uKind = previewAnalysis.unionKindByParentKey[uKey];
          final isGbSelf = previewAnalysis.unions.any(
            (u) => u.unionKey == uKey && u.isGenderbendSelf,
          );

          if (isGbSelf) previewBadges.add('性转自交');
          if (uKind == PedigreeUnionKind.sameGenConsanguineous && !isGbSelf) {
            previewBadges.add('同代近亲结合');
          }
          if (uKind == PedigreeUnionKind.crossGeneration) {
            previewBadges.add('跨代结合（自动分身排布）');
          }
          if (hasSelfOverlap ||
              previewAnalysis.cyclicEdgeCount >
                  (baselineAnalysis?.cyclicEdgeCount ?? 0)) {
            previewBadges.add('因果闭环 / 自繁衍（自动分身排布）');
          }
        }

        return AlertDialog(
          title: Text(title ?? '添加家谱亲子关系'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (characters.length > 8) ...[
                    TextField(
                      controller: searchController,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: '搜索角色姓名...',
                        isDense: true,
                        prefixIcon: Icon(Icons.search, size: 18),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  Text(
                    '父母（可多选，至少 1 位）',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final c in visibleChars)
                        if (allowSelfLoop || !lockedChildren.contains(c.id))
                          FilterChip(
                            avatar: relationGenderIcon(c.gender),
                            label: Text(
                              PedigreeGenderRules.formatCharacterChipLabel(
                                c,
                                isDuplicateName:
                                    (nameCounts[c.name.trim()] ?? 0) > 1,
                              ),
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: parentIds.contains(c.id),
                            onSelected: lockedParents.contains(c.id)
                                ? null
                                : (selected) => setState(() {
                                    if (selected) {
                                      parentIds.add(c.id);
                                      if (!allowSelfLoop) {
                                        childIds.remove(c.id);
                                      }
                                    } else {
                                      parentIds.remove(c.id);
                                    }
                                  }),
                          ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    '子女（可多选，至少 1 位）',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final c in visibleChars)
                        if (allowSelfLoop || !lockedParents.contains(c.id))
                          FilterChip(
                            avatar: relationGenderIcon(c.gender),
                            label: Text(
                              PedigreeGenderRules.formatCharacterChipLabel(
                                c,
                                isDuplicateName:
                                    (nameCounts[c.name.trim()] ?? 0) > 1,
                              ),
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: childIds.contains(c.id),
                            onSelected: lockedChildren.contains(c.id)
                                ? null
                                : (selected) => setState(() {
                                    if (selected) {
                                      childIds.add(c.id);
                                      if (!allowSelfLoop) {
                                        parentIds.remove(c.id);
                                      }
                                    } else {
                                      childIds.remove(c.id);
                                    }
                                  }),
                          ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('允许自回环（亲代同时作为子代）'),
                    subtitle: const Text('适用于自繁衍、性转自交生出自己或因果闭环设定'),
                    value: allowSelfLoop,
                    onChanged: (v) => setState(() {
                      allowSelfLoop = v;
                      if (!v) {
                        if (lockedChildren.isNotEmpty) {
                          parentIds.removeAll(lockedChildren);
                        }
                        if (lockedParents.isNotEmpty) {
                          childIds.removeAll(lockedParents);
                        }
                        childIds.removeAll(
                          parentIds.difference(lockedChildren),
                        );
                      }
                    }),
                  ),
                  if (needSpouseOffer)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('同时为两位亲代建立配偶关系'),
                      value: alsoCreateSpouse,
                      onChanged: (v) => setState(() {
                        userTouchedSpouseCheckbox = true;
                        alsoCreateSpouse = v ?? false;
                      }),
                    ),
                  if (canSubmit) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.brand.withValues(alpha: 0.08),
                        borderRadius: AppRadius.radiusSm,
                        border: Border.all(
                          color: AppColors.brand.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '亲代：${[for (final pid in parentIds) disambiguatedNames[pid] ?? '#$pid'].join(' + ')} → 子代：${[for (final cid in childIds) disambiguatedNames[cid] ?? '#$cid'].join('、')}',
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (previewBadges.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (final tag in previewBadges)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.warning.withValues(
                                        alpha: 0.16,
                                      ),
                                      borderRadius: AppRadius.radiusSm,
                                    ),
                                    child: Text(
                                      tag,
                                      style: Theme.of(ctx).textTheme.labelSmall
                                          ?.copyWith(color: AppColors.warning),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: noteController,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: '备注（可选）'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: !canSubmit
                  ? null
                  : () {
                      final note = noteController.text.trim();
                      Navigator.pop(ctx, (
                        parentIds: parentIds.toList(),
                        childIds: childIds.toList(),
                        note: note.isEmpty ? null : note,
                        alsoCreateSpouse: needSpouseOffer && alsoCreateSpouse,
                        allowSelfLoop:
                            allowSelfLoop ||
                            parentIds.intersection(childIds).isNotEmpty,
                      ));
                    },
              child: const Text('创建家谱'),
            ),
          ],
        );
      },
    ),
  );

  searchController.dispose();
  noteController.dispose();
  return result;
}

/// Modal to create a genderbent counterpart node sharing character identity.
Future<CreateGenderbendInput?> showCreateGenderbendDialog({
  required BuildContext context,
  required Character sourceCharacter,
}) async {
  final nameCtrl = TextEditingController(text: sourceCharacter.name);
  String targetGender = PedigreeGenderRules.oppositeDefaultGender(
    sourceCharacter.gender,
  );
  bool copyAvatar = false;
  final sourceBucket = PedigreeGenderRules.classify(sourceCharacter.gender);

  final res = await showDialog<CreateGenderbendInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final trimmed = nameCtrl.text.trim();
        return AlertDialog(
          title: Text('为「${sourceCharacter.name}」生成性转形态'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '可保留同名，系统会自动以不同性别形状节点区分并建立双向「性转」同源连线。',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: nameCtrl,
                    maxLength: 100,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: '性转节点名称',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text('目标性别', style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: const Text('♂ 男 (方形节点)'),
                        selected: targetGender == '男',
                        onSelected: sourceBucket == PedigreeGender.male
                            ? null
                            : (_) => setState(() => targetGender = '男'),
                      ),
                      ChoiceChip(
                        label: const Text('♀ 女 (圆形节点)'),
                        selected: targetGender == '女',
                        onSelected: sourceBucket == PedigreeGender.female
                            ? null
                            : (_) => setState(() => targetGender = '女'),
                      ),
                      ChoiceChip(
                        label: const Text('⚥ 其他 (菱形节点)'),
                        selected: targetGender == '其他',
                        onSelected: (_) => setState(() => targetGender = '其他'),
                      ),
                    ],
                  ),
                  if (sourceCharacter.avatarPath != null &&
                      sourceCharacter.avatarPath!.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('复制当前头像'),
                      value: copyAvatar,
                      onChanged: (v) => setState(() => copyAvatar = v ?? false),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: trimmed.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, (
                      name: trimmed,
                      targetGender: targetGender,
                      copyAvatar: copyAvatar,
                    )),
              child: const Text('生成性转节点'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  return res;
}

/// Modal to create a direct self-loop relation (`A → A`) filtered by gender.
Future<CreateSelfLoopInput?> showCreateSelfLoopDialog({
  required BuildContext context,
  required Character character,
}) async {
  final options = PedigreeGenderRules.allowedPedigreeRelationTypes(
    fromGender: character.gender,
    toGender: character.gender,
    isSelfLoop: true,
  );
  String selectedType = options.first;
  final noteCtrl = TextEditingController();

  final res = await showDialog<CreateSelfLoopInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        return AlertDialog(
          title: Text('为「${character.name}」添加自回环'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '将建立 ${character.name} → ${character.name} 的自繁衍 / 自回环亲子关系，画布上会通过回环分身或自环弧清晰展示。',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    '关系类型（已按性别过滤）',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final t in options)
                        ChoiceChip(
                          label: Text(t, style: const TextStyle(fontSize: 12)),
                          selected: selectedType == t,
                          onSelected: (_) => setState(() => selectedType = t),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: noteCtrl,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: '备注（可选）',
                      hintText: '如：无性繁殖、自我重塑、时间闭环…',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final note = noteCtrl.text.trim();
                Navigator.pop(ctx, (
                  relationType: selectedType,
                  note: note.isEmpty ? null : note,
                ));
              },
              child: const Text('创建自回环'),
            ),
          ],
        );
      },
    ),
  );

  noteCtrl.dispose();
  return res;
}

/// Modal to pick a spouse / partner for [anchorCharacterId] and create a
/// bidirectional marriage link in the family pedigree tree.
Future<QuickAddSpouseInput?> showQuickAddSpouseDialog({
  required BuildContext context,
  required List<Character> characters,
  required int anchorCharacterId,
}) async {
  final candidates = characters
      .where((c) => c.id != anchorCharacterId)
      .toList(growable: false);
  final anchorName =
      characters.where((c) => c.id == anchorCharacterId).firstOrNull?.name ??
      '#$anchorCharacterId';
  int? selectedSpouseId = candidates.isNotEmpty ? candidates.first.id : null;
  String selectedType = spouseRelationTypes.first;
  final noteController = TextEditingController();

  final result = await showDialog<QuickAddSpouseInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        return AlertDialog(
          title: Text('为「$anchorName」添加配偶'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (candidates.isEmpty)
                  const Text('当前世界观暂无其他可选角色')
                else ...[
                  Text('选择配偶角色', style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final c in candidates)
                        ChoiceChip(
                          avatar: relationGenderIcon(c.gender),
                          label: Text(
                            c.gender.isNotEmpty
                                ? '${c.name} (${c.gender})'
                                : c.name,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: selectedSpouseId == c.id,
                          onSelected: (_) =>
                              setState(() => selectedSpouseId = c.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('关系称谓', style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final t in spouseRelationTypes)
                        ChoiceChip(
                          label: Text(t, style: const TextStyle(fontSize: 12)),
                          selected: selectedType == t,
                          onSelected: (_) => setState(() => selectedType = t),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: noteController,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: '备注（可选）'),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: selectedSpouseId == null
                  ? null
                  : () {
                      final note = noteController.text.trim();
                      Navigator.pop(ctx, (
                        spouseId: selectedSpouseId!,
                        relationType: selectedType,
                        note: note.isEmpty ? null : note,
                      ));
                    },
              child: const Text('添加配偶'),
            ),
          ],
        );
      },
    ),
  );

  noteController.dispose();
  return result;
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

/// Modal to create a new named canvas in the active world.
Future<CanvasNameDialogInput?> showCreateCanvasDialog({
  required BuildContext context,
}) async {
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();

  final res = await showDialog<CanvasNameDialogInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final name = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('新建命名画布'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '画布名称',
                  hintText: '如：主角团羁绊、势力谱系...',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: descCtrl,
                maxLength: 120,
                decoration: const InputDecoration(labelText: '画布描述（可选）'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: name.isEmpty
                  ? null
                  : () {
                      final desc = descCtrl.text.trim();
                      Navigator.pop(ctx, (
                        name: name,
                        description: desc.isEmpty ? null : desc,
                      ));
                    },
              child: const Text('创建'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  descCtrl.dispose();
  return res;
}

/// Modal to duplicate the currently active canvas along with node positions & filter.
Future<String?> showDuplicateCanvasDialog({
  required BuildContext context,
  required String currentName,
}) async {
  final nameCtrl = TextEditingController(text: '$currentName (副本)');

  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final trimmed = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('复制当前画布'),
          content: TextField(
            controller: nameCtrl,
            autofocus: true,
            maxLength: 50,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: '新画布名称'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: trimmed.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, trimmed),
              child: const Text('复制'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  return res;
}

/// Modal to rename an existing canvas.
Future<CanvasNameDialogInput?> showRenameCanvasDialog({
  required BuildContext context,
  required String initialName,
  String? initialDescription,
}) async {
  final nameCtrl = TextEditingController(text: initialName);
  final descCtrl = TextEditingController(text: initialDescription ?? '');

  final res = await showDialog<CanvasNameDialogInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final trimmed = nameCtrl.text.trim();
        return AlertDialog(
          title: const Text('重命名画布'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: '画布名称'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: descCtrl,
                maxLength: 120,
                decoration: const InputDecoration(labelText: '描述（可选）'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: trimmed.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, (
                      name: trimmed,
                      description: descCtrl.text.trim(),
                    )),
              child: const Text('保存'),
            ),
          ],
        );
      },
    ),
  );

  nameCtrl.dispose();
  descCtrl.dispose();
  return res;
}

/// Confirmation dialog before deleting a canvas (characters & relations remain intact).
Future<bool> showConfirmDeleteCanvasDialog({
  required BuildContext context,
  required String canvasName,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('删除画布「$canvasName」？'),
      content: const Text('此操作仅移除该画布的节点坐标、视口和筛选配置，不会删除世界观中的人物与关系数据。'),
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

/// Auto-layout mode picker with live canvas preview and explicit confirmation.
Future<AutoLayoutMode?> showAutoLayoutDialog({
  required BuildContext context,
  required ValueChanged<AutoLayoutMode> onPreview,
  required VoidCallback onCancelPreview,
}) async {
  var selected = AutoLayoutMode.circular;
  var didTriggerInitialPreview = false;

  final chosen = await showDialog<AutoLayoutMode>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        if (!didTriggerInitialPreview) {
          didTriggerInitialPreview = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            onPreview(selected);
          });
        }
        return AlertDialog(
          title: const Text('自动布局预览'),
          content: SizedBox(
            width: 380,
            child: RadioGroup<AutoLayoutMode>(
              groupValue: selected,
              onChanged: (mode) {
                if (mode == null) return;
                setState(() => selected = mode);
                onPreview(mode);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final mode in AutoLayoutMode.values)
                    RadioListTile<AutoLayoutMode>(
                      contentPadding: EdgeInsets.zero,
                      value: mode,
                      title: Text(mode.label),
                      subtitle: Text(
                        mode.description,
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selected),
              child: const Text('应用布局'),
            ),
          ],
        );
      },
    ),
  );

  if (chosen == null) {
    onCancelPreview();
  }
  return chosen;
}

/// Export options dialog supporting PNG/SVG, All/Filtered scope, and background toggle.
Future<ExportDialogResult?> showExportOptionsDialog({
  required BuildContext context,
  required GraphDocument document,
  required EditorFilterState filter,
  bool isDark = false,
}) async {
  var format = ExportFormat.png;
  var scope = filter.hasActiveFilter ? ExportScope.filtered : ExportScope.all;
  var includeBackground = true;

  return showDialog<ExportDialogResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final estimate = SceneExporter.estimatePixelSize(
          document: document,
          filter: filter,
          options: SceneExportOptions(
            scope: scope,
            includeBackground: includeBackground,
            isDark: isDark,
          ),
        );

        return AlertDialog(
          title: const Text('导出关系图谱'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('导出格式', style: Theme.of(ctx).textTheme.labelMedium),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (final f in ExportFormat.values)
                      ChoiceChip(
                        label: Text(f.label),
                        selected: format == f,
                        onSelected: (_) => setState(() => format = f),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text('导出范围', style: Theme.of(ctx).textTheme.labelMedium),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    ChoiceChip(
                      label: Text(ExportScope.all.label),
                      selected: scope == ExportScope.all,
                      onSelected: (_) =>
                          setState(() => scope = ExportScope.all),
                    ),
                    if (filter.hasActiveFilter)
                      ChoiceChip(
                        label: Text(ExportScope.filtered.label),
                        selected: scope == ExportScope.filtered,
                        onSelected: (_) =>
                            setState(() => scope = ExportScope.filtered),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('包含画布背景'),
                  subtitle: const Text('关闭后将导出透明底图像/矢量图'),
                  value: includeBackground,
                  onChanged: (v) => setState(() => includeBackground = v),
                ),
                if (format == ExportFormat.png && estimate.exceedsBudget)
                  Container(
                    margin: const EdgeInsets.only(top: AppSpacing.sm),
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: AppRadius.radiusSm,
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '当前画布预计像素为 ${estimate.width}×${estimate.height}，导出 PNG 时将自动等比降采样至安全上限，建议超大画幅改用 SVG 矢量图。',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, (
                format: format,
                scope: scope,
                includeBackground: includeBackground,
              )),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('导出'),
            ),
          ],
        );
      },
    ),
  );
}

/// Lightweight relative picker supporting inline character creation right from
/// the family pedigree inspector cards (`+ 添加父母` / `+ 添加配偶` / `+ 添加子女`).
Future<QuickAddRelativeResult?> showQuickAddRelativeDialog({
  required BuildContext context,
  required RelativeRoleKind role,
  required Character anchorCharacter,
  required List<Character> allCharacters,
  List<GraphEdgeData> existingEdges = const [],
  List<int> initialCoParentIds = const [],
}) async {
  final others = allCharacters
      .where((c) => c.id != anchorCharacter.id)
      .toList(growable: false);
  final nameCounts = <String, int>{};
  for (final c in allCharacters) {
    final k = c.name.trim();
    nameCounts[k] = (nameCounts[k] ?? 0) + 1;
  }

  final spouseIds = <int>{
    for (final e in existingEdges)
      if (e.isSpouseEdge && e.fromCharacterId == anchorCharacter.id)
        e.toCharacterId
      else if (e.isSpouseEdge && e.toCharacterId == anchorCharacter.id)
        e.fromCharacterId,
  }.where((id) => id != anchorCharacter.id).toList()..sort();

  final baselineAnalysis = existingEdges.isEmpty
      ? null
      : PedigreeAnalyzer.analyze(
          characterIds: [for (final c in allCharacters) c.id],
          edges: existingEdges,
        );

  bool hasSpouseBetween(int a, int b) => existingEdges.any(
    (e) =>
        e.isSpouseEdge &&
        ((e.fromCharacterId == a && e.toCharacterId == b) ||
            (e.fromCharacterId == b && e.toCharacterId == a)),
  );

  bool createNewMode = others.isEmpty;
  final selectedIds = <int>{};
  final coParentIds = <int>{
    for (final id in initialCoParentIds)
      if (id != anchorCharacter.id) id,
  };
  bool allowSelfLoop = false;
  bool alsoCreateSpouse = true;
  bool userTouchedSpouse = false;

  String newGender = switch (role) {
    RelativeRoleKind.spouse => PedigreeGenderRules.oppositeDefaultGender(
      anchorCharacter.gender,
    ),
    RelativeRoleKind.parents => '男',
    RelativeRoleKind.children => '男',
  };

  final searchCtrl = TextEditingController();
  final newNameCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

  final res = await showDialog<QuickAddRelativeResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final candidates = allowSelfLoop && role != RelativeRoleKind.spouse
            ? allCharacters
            : others;
        final q = searchCtrl.text.trim().toLowerCase();
        final visible = q.isEmpty
            ? candidates
            : candidates
                  .where((c) => c.name.toLowerCase().contains(q))
                  .toList(growable: false);

        int? pairA;
        int? pairB;
        if (!createNewMode &&
            role == RelativeRoleKind.parents &&
            selectedIds.length == 2) {
          final sortedP = selectedIds.toList()..sort();
          pairA = sortedP[0];
          pairB = sortedP[1];
        }
        final needSpouseOffer =
            pairA != null && pairB != null && !hasSpouseBetween(pairA, pairB);
        final isDirectLinealPair =
            pairA != null &&
            pairB != null &&
            baselineAnalysis != null &&
            ((baselineAnalysis.ancestorsOf[pairA]?.contains(pairB) ?? false) ||
                (baselineAnalysis.ancestorsOf[pairB]?.contains(pairA) ??
                    false));
        if (!userTouchedSpouse && pairA != null && pairB != null) {
          alsoCreateSpouse = !isDirectLinealPair;
        }

        final previewTags = <String>[];
        if (!createNewMode && selectedIds.isNotEmpty) {
          final hasSelf = selectedIds.contains(anchorCharacter.id);
          if (hasSelf) previewTags.add('自回环');
          if (role == RelativeRoleKind.parents ||
              role == RelativeRoleKind.children) {
            final pIds = role == RelativeRoleKind.parents
                ? selectedIds.toList()
                : <int>[anchorCharacter.id, ...coParentIds];
            final cIds = role == RelativeRoleKind.parents
                ? <int>[anchorCharacter.id]
                : selectedIds.toList();
            final synth = <GraphEdgeData>[
              ...existingEdges,
              for (final pid in pIds)
                for (final cid in cIds)
                  GraphEdgeData(
                    relationId: -20000 - pid * 100 - cid,
                    fromCharacterId: pid,
                    toCharacterId: cid,
                    relationType: '亲子',
                    isBidirectional: false,
                  ),
            ];
            final pa = PedigreeAnalyzer.analyze(
              characterIds: [for (final c in allCharacters) c.id],
              edges: synth,
            );
            final key = PedigreeAnalyzer.parentKeyFor(pIds);
            final uKind = pa.unionKindByParentKey[key];
            final isGbSelf = pa.unions.any(
              (u) => u.unionKey == key && u.isGenderbendSelf,
            );
            if (isGbSelf) previewTags.add('性转自交');
            if (uKind == PedigreeUnionKind.sameGenConsanguineous && !isGbSelf) {
              previewTags.add('同代近亲结合');
            }
            if (uKind == PedigreeUnionKind.crossGeneration) {
              previewTags.add('跨代结合（自动分身排布）');
            }
            if (!hasSelf &&
                pa.cyclicEdgeCount > (baselineAnalysis?.cyclicEdgeCount ?? 0)) {
              previewTags.add('因果闭环（自动分身排布）');
            }
          }
        }

        final canSubmit = createNewMode
            ? newNameCtrl.text.trim().isNotEmpty
            : selectedIds.isNotEmpty;

        return AlertDialog(
          title: Text('为「${anchorCharacter.name}」${role.dialogActionTitle}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('选择已有角色')),
                        ButtonSegment(value: true, label: Text('新建角色并关联')),
                      ],
                      selected: {createNewMode},
                      onSelectionChanged: (values) =>
                          setState(() => createNewMode = values.first),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (createNewMode) ...[
                    TextField(
                      controller: newNameCtrl,
                      autofocus: true,
                      maxLength: 100,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: '角色名字',
                        hintText: '输入新角色名称，直接创建并连上谱系',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text('性别', style: Theme.of(ctx).textTheme.bodySmall),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          label: const Text('♂ 男'),
                          selected: newGender == '男',
                          onSelected: (_) => setState(() => newGender = '男'),
                        ),
                        ChoiceChip(
                          label: const Text('♀ 女'),
                          selected: newGender == '女',
                          onSelected: (_) => setState(() => newGender = '女'),
                        ),
                        ChoiceChip(
                          label: const Text('⚥ 其他'),
                          selected: newGender == '其他',
                          onSelected: (_) => setState(() => newGender = '其他'),
                        ),
                      ],
                    ),
                  ] else ...[
                    if (candidates.isEmpty)
                      Text(
                        '当前暂无其他可选角色，可切换到上方“新建角色并关联”直接创建。',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      )
                    else ...[
                      if (candidates.length > 6) ...[
                        TextField(
                          controller: searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            hintText: '搜索角色名字...',
                            isDense: true,
                            prefixIcon: Icon(Icons.search, size: 18),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final c in visible)
                            FilterChip(
                              avatar: relationGenderIcon(c.gender),
                              label: Text(
                                PedigreeGenderRules.formatCharacterChipLabel(
                                  c,
                                  isDuplicateName:
                                      (nameCounts[c.name.trim()] ?? 0) > 1,
                                ),
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: selectedIds.contains(c.id),
                              onSelected: (checked) => setState(() {
                                if (role == RelativeRoleKind.spouse) {
                                  selectedIds.clear();
                                  if (checked) selectedIds.add(c.id);
                                } else {
                                  if (checked) {
                                    selectedIds.add(c.id);
                                  } else {
                                    selectedIds.remove(c.id);
                                  }
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                    if (needSpouseOffer) ...[
                      const SizedBox(height: AppSpacing.xs),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('同时建立配偶关系'),
                        value: alsoCreateSpouse,
                        onChanged: (v) => setState(() {
                          userTouchedSpouse = true;
                          alsoCreateSpouse = v ?? false;
                        }),
                      ),
                    ],
                    if (role != RelativeRoleKind.spouse)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('允许包含本人（自回环）'),
                        value: allowSelfLoop,
                        onChanged: (v) => setState(() {
                          allowSelfLoop = v;
                          if (!v) selectedIds.remove(anchorCharacter.id);
                        }),
                      ),
                  ],
                  if (role == RelativeRoleKind.children &&
                      spouseIds.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      '共同另一半（配偶，可选）',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final sid in spouseIds)
                          if (allCharacters
                              .where((c) => c.id == sid)
                              .isNotEmpty)
                            Builder(
                              builder: (_) {
                                final sChar = allCharacters
                                    .where((c) => c.id == sid)
                                    .first;
                                return FilterChip(
                                  avatar: relationGenderIcon(sChar.gender),
                                  label: Text(
                                    PedigreeGenderRules.formatCharacterChipLabel(
                                      sChar,
                                      isDuplicateName:
                                          (nameCounts[sChar.name.trim()] ?? 0) >
                                          1,
                                    ),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  selected: coParentIds.contains(sid),
                                  onSelected: (v) => setState(() {
                                    if (v) {
                                      coParentIds.add(sid);
                                    } else {
                                      coParentIds.remove(sid);
                                    }
                                  }),
                                );
                              },
                            ),
                      ],
                    ),
                  ],
                  if (previewTags.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final tag in previewTags)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.warning.withValues(alpha: 0.16),
                              borderRadius: AppRadius.radiusSm,
                            ),
                            child: Text(
                              tag,
                              style: Theme.of(ctx).textTheme.labelSmall
                                  ?.copyWith(color: AppColors.warning),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: noteCtrl,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: '备注（可选）',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: !canSubmit
                  ? null
                  : () {
                      final note = noteCtrl.text.trim();
                      Navigator.pop(ctx, (
                        selectedExistingIds: createNewMode
                            ? const <int>[]
                            : selectedIds.toList(),
                        newCharacter: createNewMode
                            ? (name: newNameCtrl.text.trim(), gender: newGender)
                            : null,
                        coParentIds: role == RelativeRoleKind.children
                            ? coParentIds.toList()
                            : const <int>[],
                        alsoCreateSpouse: needSpouseOffer && alsoCreateSpouse,
                        allowSelfLoop:
                            !createNewMode &&
                            selectedIds.contains(anchorCharacter.id),
                        note: note.isEmpty ? null : note,
                      ));
                    },
              child: Text(createNewMode ? '新建并关联' : '确认添加'),
            ),
          ],
        );
      },
    ),
  );

  searchCtrl.dispose();
  newNameCtrl.dispose();
  noteCtrl.dispose();
  return res;
}
