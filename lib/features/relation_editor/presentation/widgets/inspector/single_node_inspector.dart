import 'package:material_ui/material_ui.dart';

import '../../../../../core/design/components/oc_avatar.dart';
import '../../../../../core/design/design_tokens.dart';
import '../../../analysis/pedigree_alias_planner.dart';
import '../../../domain/editor_state.dart';
import '../../../domain/graph_document.dart';
import '../../../domain/pedigree_gender_rules.dart';
import 'inspector_shared_widgets.dart';

/// Single-character inspector section for relation-network and family-pedigree
/// workspaces, reading memoized alias metadata from [PedigreeAnalysisCache].
class SingleNodeInspector extends StatelessWidget {
  final GraphDocument doc;
  final EditorSessionState session;
  final int characterId;
  final PedigreeAnalysisCache analysisCache;
  final ValueChanged<int> onOpenCharacterProfile;
  final ValueChanged<int> onLocateCharacter;
  final ValueChanged<int> onStartConnectFromNode;
  final VoidCallback onRemoveSelectedNodes;
  final ValueChanged<int> onSelectEdge;
  final ValueChanged<int>? onQuickAddParents;
  final ValueChanged<int>? onQuickAddSpouse;
  final ValueChanged<int>? onQuickAddChildren;
  final ValueChanged<int>? onCreateGenderbendForm;
  final ValueChanged<int>? onQuickAddSelfLoop;
  final ValueChanged<int>? onToggleForcedAlias;

  const SingleNodeInspector({
    super.key,
    required this.doc,
    required this.session,
    required this.characterId,
    required this.analysisCache,
    required this.onOpenCharacterProfile,
    required this.onLocateCharacter,
    required this.onStartConnectFromNode,
    required this.onRemoveSelectedNodes,
    required this.onSelectEdge,
    this.onQuickAddParents,
    this.onQuickAddSpouse,
    this.onQuickAddChildren,
    this.onCreateGenderbendForm,
    this.onQuickAddSelfLoop,
    this.onToggleForcedAlias,
  });

  @override
  Widget build(BuildContext context) {
    final node = doc.nodes[characterId];
    final char = doc.allCharacters
        .where((c) => c.id == characterId)
        .firstOrNull;
    if (node == null && char == null) {
      return const Text('未找到人物数据');
    }

    final name = char?.name ?? node!.name;
    final gender = char?.gender ?? node!.gender;
    final avatarPath = char?.avatarPath ?? node?.avatarPath;
    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );
    final relatedEdges = doc.workspaceEdges
        .where(
          (e) =>
              e.fromCharacterId == characterId ||
              e.toCharacterId == characterId,
        )
        .toList(growable: false);
    final genderbendPeerIds = <int>{
      for (final edge in relatedEdges)
        if (edge.isGenderbendEdge)
          if (edge.fromCharacterId == characterId &&
              edge.toCharacterId != characterId)
            edge.toCharacterId
          else if (edge.toCharacterId == characterId &&
              edge.fromCharacterId != characterId)
            edge.fromCharacterId,
    }.toList()..sort();

    if (doc.workspaceMode == GraphWorkspaceMode.family) {
      final aliasPlan = analysisCache.getAliasPlan(doc, session);
      final aliasCountForChar = aliasPlan.aliases
          .where((a) => a.characterId == characterId)
          .length;
      final dupNumForChar = aliasPlan.duplicateGroupNumbers[characterId];
      final isForcedAlias = session.forcedAliasCharacterIds.contains(
        characterId,
      );
      return _buildFamilySingleNode(
        context: context,
        name: name,
        gender: gender,
        avatarPath: avatarPath,
        charMap: charMap,
        relatedEdges: relatedEdges,
        genderbendPeerIds: genderbendPeerIds,
        aliasCountForChar: aliasCountForChar,
        dupNumForChar: dupNumForChar,
        isForcedAlias: isForcedAlias,
      );
    }

