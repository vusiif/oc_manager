import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/components/oc_avatar.dart';
import '../../../../core/design/components/oc_draggable.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../data/database/app_database.dart';
import '../../domain/editor_state.dart';
import '../../domain/graph_document.dart';
import '../../domain/pedigree_gender_rules.dart';
import 'selective_render_builder.dart';

enum CharacterLibraryFilter { all, unplaced, placed }

/// Collapsible left character asset library for searching, filtering,
/// locating placed nodes, and placing/dragging unplaced characters onto the canvas.
class CharacterLibraryPanel extends StatefulWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final FocusNode? searchFocusNode;
  final bool isDrawer;
  final VoidCallback? onClose;
  final ValueChanged<Character> onPlaceCharacter;
  final ValueChanged<Character> onLocateCharacter;

  const CharacterLibraryPanel({
    super.key,
    required this.renderNotifier,
    this.searchFocusNode,
    this.isDrawer = false,
    this.onClose,
    required this.onPlaceCharacter,
    required this.onLocateCharacter,
  });

  @override
  State<CharacterLibraryPanel> createState() => _CharacterLibraryPanelState();
}

class _CharacterLibraryPanelState extends State<CharacterLibraryPanel> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  CharacterLibraryFilter _filter = CharacterLibraryFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = AppColors.sidebar(isDark);
    final borderColor = AppColors.border(isDark);

    return Material(
      color: bgColor,
      child: Container(
        width: widget.isDrawer ? null : 248.0,
        decoration: BoxDecoration(
          border: widget.isDrawer
              ? null
              : Border(right: BorderSide(color: borderColor)),
        ),
        child:
            SelectiveRenderBuilder<
              ({GraphDocument doc, Set<int> selectedNodeIds, bool isReadOnly})
            >(
              renderListenable: widget.renderNotifier,
              selector: (state) => (
                doc: state.document,
                selectedNodeIds: state.session.selectedNodeIds,
                isReadOnly: state.session.isReadOnly,
              ),
              equals: (a, b) =>
                  identical(a.doc, b.doc) &&
                  a.isReadOnly == b.isReadOnly &&
                  setEquals(a.selectedNodeIds, b.selectedNodeIds),
              builder: (context, slice, _) {
                final doc = slice.doc;
                final state = widget.renderNotifier.value;
                final allChars = doc.allCharacters;
                final placedCount = doc.nodes.length;

                final q = _query.trim().toLowerCase();
                final filtered =
                    allChars.where((c) {
                      final isPlaced = doc.nodes.containsKey(c.id);
                      if (_filter == CharacterLibraryFilter.placed &&
                          !isPlaced) {
                        return false;
                      }
                      if (_filter == CharacterLibraryFilter.unplaced &&
                          isPlaced) {
                        return false;
                      }
                      if (q.isNotEmpty && !c.name.toLowerCase().contains(q)) {
                        return false;
                      }
                      return true;
                    }).toList()..sort((a, b) {
                      final aPlaced = doc.nodes.containsKey(a.id) ? 1 : 0;
                      final bPlaced = doc.nodes.containsKey(b.id) ? 1 : 0;
                      if (aPlaced != bPlaced) return aPlaced.compareTo(bPlaced);
                      return a.name.compareTo(b.name);
                    });

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.sm,
                        AppSpacing.xs,
                        AppSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '人物资源库',
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface(isDark),
                              borderRadius: AppRadius.radiusXs,
                              border: Border.all(color: borderColor),
                            ),
                            child: Text(
                              '$placedCount/${allChars.length}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary(isDark),
                              ),
                            ),
                          ),
                          if (widget.onClose != null)
                            IconButton(
                              tooltip: widget.isDrawer ? '关闭人物资源库' : '隐藏人物资源库',
                              visualDensity: VisualDensity.compact,
                              onPressed: widget.onClose,
                              icon: const Icon(Icons.chevron_left, size: 19),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      child: TextField(
                        controller: _searchController,
                        focusNode: widget.searchFocusNode,
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: '搜索人物...',
                          isDense: true,
                          prefixIcon: const Icon(Icons.search, size: 18),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  tooltip: '清空搜索',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                  icon: const Icon(Icons.close, size: 16),
                                )
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: AppRadius.radiusSm,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xs,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.sm,
                        AppSpacing.xs,
                        AppSpacing.sm,
                        AppSpacing.xs,
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _FilterPill(
                              label: '全部 (${allChars.length})',
                              selected: _filter == CharacterLibraryFilter.all,
                              onTap: () => setState(
                                () => _filter = CharacterLibraryFilter.all,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            _FilterPill(
                              label: '未放置 (${allChars.length - placedCount})',
                              selected:
                                  _filter == CharacterLibraryFilter.unplaced,
                              onTap: () => setState(
                                () => _filter = CharacterLibraryFilter.unplaced,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            _FilterPill(
                              label: '已放置 ($placedCount)',
                              selected:
                                  _filter == CharacterLibraryFilter.placed,
                              onTap: () => setState(
                                () => _filter = CharacterLibraryFilter.placed,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Divider(height: 1, color: borderColor),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Text(
                                  allChars.isEmpty ? '当前世界观暂无人物' : '没有匹配的人物',
                                  style: Theme.of(context).textTheme.bodySmall,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.xs,
                              ),
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final character = filtered[index];
                                final isPlaced = doc.nodes.containsKey(
                                  character.id,
                                );
                                final isSelected = state.session.selectedNodeIds
                                    .contains(character.id);
                                final isLocked =
                                    doc.isWorldLocked || slice.isReadOnly;
                                final row = _CharacterAssetTile(
                                  character: character,
                                  isPlaced: isPlaced,
                                  isSelected: isSelected,
                                  isLocked: isLocked,
                                  onPlace: () =>
                                      widget.onPlaceCharacter(character),
                                  onLocate: () =>
                                      widget.onLocateCharacter(character),
                                );

                                if (isPlaced || isLocked) {
                                  return row;
                                }

                                return OcDraggable<Character>(
                                  data: character,
                                  feedback: Material(
                                    elevation: 4,
                                    borderRadius: AppRadius.radiusMd,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.md,
                                        vertical: AppSpacing.sm,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? AppColors.darkSurface
                                            : AppColors.lightSurface,
                                        borderRadius: AppRadius.radiusMd,
                                        border: Border.all(
                                          color: AppColors.brand,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          OcAvatar(
                                            avatarPath: character.avatarPath,
                                            name: character.name,
                                            gender: character.gender,
                                            size: 28,
                                          ),
                                          const SizedBox(width: AppSpacing.sm),
                                          Text(
                                            character.name,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodyMedium,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  child: row,
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);
    return InkWell(
      borderRadius: AppRadius.radiusSm,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accentTint(isDark)
              : AppColors.surface(isDark),
          borderRadius: AppRadius.radiusSm,
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.6)
                : AppColors.border(isDark),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? accent : AppColors.textSecondary(isDark),
          ),
        ),
      ),
    );
  }
}

class _CharacterAssetTile extends StatelessWidget {
  final Character character;
  final bool isPlaced;
  final bool isSelected;
  final bool isLocked;
  final VoidCallback onPlace;
  final VoidCallback onLocate;

  const _CharacterAssetTile({
    required this.character,
    required this.isPlaced,
    required this.isSelected,
    required this.isLocked,
    required this.onPlace,
    required this.onLocate,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Material(
        color: isSelected ? AppColors.accentTint(isDark) : Colors.transparent,
        borderRadius: AppRadius.radiusSm,
        child: InkWell(
          borderRadius: AppRadius.radiusSm,
          onTap: isPlaced ? onLocate : (isLocked ? null : onPlace),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs + 1,
            ),
            child: Row(
              children: [
                if (isSelected)
                  Container(
                    width: 2.5,
                    height: 24,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: AppRadius.radiusFull,
                    ),
                  ),
                OcAvatar(
                  avatarPath: character.avatarPath,
                  name: character.name,
                  gender: character.gender,
                  size: 30,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        character.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: 13,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      Text(
                        () {
                          final status = isPlaced ? '已在画布' : '未放置';
                          final g = character.gender.trim();
                          if (g.isEmpty) return status;
                          final sym = PedigreeGenderRules.symbol(g);
                          return sym.isEmpty
                              ? '$status · $g'
                              : '$status · $sym $g';
                        }(),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: isPlaced
                              ? AppColors.success
                              : AppColors.textMuted(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isPlaced)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(42, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: onLocate,
                    child: const Text('定位', style: TextStyle(fontSize: 11.5)),
                  )
                else if (!isLocked)
                  IconButton(
                    tooltip: '放置 ${character.name} 到画布',
                    visualDensity: VisualDensity.compact,
                    onPressed: onPlace,
                    icon: const Icon(Icons.add_circle_outline, size: 19),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
