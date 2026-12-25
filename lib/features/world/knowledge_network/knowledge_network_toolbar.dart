import 'package:material_ui/material_ui.dart';

import '../../../core/design/design_tokens.dart';
import 'knowledge_network_layout_engine.dart';
import 'knowledge_network_models.dart';

class KnowledgeNetworkToolbar extends StatelessWidget {
  final bool isDark;
  final String? worldName;
  final double currentScale;
  final NetworkLayoutMode currentLayout;
  final KnowledgeNetworkFilterState filterState;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<NetworkLayoutMode> onLayoutChanged;
  final VoidCallback onResetViewport;
  final VoidCallback onOpenFilter;
  final VoidCallback onClearFilter;

  const KnowledgeNetworkToolbar({
    super.key,
    required this.isDark,
    required this.worldName,
    required this.currentScale,
    required this.currentLayout,
    required this.filterState,
    required this.searchController,
    required this.onSearchChanged,
    required this.onLayoutChanged,
    required this.onResetViewport,
    required this.onOpenFilter,
    required this.onClearFilter,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final isNarrow = availableWidth < 720;

        final backButton = IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: '返回',
          visualDensity: isNarrow ? VisualDensity.compact : null,
          onPressed: () => Navigator.maybePop(context),
        );

        final titleBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Flexible(
                  child: Text(
                    '知识网络 · 全景图谱',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.brand.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      worldName ?? 'World',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.brand,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '多维度实体知识图谱 (缩放: ${(currentScale * 100).toInt()}%)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        );

        final searchField = SizedBox(
          height: 36,
          child: TextField(
            controller: searchController,
            decoration: InputDecoration(
              hintText: '搜索实体...',
              hintStyle: const TextStyle(fontSize: 12),
              prefixIcon: const Icon(Icons.search, size: 16),
              suffixIcon: searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 14),
                      onPressed: () {
                        searchController.clear();
                        onSearchChanged('');
                      },
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark ? Colors.white24 : Colors.black12,
                ),
              ),
            ),
            style: const TextStyle(fontSize: 12),
            onChanged: onSearchChanged,
          ),
        );

        final layoutButton = PopupMenuButton<NetworkLayoutMode>(
          initialValue: currentLayout,
          tooltip: '排布模式',
          icon: Icon(currentLayout.icon, color: AppColors.brand),
          onSelected: onLayoutChanged,
          itemBuilder: (context) => [
            for (final mode in NetworkLayoutMode.values)
              PopupMenuItem(
                value: mode,
                child: Row(
                  children: [
                    Icon(
                      mode.icon,
                      size: 18,
                      color: mode == currentLayout ? AppColors.brand : null,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      mode.label,
                      style: TextStyle(
                        color: mode == currentLayout ? AppColors.brand : null,
                        fontWeight: mode == currentLayout
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );

        final filterButton = IconButton(
          icon: Badge(
            isLabelVisible:
                filterState.searchQuery.isNotEmpty ||
                filterState.focusedNodeId != null ||
                filterState.enabledNodeTypes.length <
                    NetworkNodeType.values.length ||
                filterState.enabledEdgeTypes.length <
                    NetworkEdgeType.values.length,
            backgroundColor: AppColors.brand,
            child: const Icon(Icons.filter_list_rounded),
          ),
          tooltip: '图谱维度过滤',
          visualDensity: isNarrow ? VisualDensity.compact : null,
          onPressed: onOpenFilter,
        );

        final resetButton = IconButton(
          icon: const Icon(Icons.center_focus_strong_rounded),
          tooltip: '视口重置居中',
          visualDensity: isNarrow ? VisualDensity.compact : null,
          onPressed: onResetViewport,
        );

        return Container(
          margin: const EdgeInsets.all(12),
          padding: EdgeInsets.symmetric(
            horizontal: isNarrow ? 10 : 16,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF1E293B).withValues(alpha: 0.94)
                : Colors.white.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: isDark ? Colors.white12 : Colors.black12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: isNarrow
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        backButton,
                        const SizedBox(width: 4),
                        Expanded(child: titleBlock),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: searchField),
                        const SizedBox(width: 4),
                        layoutButton,
                        filterButton,
                        resetButton,
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    backButton,
                    const SizedBox(width: 8),
                    Flexible(child: titleBlock),
                    const Spacer(),
                    SizedBox(width: 180, child: searchField),
                    const SizedBox(width: 10),
                    layoutButton,
                    filterButton,
                    resetButton,
                  ],
                ),
        );
      },
    );
  }
}