    return _buildRelationSingleNode(
      context: context,
      node: node,
      name: name,
      gender: gender,
      avatarPath: avatarPath,
      charMap: charMap,
      relatedEdges: relatedEdges,
      genderbendPeerIds: genderbendPeerIds,
    );
  }

  Widget _buildRelationSingleNode({
    required BuildContext context,
    required GraphNodeData? node,
    required String name,
    required String gender,
    required String? avatarPath,
    required Map<int, String> charMap,
    required List<GraphEdgeData> relatedEdges,
    required List<int> genderbendPeerIds,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            OcAvatar(
              avatarPath: avatarPath,
              name: name,
              gender: gender,
              size: 48,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (gender.isNotEmpty)
                    Text(
                      '性别：$gender',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (node != null)
                    Text(
                      '坐标：(${node.position.dx.round()}, ${node.position.dy.round()})',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (genderbendPeerIds.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final peerId in genderbendPeerIds)
                ActionChip(
                  avatar: const Icon(Icons.transgender, size: 15),
                  label: Text(
                    '同源性转：${charMap[peerId] ?? '#$peerId'}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () => onLocateCharacter(peerId),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        FilledButton.icon(
          onPressed: () => onOpenCharacterProfile(characterId),
          icon: const Icon(Icons.badge_outlined, size: 18),
          label: const Text('打开完整人物档案'),
        ),
        const SizedBox(height: AppSpacing.sm),
        InspectorBalancedButtons(
          buttons: [
            OutlinedButton.icon(
              onPressed: () => onLocateCharacter(characterId),
              icon: const Icon(Icons.my_location, size: 16),
              label: const Text('定位居中'),
            ),
            if (!doc.isWorldLocked) ...[
              OutlinedButton.icon(
                onPressed: () => onStartConnectFromNode(characterId),
                icon: const Icon(Icons.timeline, size: 16),
                label: const Text('以此连线'),
              ),
              OutlinedButton.icon(
                onPressed: onRemoveSelectedNodes,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                ),
                icon: const Icon(Icons.layers_clear_outlined, size: 16),
                label: const Text('移出画布'),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '关联关系 (${relatedEdges.length})',
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (relatedEdges.isEmpty)
          Text('暂无人物关系', style: Theme.of(context).textTheme.bodySmall)
        else
          for (final edge in relatedEdges)
            InspectorRelatedEdgeTile(
              edge: edge,
              characterId: characterId,
              charMap: charMap,
              onSelectEdge: onSelectEdge,
            ),
      ],
    );
  }

  Widget _buildFamilySingleNode({
    required BuildContext context,
    required String name,
    required String gender,
    required String? avatarPath,
    required Map<int, String> charMap,
    required List<GraphEdgeData> relatedEdges,
    required List<int> genderbendPeerIds,
    required int aliasCountForChar,
    required int? dupNumForChar,
    required bool isForcedAlias,
  }) {
    final charById = {for (final c in doc.allCharacters) c.id: c};
    final parentEdges = <GraphEdgeData>[];
    final spouseEdges = <GraphEdgeData>[];
    final childEdges = <GraphEdgeData>[];
    final undirectedParentChild = <GraphEdgeData>[];
    final otherSpecialEdges = <GraphEdgeData>[];

    for (final edge in relatedEdges) {
      if (edge.fromCharacterId == edge.toCharacterId) {
        otherSpecialEdges.add(edge);
      } else if (edge.isSpouseEdge) {
        spouseEdges.add(edge);
      } else if (edge.isParentChildEdge) {
        if (edge.isBidirectional) {
          undirectedParentChild.add(edge);
        } else if (edge.toCharacterId == characterId) {
          parentEdges.add(edge);
        } else {
          childEdges.add(edge);
        }
      } else {
        otherSpecialEdges.add(edge);
      }
    }

    String labelForOther(int otherId) {
      final other = charById[otherId];
      final sym = PedigreeGenderRules.shapeSymbol(other?.gender ?? '');
      final baseName = charMap[otherId] ?? '#$otherId';
      return '$sym $baseName';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            OcAvatar(
              avatarPath: avatarPath,
              name: name,
              gender: gender,
              size: 48,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (gender.isNotEmpty)
                    Text(
                      '性别：$gender',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (dupNumForChar != null && aliasCountForChar > 0)
                    Text(
                      '当前图中共有 ${1 + aliasCountForChar} 处节点 · 编号 ${PedigreeAliasPlanner.formatCircledNumber(dupNumForChar)}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.brand,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        InspectorBalancedButtons(
          buttons: [
            FilledButton.tonalIcon(
              onPressed: () => onOpenCharacterProfile(characterId),
              icon: const Icon(Icons.badge_outlined, size: 16),
              label: const Text('完整档案'),
            ),
            OutlinedButton.icon(
              onPressed: () => onLocateCharacter(characterId),
              icon: const Icon(Icons.my_location, size: 16),
              label: const Text('居中'),
            ),
            if (!doc.isWorldLocked)
              OutlinedButton.icon(
                onPressed: onRemoveSelectedNodes,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                ),
                icon: const Icon(Icons.layers_clear_outlined, size: 16),
                label: const Text('移出画布'),
              ),
          ],
        ),
        if (undirectedParentChild.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          InkWell(
            borderRadius: AppRadius.radiusMd,
            onTap: () => onSelectEdge(undirectedParentChild.first.relationId),
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.xs),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.14),
                borderRadius: AppRadius.radiusMd,
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      '有 ${undirectedParentChild.length} 条亲子未分长幼，点此快速确认',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 16),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        InspectorFamilyRoleCard(
          title: '父母',
          icon: Icons.north,
          emptyHint: '暂无父母记录',
          onAdd: (!doc.isWorldLocked && onQuickAddParents != null)
              ? () => onQuickAddParents!(characterId)
              : null,
          chips: [
            for (final e in parentEdges)
              ActionChip(
                label: Text(
                  '${labelForOther(e.fromCharacterId)}（${e.relationType}）',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () => onSelectEdge(e.relationId),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        InspectorFamilyRoleCard(
          title: '配偶 / 伴侣',
          icon: Icons.favorite_border,
          emptyHint: '暂无配偶记录',
          onAdd: (!doc.isWorldLocked && onQuickAddSpouse != null)
              ? () => onQuickAddSpouse!(characterId)
              : null,
          chips: [
            for (final e in spouseEdges)
              ActionChip(
                label: Text(
                  labelForOther(
                    e.fromCharacterId == characterId
                        ? e.toCharacterId
                        : e.fromCharacterId,
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () => onSelectEdge(e.relationId),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        InspectorFamilyRoleCard(
          title: '子女',
          icon: Icons.south,
          emptyHint: '暂无子女记录',
          onAdd: (!doc.isWorldLocked && onQuickAddChildren != null)
              ? () => onQuickAddChildren!(characterId)
              : null,
          chips: [
            for (final e in childEdges)
              ActionChip(
                label: Text(
                  '${labelForOther(e.toCharacterId)}（${e.relationType}）',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () => onSelectEdge(e.relationId),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
          title: Text(
            '特殊设定与高级',
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          children: [
            if (!doc.isWorldLocked &&
                PedigreeGenderRules.isAmbiguousDualGenderText(gender) &&
                onCreateGenderbendForm != null) ...[
              Container(
                padding: const EdgeInsets.all(AppSpacing.xs),
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: AppRadius.radiusSm,
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 16,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        '检测到双性别描述「$gender」，建议拆分为不同性别的独立节点以精确连接谱系。',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (genderbendPeerIds.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final peerId in genderbendPeerIds)
                    ActionChip(
                      avatar: const Icon(Icons.transgender, size: 15),
                      label: Text(
                        '同源性转：${charMap[peerId] ?? '#$peerId'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () => onLocateCharacter(peerId),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (!doc.isWorldLocked)
              InspectorBalancedButtons(
                buttons: [
                  if (onCreateGenderbendForm != null)
                    OutlinedButton.icon(
                      onPressed: () => onCreateGenderbendForm!(characterId),
                      icon: const Icon(Icons.transgender, size: 16),
                      label: const Text('生成性转形态'),
                    ),
                  if (onQuickAddSelfLoop != null)
                    OutlinedButton.icon(
                      onPressed: () => onQuickAddSelfLoop!(characterId),
                      icon: const Icon(Icons.loop, size: 16),
                      label: const Text('添加自回环'),
                    ),
                  if (onToggleForcedAlias != null &&
                      (relatedEdges.length >= 2 || isForcedAlias))
                    OutlinedButton.icon(
                      onPressed: () => onToggleForcedAlias!(characterId),
                      icon: Icon(
                        isForcedAlias
                            ? Icons.call_merge_outlined
                            : Icons.call_split_outlined,
                        size: 16,
                      ),
                      label: Text(isForcedAlias ? '取消强制分身' : '拆出分身简化连线'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => onStartConnectFromNode(characterId),
                    icon: const Icon(Icons.timeline, size: 16),
                    label: const Text('从此处手动拉线'),
                  ),
                ],
              ),
            if (otherSpecialEdges.isNotEmpty ||
                undirectedParentChild.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              for (final edge in [
                ...undirectedParentChild,
                ...otherSpecialEdges,
              ])
                InspectorRelatedEdgeTile(
                  edge: edge,
                  characterId: characterId,
                  charMap: charMap,
                  onSelectEdge: onSelectEdge,
                ),
            ],
          ],
        ),
      ],
    );
  }
}
