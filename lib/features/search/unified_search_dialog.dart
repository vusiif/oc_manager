import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/global_search_service.dart';
import '../../core/services/recent_items_service.dart';
import '../../core/util/pinyin_search.dart';
import '../../core/util/wiki_link_parser.dart';
import '../../providers/database_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/world_provider.dart';
import '../settings/backup_restore_dialog.dart';
import '../shell/app_shell_chrome.dart';
import '../shell/shell_navigation.dart';
import '../shell/shortcuts_help_dialog.dart';
import '../world/booklet_export_dialog.dart';
import '../world/chronicle_event_edit_dialog.dart';
import '../world/consistency_checker_dialog.dart';
import '../world/oc_package_dialogs.dart';
import '../world/world_analytics_dialog.dart';
import '../world/world_dialog.dart';

bool _isUnifiedSearchOpen = false;

/// Opens the unified 3.0 search & command dialog (`a-05` / `a-06`).
Future<void> showUnifiedSearchDialog(
  BuildContext context, {
  int? activeWorldId,
  bool isWorldLocked = false,
  String initialQuery = '',
}) async {
  if (_isUnifiedSearchOpen) return;
  _isUnifiedSearchOpen = true;
  _SearchHitEntry? selected;
  try {
    selected = await showGeneralDialog<_SearchHitEntry>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭搜索',
      barrierColor: context.uiColors.shade,
      transitionDuration: Duration.zero,
      pageBuilder: (dialogCtx, _, _) => UnifiedSearchDialog(
        activeWorldId: activeWorldId,
        isWorldLocked: isWorldLocked,
        initialQuery: initialQuery,
      ),
    );
  } finally {
    _isUnifiedSearchOpen = false;
  }

  if (selected != null && context.mounted) {
    final container = ProviderScope.containerOf(context, listen: false);
    await selected.onExecute(context, container);
  }
}

enum _SearchFilterKind {
  all('全部'),
  world('世界观'),
  character('人物'),
  lore('百科'),
  timeline('时间线'),
  story('故事'),
  action('操作');

  final String label;
  const _SearchFilterKind(this.label);

  /// Offered as a filter. Worlds only appear among all results, because the
  /// home page already lists them.
  static final filters = [
    for (final kind in values)
      if (kind != world) kind,
  ];
}

class _SearchHitEntry {
  final _SearchFilterKind kind;
  final String title;
  final String subtitle;
  final List<String> keywords;
  final PinyinMatch? pinyinMatch;
  final FutureOr<void> Function(
    BuildContext context,
    ProviderContainer container,
  )
  onExecute;

  const _SearchHitEntry({
    required this.kind,
    required this.title,
    required this.subtitle,
    this.keywords = const [],
    this.pinyinMatch,
    required this.onExecute,
  });

  _SearchHitEntry withPinyinMatch(PinyinMatch match) => _SearchHitEntry(
    kind: kind,
    title: title,
    subtitle: subtitle,
    keywords: keywords,
    pinyinMatch: match,
    onExecute: onExecute,
  );
}

/// Unified 3.0 Search & Command modal (`#dlg.top` on wide, full-screen on
/// narrow) matching prototype `a-05` and `a-06`.
class UnifiedSearchDialog extends ConsumerStatefulWidget {
  final int? activeWorldId;
  final bool isWorldLocked;
  final String initialQuery;

  const UnifiedSearchDialog({
    super.key,
    this.activeWorldId,
    this.isWorldLocked = false,
    this.initialQuery = '',
  });

  @override
  ConsumerState<UnifiedSearchDialog> createState() =>
      _UnifiedSearchDialogState();
}

class _UnifiedSearchDialogState extends ConsumerState<UnifiedSearchDialog> {
  late final TextEditingController _queryController;
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _listScroll = ScrollController();

