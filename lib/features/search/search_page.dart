import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/character_status.dart';
import '../../core/services/global_search_service.dart';
import '../../data/database/app_database.dart';
import '../../providers/database_provider.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _searchController = TextEditingController();
  List<_SearchResultItem> _results = [];
  List<World> _worlds = [];
  bool _isSearching = false;
  String? _errorMessage;

  Timer? _debounceTimer;
  int _queryVersion = 0;

  int? _selectedWorldId;
  int? _selectedStatusCode;

  @override
  void initState() {
    super.initState();
    _loadWorlds();
  }

  Future<void> _loadWorlds() async {
    final db = ref.read(databaseProvider);
    final worlds = await db.worldDao.getAllWorlds();
    if (mounted) {
      setState(() => _worlds = worlds);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      _executeSearch();
    });
  }

  Future<void> _executeSearch() async {
    final keyword = _searchController.text.trim();
    if (keyword.isEmpty) {
      ++_queryVersion;
      setState(() {
        _results = [];
        _isSearching = false;
        _errorMessage = null;
      });
      return;
    }

    final currentVersion = ++_queryVersion;
    setState(() {
      _isSearching = true;
      _errorMessage = null;
    });

    try {
      final db = ref.read(databaseProvider);
      final rawHits = await GlobalSearchService(db).searchAll(
        keyword,
        worldId: _selectedWorldId,
        characterStatus: _selectedStatusCode,
      );

      final worldMap = {for (final w in _worlds) w.id: w.name};

      final items = rawHits.map((h) {
        return _SearchResultItem(
          hit: h,
          worldName: worldMap[h.worldId] ?? '未知世界观',
        );
      }).toList();

      if (mounted && currentVersion == _queryVersion) {
        setState(() {
          _results = items;
          _isSearching = false;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted && currentVersion == _queryVersion) {
        setState(() {
          _isSearching = false;
          _errorMessage = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Restoring a backup replaces the database.
    ref.listen(databaseProvider, (_, _) async {
      _selectedWorldId = null;
      await _loadWorlds();
      if (mounted) await _executeSearch();
    });
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          label: '全局搜索输入框',
          textField: true,
          child: TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              hintText: '搜索人物、小传、标签、阵营、百科、编年史与故事场景...',
              border: InputBorder.none,
            ),
            autofocus: true,
            onChanged: _onSearchChanged,
          ),
        ),
        actions: [
          if (_searchController.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear),
              tooltip: '清空搜索词',
              onPressed: () {
                _searchController.clear();
                _debounceTimer?.cancel();
                ++_queryVersion;
                setState(() {
                  _results = [];
                  _isSearching = false;
                  _errorMessage = null;
                });
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // Filter Chips Section
          _buildFilterChipsBar(),

          const Divider(height: 1),
          if (_searchController.text.trim().isNotEmpty && !_isSearching)
            Semantics(
              liveRegion: true,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerLow.withValues(alpha: 0.6),
                child: Text(
                  '找到 ${_results.length} 条匹配结果',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),

          // Content Area
          Expanded(
            child: _isSearching
                ? const Center(child: CircularProgressIndicator())
                : _errorMessage != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 56,
                            color: Theme.of(context).colorScheme.error,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '搜索失败：$_errorMessage',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _executeSearch,
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('重试'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _results.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _searchController.text.isEmpty
                              ? Icons.search
                              : Icons.search_off,
                          size: 64,
                          color: Colors.grey,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _searchController.text.isEmpty
                              ? '输入关键字（姓名、小传、自定义字段、标签、阵营、百科与故事）检索'
                              : '没有找到匹配的结果',
                          style: const TextStyle(
                            fontSize: 16,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _results.length,
                    itemBuilder: (context, index) {
                      final item = _results[index];
                      final hit = item.hit;
                      final char = hit.characterResult?.character;
                      final statusConfig = char != null
                          ? CharacterCreationStatus.find(char.status)
                          : null;

                      final IconData? kindIcon = switch (hit.kind) {
                        GlobalSearchEntityKind.character => null,
                        GlobalSearchEntityKind.lore => Icons.menu_book_outlined,
                        GlobalSearchEntityKind.timeline =>
                          Icons.timeline_rounded,
                        GlobalSearchEntityKind.storyScene =>
                          Icons.movie_creation_outlined,
                      };

                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: Theme.of(
                              context,
                            ).colorScheme.outlineVariant.withValues(alpha: 0.5),
                          ),
                        ),
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          leading: CircleAvatar(
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.primaryContainer,
                            child: kindIcon != null
                                ? Icon(
                                    kindIcon,
                                    size: 18,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onPrimaryContainer,
                                  )
                                : Text(
                                    hit.title.isNotEmpty ? hit.title[0] : '?',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onPrimaryContainer,
                                    ),
                                  ),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  hit.title,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  item.worldName,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.primary
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    hit.matchedField,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    hit.matchedSnippet,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          trailing: statusConfig != null
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusConfig.color.withValues(
                                      alpha: 0.15,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: statusConfig.color.withValues(
                                        alpha: 0.4,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    statusConfig.label,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: statusConfig.color,
                                    ),
                                  ),
                                )
                              : const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.push(hit.route),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChipsBar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          // World filter chips
          Text(
            '世界观：',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          FilterChip(
            label: const Text('全部', style: TextStyle(fontSize: 12)),
            selected: _selectedWorldId == null,
            onSelected: (_) {
              setState(() => _selectedWorldId = null);
              _executeSearch();
            },
          ),
          const SizedBox(width: 6),
          for (final w in _worlds) ...[
            FilterChip(
              label: Text(w.name, style: const TextStyle(fontSize: 12)),
              selected: _selectedWorldId == w.id,
              onSelected: (selected) {
                setState(() => _selectedWorldId = selected ? w.id : null);
                _executeSearch();
              },
            ),
            const SizedBox(width: 6),
          ],

          const SizedBox(width: 12),
          Text(
            '状态：',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          FilterChip(
            label: const Text('全部', style: TextStyle(fontSize: 12)),
            selected: _selectedStatusCode == null,
            onSelected: (_) {
              setState(() => _selectedStatusCode = null);
              _executeSearch();
            },
          ),
          const SizedBox(width: 6),
          for (final s in CharacterCreationStatus.all) ...[
            FilterChip(
              label: Text(s.label, style: const TextStyle(fontSize: 12)),
              selected: _selectedStatusCode == s.code,
              onSelected: (selected) {
                setState(() => _selectedStatusCode = selected ? s.code : null);
                _executeSearch();
              },
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}

class _SearchResultItem {
  final GlobalSearchHit hit;
  final String worldName;

  _SearchResultItem({required this.hit, required this.worldName});
}