  _SearchFilterKind _selectedKind = _SearchFilterKind.all;
  List<_SearchHitEntry> _hits = const [];
  int _selectedIndex = 0;
  bool _onlyThisWorld = false;
  bool _loading = false;
  Timer? _debounce;
  int _version = 0;

  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.initialQuery);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _runSearch(immediate: true);
    }
  }

  @override
  void dispose() {
    _isUnifiedSearchOpen = false;
    _debounce?.cancel();
    _queryController.dispose();
    _inputFocus.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), () {
      _runSearch(immediate: true);
    });
  }

  Future<void> _runSearch({required bool immediate}) async {
    final currentVersion = ++_version;
    final query = _queryController.text.trim();
    final kind = _selectedKind;

    if (mounted) {
      setState(() => _loading = true);
    }

    try {
      final results = await _computeHits(query, kind);
      if (!mounted || currentVersion != _version) return;
      setState(() {
        _hits = results;
        _selectedIndex = 0;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || currentVersion != _version) return;
      setState(() {
        _hits = const [];
        _selectedIndex = 0;
        _loading = false;
      });
    }
  }

  Future<List<_SearchHitEntry>> _computeHits(
    String query,
    _SearchFilterKind kind,
  ) async {
    final db = ref.read(databaseProvider);
    final worldId = widget.activeWorldId ?? ref.read(activeWorldIdProvider);
    final isLocked = widget.isWorldLocked;
    final isWide = context.isUiWide;
    final actions = _buildActions(
      worldId: worldId,
      isLocked: isLocked,
      isWide: isWide,
    );

    if (query.isEmpty) {
      if (kind == _SearchFilterKind.all) {
        final out = <_SearchHitEntry>[];
        final recents = ref.read(recentItemsProvider);
        final recentPeople = recents
            .where((item) => item.type == RecentItemType.character)
            .take(3);
        for (final item in recentPeople) {
          out.add(
            _SearchHitEntry(
              kind: _SearchFilterKind.character,
              title: item.title,
              subtitle: '最近打开',
              onExecute: (ctx, container) => _openCharacter(
                ctx,
                container,
                worldId: item.worldId,
                characterId: item.id,
              ),
            ),
          );
        }
        out.addAll(actions.take(5));
        return out;
      }

      if (kind == _SearchFilterKind.action) {
        return actions;
      }

      // Specific entity category with empty query: list items from current/all worlds.
      final out = <_SearchHitEntry>[];
      switch (kind) {
        case _SearchFilterKind.character:
          final chars = worldId != null
              ? await db.characterDao.getCharactersByWorld(worldId)
              : await db.select(db.characters).get();
          for (final c in chars.take(30)) {
            out.add(
              _SearchHitEntry(
                kind: _SearchFilterKind.character,
                title: c.name.isEmpty ? '未命名' : c.name,
                subtitle: '',
                onExecute: (ctx, container) => _openCharacter(
                  ctx,
                  container,
                  worldId: c.worldId,
                  characterId: c.id,
                ),
              ),
            );
          }
        case _SearchFilterKind.lore:
          final rows = worldId != null
              ? await db.loreDao.getEntitiesByWorld(worldId)
              : await db.select(db.loreEntities).get();
          for (final e in rows.take(30)) {
            out.add(
              _SearchHitEntry(
                kind: _SearchFilterKind.lore,
                title: e.name,
                subtitle: WikiLinkParser.plainText(e.summary),
                onExecute: (ctx, container) => openShellTarget(
                  ctx,
                  container,
                  ShellTarget.lore(e.worldId, e.id),
                ),
              ),
            );
          }
        case _SearchFilterKind.timeline:
          final rows = worldId != null
              ? await db.timelineDao.getEventsByWorld(worldId)
              : await db.select(db.timelineEvents).get();
          for (final ev in rows.take(30)) {
            out.add(
              _SearchHitEntry(
                kind: _SearchFilterKind.timeline,
                title: ev.title,
                subtitle: ev.year,
                onExecute: (ctx, container) => openShellTarget(
                  ctx,
                  container,
                  ShellTarget.event(ev.worldId, ev.id),
                ),
              ),
            );
          }
        case _SearchFilterKind.story:
          final works = worldId != null
              ? await db.storyDao.getWorksByWorld(worldId)
              : await db.select(db.storyWorks).get();
          for (final w in works.take(30)) {
            out.add(
              _SearchHitEntry(
                kind: _SearchFilterKind.story,
                title: w.title,
                subtitle: WikiLinkParser.plainText(w.summary),
                onExecute: (ctx, container) => openShellTarget(
                  ctx,
                  container,
                  ShellTarget.story(w.worldId, workId: w.id),
                ),
              ),
            );
          }
        case _SearchFilterKind.all:
        case _SearchFilterKind.world:
        case _SearchFilterKind.action:
          break;
      }
      return out;
    }

    // Non-empty query: search across all entities + actions.
    final literalHits = <_SearchHitEntry>[];
    final pinyinHits = <_SearchHitEntry>[];
    final lowerQ = query.toLowerCase();
    final pinyinQ = normalizePinyinQuery(query);

    if (kind == _SearchFilterKind.all && !_onlyThisWorld) {
      for (final world in await db.worldDao.getAllWorlds()) {
        if (world.name.toLowerCase().contains(lowerQ)) {
          literalHits.add(
            _SearchHitEntry(
              kind: _SearchFilterKind.world,
              title: world.name,
              subtitle: '',
              onExecute: (ctx, container) => openShellTarget(
                ctx,
                container,
                ShellTarget.tab(world.id, WorldTab.people),
              ),
            ),
          );
        } else if (pinyinQ != null) {
          final m = matchPinyinName(world.name, pinyinQ);
          if (m != null) {
            pinyinHits.add(
              _SearchHitEntry(
                kind: _SearchFilterKind.world,
                title: world.name,
                subtitle: '',
                pinyinMatch: m,
                onExecute: (ctx, container) => openShellTarget(
                  ctx,
                  container,
                  ShellTarget.tab(world.id, WorldTab.people),
                ),
              ),
            );
          }
        }
      }
    }

    if (kind != _SearchFilterKind.action) {
      final rawHits = await GlobalSearchService(
        db,
      ).searchAll(query, worldId: _onlyThisWorld ? widget.activeWorldId : null);
      // Says where a result is when it is not in the world being looked at.
      final worldNames = {
        if (rawHits.any((hit) => hit.worldId != worldId))
          for (final world in await db.worldDao.getAllWorlds())
            if (world.id != worldId) world.id: world.name,
      };
      for (final hit in rawHits) {
        final mappedKind = switch (hit.kind) {
          GlobalSearchEntityKind.character => _SearchFilterKind.character,
          GlobalSearchEntityKind.lore => _SearchFilterKind.lore,
          GlobalSearchEntityKind.timeline => _SearchFilterKind.timeline,
          GlobalSearchEntityKind.storyWork => _SearchFilterKind.story,
          GlobalSearchEntityKind.storyScene => _SearchFilterKind.story,
        };
        if (kind != _SearchFilterKind.all && kind != mappedKind) continue;

        final cleanTitle = _cleanHitTitle(hit);
        final subtitle = [
          ?worldNames[hit.worldId],
          if (!hit.isPinyinMatch) _formatSnippet(hit, query, cleanTitle),
        ].where((part) => part.isNotEmpty).join(' · ');

        final entry = _SearchHitEntry(
          kind: mappedKind,
          title: cleanTitle,
          subtitle: subtitle,
          pinyinMatch: hit.pinyinMatch,
          onExecute: (ctx, container) => _executeGlobalHit(ctx, container, hit),
        );
        if (hit.isPinyinMatch) {
          pinyinHits.add(entry);
        } else {
          literalHits.add(entry);
        }
      }
    }

    if (kind == _SearchFilterKind.all || kind == _SearchFilterKind.action) {
      for (final act in actions) {
        if (act.title.toLowerCase().contains(lowerQ)) {
          literalHits.add(act);
          continue;
        }
        final m = _matchActionByKeywordOrPinyin(act, lowerQ, pinyinQ);
        if (m != null) {
          pinyinHits.add(act.withPinyinMatch(m));
        }
      }
    }

    return _rankHits(literalHits, pinyinHits, lowerQ);
  }

  /// Matches an action via its English/pinyin [keywords] or pinyin of [title].
  PinyinMatch? _matchActionByKeywordOrPinyin(
    _SearchHitEntry act,
    String lowerQ,
    String? pinyinQ,
  ) {
    PinyinMatch? best;
    void consider(PinyinMatch candidate) {
      if (best == null || candidate.compareTo(best!) < 0) {
        best = candidate;
      }
    }

    if (pinyinQ != null) {
      final titleMatch = matchPinyinName(act.title, pinyinQ);
      if (titleMatch != null) consider(titleMatch);
    }

    final kwQuery = pinyinQ ?? (lowerQ.length >= 2 ? lowerQ : null);
    if (kwQuery != null) {
      for (final kw in act.keywords) {
        // Only from the start: "ate" is not meant to find "create".
        if (!kw.startsWith(kwQuery)) continue;
        consider(
          PinyinMatch(
            wholeName: kw == kwQuery,
            fromStart: true,
            syllableTier: 0,
            startIndex: 0,
          ),
        );
      }
    }

    return best;
  }

  /// Puts literal hits before all pinyin/keyword hits. Within literal hits,
  /// exact title matches come first and named entries are kept over body-only
  /// matches when over the limit. Within pinyin hits, whole-name matches come
  /// first, then from-start matches, then full syllables before initials.
  List<_SearchHitEntry> _rankHits(
    List<_SearchHitEntry> literalHits,
    List<_SearchHitEntry> pinyinHits,
    String lowerQuery,
  ) {
    const limit = 30;
    bool isExact(_SearchHitEntry e) => e.title.toLowerCase() == lowerQuery;
    bool isNamed(_SearchHitEntry e) =>
        e.title.toLowerCase().contains(lowerQuery);
    final orderedLiteral = [
      ...literalHits.where(isExact),
      ...literalHits.where((e) => !isExact(e)),
    ];

    final keptLiteral = orderedLiteral.length <= limit
        ? orderedLiteral
        : (() {
            var room = limit - orderedLiteral.where(isNamed).length;
            return [
              for (final e in orderedLiteral)
                if (isNamed(e) || room-- > 0) e,
            ].take(limit).toList();
          })();

    if (keptLiteral.length >= limit || pinyinHits.isEmpty) {
      return keptLiteral;
    }

    final sortedPinyin = List<_SearchHitEntry>.from(pinyinHits)
      ..sort((a, b) => a.pinyinMatch!.compareTo(b.pinyinMatch!));
    return [...keptLiteral, ...sortedPinyin.take(limit - keptLiteral.length)];
  }

  String _cleanHitTitle(GlobalSearchHit hit) {
    if (hit.kind == GlobalSearchEntityKind.timeline &&
        hit.title.contains(' · ')) {
      final parts = hit.title.split(' · ');
      if (parts.length >= 2) return parts.sublist(1).join(' · ');
    }
    return hit.title;
  }

  String _formatSnippet(GlobalSearchHit hit, String query, String title) {
    if (title.toLowerCase().contains(query.toLowerCase())) return '';
    final raw = hit.matchedSnippet
        .replaceAll('[[', '')
        .replaceAll(']]', '')
        .replaceAll('\n', ' ')
        .trim();
    if (raw.isEmpty) return '';
    final idx = raw.toLowerCase().indexOf(query.toLowerCase());
    final cut = idx >= 0
        ? '${idx > 10 ? '…' : ''}${raw.substring((idx - 10).clamp(0, raw.length), (idx + 22).clamp(0, raw.length))}'
        : (raw.length > 32 ? '${raw.substring(0, 32)}…' : raw);
    final label = switch (hit.kind) {
      GlobalSearchEntityKind.character =>
        hit.matchedField.endsWith('小传') ? '小传' : hit.matchedField,
      GlobalSearchEntityKind.lore => '正文',
      GlobalSearchEntityKind.timeline => '内容',
      GlobalSearchEntityKind.storyWork => '简介',
      GlobalSearchEntityKind.storyScene => '正文',
    };
    return '$label：$cut';
  }

  List<_SearchHitEntry> _buildActions({
    required int? worldId,
    required bool isLocked,
    required bool isWide,
  }) {
    final out = <_SearchHitEntry>[];
    if (worldId != null) {
      if (!isLocked) {
        out.addAll([
          _SearchHitEntry(
            kind: _SearchFilterKind.action,
            title: '新建人物',
            subtitle: '',
            keywords: const [
              'character',
              'oc',
              'person',
              'people',
              'renwu',
              'juese',
              'new',
              'add',
              'create',
              'xinjian',
            ],
            onExecute: (ctx, container) => openShellTarget(
              ctx,
              container,
              ShellTarget.newCharacter(worldId),
            ),
          ),
          _SearchHitEntry(
            kind: _SearchFilterKind.action,
            title: '新建词条',
            subtitle: '',
            keywords: const [
              'lore',
              'wiki',
              'encyclopedia',
              'entry',
              'baike',
              'citiao',
              'didian',
              'zuzhi',
              'new',
              'add',
              'create',
              'xinjian',
            ],
            onExecute: (ctx, container) =>
                openShellTarget(ctx, container, ShellTarget.newLore(worldId)),
          ),
          _SearchHitEntry(
            kind: _SearchFilterKind.action,
            title: '记一件事',
            subtitle: '',
            keywords: const [
              'chronicle',
              'timeline',
              'event',
              'biannianshi',
              'shijian',
              'shijianxian',
              'jiyijianshi',
              'new',
              'add',
            ],
            onExecute: (ctx, container) async {
              final chars = await container
                  .read(databaseProvider)
                  .characterDao
                  .getCharactersByWorld(worldId);
              if (!ctx.mounted) return;
              await showUiDialog<void>(
                context: ctx,
                builder: (_) => ChronicleEventEditDialog(
                  worldId: worldId,
                  characters: chars,
                ),
              );
            },
          ),
        ]);
      }
      out.addAll([
        _SearchHitEntry(
          kind: _SearchFilterKind.action,
          title: '打开关系图',
          subtitle: '',
          keywords: const [
            'relation',
            'graph',
            'canvas',
            'guanxi',
            'guanxitu',
            'tupu',
          ],
          onExecute: (ctx, container) => openShellTarget(
            ctx,
            container,
            ShellTarget.tab(worldId, WorldTab.rel),
          ),
        ),
        _SearchHitEntry(
          kind: _SearchFilterKind.action,
          title: '打开家谱',
          subtitle: '',
          keywords: const [
            'family',
            'pedigree',
            'tree',
            'jiapu',
            'puxi',
            'qinzi',
          ],
          onExecute: (ctx, container) => openShellTarget(
            ctx,
            container,
            ShellTarget.tab(worldId, WorldTab.rel, familyTree: true),
          ),
        ),
        _SearchHitEntry(
          kind: _SearchFilterKind.action,
          title: '统计',
          subtitle: '',
          keywords: const [
            'analytics',
            'stats',
            'statistics',
            'tongji',
            'dapan',
            'shuju',
            'fenxi',
          ],
          onExecute: (ctx, container) async {
            final world = await container
                .read(databaseProvider)
                .worldDao
                .getWorldById(worldId);
            if (!ctx.mounted) return;
            await WorldAnalyticsDialog.show(
              ctx,
              worldId: worldId,
              worldName: world.name,
            );
          },
        ),
        _SearchHitEntry(
          kind: _SearchFilterKind.action,
          title: '检查设定矛盾',
          subtitle: '',
          keywords: const [
            'consistency',
            'check',
            'conflict',
            'yizhixing',
            'jiancha',
            'chongtu',
            'maodun',
          ],
          onExecute: (ctx, container) async {
            final world = await container
                .read(databaseProvider)
                .worldDao
                .getWorldById(worldId);
            if (!ctx.mounted) return;
            await ConsistencyCheckerDialog.show(
              ctx,
              worldId: worldId,
              worldName: world.name,
            );
          },
        ),
        _SearchHitEntry(
          kind: _SearchFilterKind.action,
          title: '导出设定集',
          subtitle: '',
          keywords: const [
            'booklet',
            'export',
            'html',
            'markdown',
            'daochu',
            'shedingji',
          ],
          onExecute: (ctx, container) async {
            final world = await container
                .read(databaseProvider)
                .worldDao
                .getWorldById(worldId);
            if (!ctx.mounted) return;
            await BookletExportDialog.show(ctx, world);
          },
        ),
        _SearchHitEntry(
          kind: _SearchFilterKind.action,
          title: '分享这个世界观',
          subtitle: '',
          keywords: const [
            'ocpkg',
            'package',
            'share',
            'export',
            'fenxiang',
            'daochu',
            'dabao',
          ],
          onExecute: (ctx, container) async {
            final world = await container
                .read(databaseProvider)
                .worldDao
                .getWorldById(worldId);
            if (!ctx.mounted) return;
            await OcPackageExportDialog.show(ctx, world);
          },
        ),
      ]);
    }

    out.addAll([
      _SearchHitEntry(
        kind: _SearchFilterKind.action,
        title: '新建世界观',
        subtitle: '',
        keywords: const [
          'world',
          'create',
          'new',
          'add',
          'chuangjian',
          'chuanjian',
          'shijieguan',
          'xinjian',
        ],
        onExecute: (ctx, container) async {
          final createdId = await showUiDialog<Object?>(
            context: ctx,
            builder: (_) => const WorldDialog(),
          );
          if (createdId is int && ctx.mounted) {
            await openShellTarget(
              ctx,
              container,
              ShellTarget.tab(createdId, WorldTab.people),
            );
          }
        },
      ),
      if (!isLocked)
        _SearchHitEntry(
          kind: _SearchFilterKind.action,
          title: '导入分享包',
          subtitle: '',
          keywords: const ['import', 'daoru', 'ocpkg', 'package', 'load'],
          onExecute: (ctx, _) =>
              OcPackageImportDialog.show(ctx, targetWorldId: worldId),
        ),
      _SearchHitEntry(
        kind: _SearchFilterKind.action,
        title: '备份与恢复',
        subtitle: '',
        keywords: const ['backup', 'restore', 'beifen', 'huifu'],
        onExecute: (ctx, _) => BackupRestoreDialog.show(ctx),
      ),
      _SearchHitEntry(
        kind: _SearchFilterKind.action,
        title: '切换深色 / 浅色',
        subtitle: '',
        keywords: const [
          'theme',
          'dark',
          'light',
          'mode',
          'zhuti',
          'qiehuan',
          'shense',
          'qianse',
        ],
        onExecute: (ctx, container) async {
          final current =
              container.read(themeModeProvider).value ?? ThemeMode.system;
          final next = current == ThemeMode.dark
              ? ThemeMode.light
              : ThemeMode.dark;
          await container.read(themeModeProvider.notifier).setThemeMode(next);
          if (ctx.mounted) {
            showUiToast(ctx, next == ThemeMode.dark ? '已切换为深色' : '已切换为浅色');
          }
        },
      ),
      _SearchHitEntry(
        kind: _SearchFilterKind.action,
        title: '标签',
        subtitle: '',
        keywords: const ['tag', 'tags', 'biaoqian', 'manage'],
        onExecute: (ctx, _) => ctx.push('/tags'),
      ),
      _SearchHitEntry(
        kind: _SearchFilterKind.action,
        title: '人物模板',
        subtitle: '',
        keywords: const ['template', 'templates', 'moban', 'fields'],
        onExecute: (ctx, _) => ctx.push('/templates'),
      ),
      _SearchHitEntry(
        kind: _SearchFilterKind.action,
        title: '草稿箱',
        subtitle: '',
        keywords: const ['draft', 'drafts', 'caogao', 'caogaoxiang', 'sketch'],
        onExecute: (ctx, _) => ctx.push('/drafts'),
      ),
      _SearchHitEntry(
        kind: _SearchFilterKind.action,
        title: '回收站',
        subtitle: '',
        keywords: const ['trash', 'bin', 'huishouzhan', 'delete', 'restore'],
        onExecute: (ctx, _) => ctx.push('/trash'),
      ),
      if (isWide)
        _SearchHitEntry(
          kind: _SearchFilterKind.action,
          title: '快捷键',
          subtitle: '',
          keywords: const [
            'shortcut',
            'shortcuts',
            'hotkey',
            'keys',
            'help',
            'kuaijiejian',
          ],
          onExecute: (ctx, _) => showShortcutsHelpDialog(ctx),
        ),
      _SearchHitEntry(
        kind: _SearchFilterKind.action,
        title: '设置',
        subtitle: '',
        keywords: const [
          'settings',
          'shezhi',
          'backup',
          'beifen',
          'config',
          'preferences',
        ],
        onExecute: (ctx, _) => ctx.push('/settings'),
      ),
    ]);

    return out;
  }

  void _openCharacter(
    BuildContext context,
    ProviderContainer container, {
    required int worldId,
    required int characterId,
  }) {
    container
        .read(recentItemsProvider.notifier)
        .recordCharacterById(worldId, characterId);
    openShellTarget(
      context,
      container,
      ShellTarget.character(worldId, characterId),
    );
  }

  void _executeGlobalHit(
    BuildContext context,
    ProviderContainer container,
    GlobalSearchHit hit,
  ) {
    switch (hit.kind) {
      case GlobalSearchEntityKind.character:
        _openCharacter(
          context,
          container,
          worldId: hit.worldId,
          characterId: hit.entityId,
        );
      case GlobalSearchEntityKind.lore:
        openShellTarget(
          context,
          container,
          ShellTarget.lore(hit.worldId, hit.entityId),
        );
      case GlobalSearchEntityKind.timeline:
        openShellTarget(
          context,
          container,
          ShellTarget.event(hit.worldId, hit.entityId),
        );
      case GlobalSearchEntityKind.storyWork:
        openShellTarget(
          context,
          container,
          ShellTarget.story(hit.worldId, workId: hit.entityId),
        );
      case GlobalSearchEntityKind.storyScene:
        openShellTarget(
          context,
          container,
          ShellTarget.story(hit.worldId, sceneId: hit.entityId),
        );
    }
  }

  void _moveSelection(int delta) {
    if (_hits.isEmpty) return;
    setState(() {
      _selectedIndex = (_selectedIndex + delta + _hits.length) % _hits.length;
    });
    if (_listScroll.hasClients) {
      const approxRowHeight = 52.0;
      final target = (_selectedIndex * approxRowHeight).clamp(
        0.0,
        _listScroll.position.maxScrollExtent,
      );
      _listScroll.jumpTo(target);
    }
  }

  void _activateSelected() {
    if (_hits.isEmpty || _selectedIndex >= _hits.length) return;
    Navigator.of(context).pop(_hits[_selectedIndex]);
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final composing = _queryController.value.composing;
    final isComposing = composing.isValid && !composing.isCollapsed;

    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveSelection(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveSelection(-1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (isComposing) return KeyEventResult.ignored;
      _activateSelected();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (isComposing) return KeyEventResult.ignored;
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;
    final hPad = isWide ? 22.0 : AppUiSize.pagePadNarrow;

    final body = Column(
      mainAxisSize: isWide ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppUiSize.dialogHeaderMinHeight,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(hPad, 14, 12, 6),
            child: Row(
              children: [
                Expanded(child: Text('搜索', style: AppUiType.dialogTitle(c))),
                UiIconButton(
                  icon: UiIconName.close,
                  semanticLabel: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
        // Input + filter strip
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiTextField(
                controller: _queryController,
                focusNode: _inputFocus,
                autofocus: true,
                placeholder: '找人物、词条、故事，或者要做的事',
                onChanged: _onQueryChanged,
                onSubmitted: (_) => _activateSelected(),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (
                      var i = 0;
                      i < _SearchFilterKind.filters.length;
                      i++
                    ) ...[
                      if (i > 0) const SizedBox(width: AppUiSpace.s8),
                      UiFilterChip(
                        label: _SearchFilterKind.filters[i].label,
                        selected: _selectedKind == _SearchFilterKind.filters[i],
                        onPressed: () {
                          setState(() {
                            _selectedKind = _SearchFilterKind.filters[i];
                          });
                          _runSearch(immediate: true);
                          _inputFocus.requestFocus();
                        },
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.activeWorldId != null &&
                  _queryController.text.trim().isNotEmpty)
                UiCheckbox(
                  label: '只搜这个世界观',
                  value: _onlyThisWorld,
                  onChanged: (value) {
                    setState(() => _onlyThisWorld = value);
                    _runSearch(immediate: true);
                    _inputFocus.requestFocus();
                  },
                ),
              const SizedBox(height: AppUiSpace.s8),
            ],
          ),
        ),
        // Results list
        Flexible(
          fit: isWide ? FlexFit.loose : FlexFit.tight,
          child: _buildHitsList(c, hPad),
        ),
      ],
    );

    final dialogCard = Material(
      color: c.card,
      borderRadius: isWide ? AppUiRadius.brDialog : BorderRadius.zero,
      clipBehavior: Clip.antiAlias,
      child: Focus(onKeyEvent: _handleKeyEvent, child: body),
    );

    if (!isWide) {
      return SafeArea(child: SizedBox.expand(child: dialogCard));
    }

    final screenH = MediaQuery.sizeOf(context).height;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 64, 24, 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: AppUiSize.dialogWidth,
            maxHeight: (screenH - 88).clamp(240.0, 680.0),
          ),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              borderRadius: AppUiRadius.brDialog,
              boxShadow: [
                BoxShadow(
                  color: Color(0x59000000),
                  blurRadius: 60,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: dialogCard,
          ),
        ),
      ),
    );
  }

  Widget _buildHitsList(AppUiColors c, double hPad) {
    if (_loading && _hits.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 20),
        child: const UiDelayedLoading(
          placeholder: UiSkeleton(height: 50, borderRadius: AppUiRadius.input),
        ),
      );
    }

    if (_hits.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(hPad + 12, 18, hPad + 12, 24),
        child: Text('没有找到，换个词试试。', style: AppUiType.body(c, color: c.mute)),
      );
    }

    return ListView.builder(
      controller: _listScroll,
      shrinkWrap: context.isUiWide,
      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 20),
      itemCount: _hits.length,
      itemBuilder: (context, index) {
        final hit = _hits[index];
        final isSelected = index == _selectedIndex;
        return _SearchHitRow(
          hit: hit,
          selected: isSelected,
          onHover: () {
            if (_selectedIndex != index) {
              setState(() => _selectedIndex = index);
            }
          },
          onTap: () => Navigator.of(context).pop(hit),
        );
      },
    );
  }
}

class _SearchHitRow extends StatelessWidget {
  final _SearchHitEntry hit;
  final bool selected;
  final VoidCallback onHover;
  final VoidCallback onTap;

  const _SearchHitRow({
    required this.hit,
    required this.selected,
    required this.onHover,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      button: true,
      selected: selected,
      label: '${hit.title}，${hit.kind.label}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => onHover(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected ? c.fill : Colors.transparent,
                borderRadius: AppUiRadius.brInput,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            hit.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppUiType.body(c, weight: FontWeight.w600),
                          ),
                          if (hit.subtitle.isNotEmpty)
                            Text(
                              hit.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppUiType.caption(c),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppUiSpace.s14),
                    Text(hit.kind.label, style: AppUiType.caption(c)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
