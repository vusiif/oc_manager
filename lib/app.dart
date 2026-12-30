import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/design/ui/ui.dart';
import 'core/theme/app_theme.dart';
import 'features/main_shell.dart';
import 'features/search/search_page.dart';
import 'features/search/unified_search_dialog.dart';
import 'features/tag/tag_management_page.dart';
import 'features/trash/drafts_page.dart';
import 'features/trash/trash_page.dart';
import 'features/relation_editor/domain/graph_document.dart'
    show GraphWorkspaceMode;
import 'features/relation_editor/presentation/relation_editor_page.dart';
import 'features/world/chronicle_page.dart';
import 'features/world/lore_encyclopedia_page.dart';
import 'features/world/knowledge_network/knowledge_network_page.dart';
import 'features/story/story_workbench_page.dart';
import 'features/character/character_detail_page.dart';
import 'features/character/character_dialog.dart';
import 'features/settings/settings_page.dart';
import 'features/shell/shortcuts_help_dialog.dart';
import 'features/template/template_management_page.dart';
import 'features/update/update_dialogs.dart';
import 'features/world/world_dialog.dart';
import 'providers/settings_provider.dart';
import 'providers/trash_provider.dart';
import 'providers/world_provider.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

int? _parsePositiveInt(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parsed = int.tryParse(raw);
  return (parsed != null && parsed > 0) ? parsed : null;
}

final _router = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (context, state) => const MainShell()),
    GoRoute(
      path: '/world/:worldId/graph',
      redirect: (context, state) =>
          _parsePositiveInt(state.pathParameters['worldId']) == null
          ? '/'
          : null,
      builder: (context, state) {
        final worldId = _parsePositiveInt(state.pathParameters['worldId'])!;
        final canvasId = _parsePositiveInt(
          state.uri.queryParameters['canvasId'],
        );
        return RelationEditorPage(worldId: worldId, canvasId: canvasId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/graph-v2',
      redirect: (context, state) {
        final worldId = _parsePositiveInt(state.pathParameters['worldId']);
        if (worldId == null) return '/';
        final canvasId = _parsePositiveInt(
          state.uri.queryParameters['canvasId'],
        );
        return Uri(
          path: '/world/$worldId/graph',
          queryParameters: canvasId != null ? {'canvasId': '$canvasId'} : null,
        ).toString();
      },
    ),
    GoRoute(
      path: '/world/:worldId/family-tree',
      redirect: (context, state) =>
          _parsePositiveInt(state.pathParameters['worldId']) == null
          ? '/'
          : null,
      builder: (context, state) {
        final worldId = _parsePositiveInt(state.pathParameters['worldId'])!;
        final canvasId = _parsePositiveInt(
          state.uri.queryParameters['canvasId'],
        );
        return RelationEditorPage(
          worldId: worldId,
          canvasId: canvasId,
          workspaceMode: GraphWorkspaceMode.family,
        );
      },
    ),
    GoRoute(
      path: '/world/:worldId/chronicle',
      redirect: (context, state) =>
          _parsePositiveInt(state.pathParameters['worldId']) == null
          ? '/'
          : null,
      builder: (context, state) {
        final worldId = _parsePositiveInt(state.pathParameters['worldId'])!;
        return ChroniclePage(worldId: worldId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/lore',
      redirect: (context, state) =>
          _parsePositiveInt(state.pathParameters['worldId']) == null
          ? '/'
          : null,
      builder: (context, state) {
        final worldId = _parsePositiveInt(state.pathParameters['worldId'])!;
        return LoreEncyclopediaPage(worldId: worldId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/knowledge-network',
      redirect: (context, state) =>
          _parsePositiveInt(state.pathParameters['worldId']) == null
          ? '/'
          : null,
      builder: (context, state) {
        final worldId = _parsePositiveInt(state.pathParameters['worldId'])!;
        return KnowledgeNetworkPage(worldId: worldId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/story',
      redirect: (context, state) =>
          _parsePositiveInt(state.pathParameters['worldId']) == null
          ? '/'
          : null,
      builder: (context, state) {
        final worldId = _parsePositiveInt(state.pathParameters['worldId'])!;
        return StoryWorkbenchPage(worldId: worldId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/character/:characterId',
      redirect: (context, state) =>
          (_parsePositiveInt(state.pathParameters['worldId']) == null ||
              _parsePositiveInt(state.pathParameters['characterId']) == null)
          ? '/'
          : null,
      builder: (context, state) {
        final worldId = _parsePositiveInt(state.pathParameters['worldId'])!;
        final characterId = _parsePositiveInt(
          state.pathParameters['characterId'],
        )!;
        return CharacterDetailPage(worldId: worldId, characterId: characterId);
      },
    ),
    GoRoute(path: '/search', builder: (context, state) => const SearchPage()),
    GoRoute(
      path: '/tags',
      builder: (context, state) => const TagManagementPage(),
    ),
    GoRoute(path: '/drafts', builder: (context, state) => const DraftsPage()),
    GoRoute(path: '/trash', builder: (context, state) => const TrashPage()),
    GoRoute(
      path: '/settings',
      builder: (context, state) => const SettingsPage(),
    ),
    GoRoute(
      path: '/templates',
      builder: (context, state) => const TemplateManagementPage(),
    ),
  ],
);

class App extends ConsumerStatefulWidget {
  /// Whether to look for a new version on startup. Off by default so that tests
  /// never go online.
  final bool checkForUpdates;

  const App({super.key, this.checkForUpdates = false});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> {
  bool _didRunStartupCleanup = false;
  bool _isHelpDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_didRunStartupCleanup || !mounted) return;
      _didRunStartupCleanup = true;
      _runStartupTrashCleanup();
      if (widget.checkForUpdates) {
        runStartupUpdateCheck(
          ProviderScope.containerOf(context, listen: false),
          () => rootNavigatorKey.currentContext,
        );
      }
    });
  }

  Future<void> _runStartupTrashCleanup() async {
    try {
      if (!mounted) return;
      await ref.read(trashActionsProvider).cleanExpiredTrash();
    } catch (_) {
      // Auto-cleanup must never block first frame or crash startup/tests.
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeModeAsync = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'OC Manager',
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      themeMode: themeModeAsync.value ?? ThemeMode.system,
      routerConfig: _router,
      builder: (context, child) {
        bool isEditingText() {
          final ctx = FocusManager.instance.primaryFocus?.context;
          if (ctx == null) return false;
          return ctx.widget is EditableText ||
              ctx.findAncestorWidgetOfExactType<EditableText>() != null;
        }

        void openUnifiedSearch({required bool respectTextFocus}) {
          if (respectTextFocus && isEditingText()) return;
          final ctx = rootNavigatorKey.currentContext;
          if (ctx == null) return;
          final activeWorldId = ref.read(activeWorldIdProvider);
          final isLocked = activeWorldId != null
              ? (ref.read(worldByIdProvider(activeWorldId)).value?.isLocked ??
                    false)
              : false;
          showUnifiedSearchDialog(
            ctx,
            activeWorldId: activeWorldId,
            isWorldLocked: isLocked,
          );
        }

        void openHelp() {
          if (_isHelpDialogOpen) return;
          final ctx = rootNavigatorKey.currentContext;
          if (ctx == null) return;
          _isHelpDialogOpen = true;
          showShortcutsHelpDialog(ctx).whenComplete(() {
            _isHelpDialogOpen = false;
          });
        }

        void openNewEntity() {
          if (isEditingText()) return;
          final ctx = rootNavigatorKey.currentContext;
          if (ctx == null) return;
          final activeWorldId = ref.read(activeWorldIdProvider);
          if (activeWorldId != null) {
            final isLocked =
                ref.read(worldByIdProvider(activeWorldId)).value?.isLocked ??
                false;
            if (isLocked) {
              showUiToast(ctx, '已锁定，解除锁定后才能新建');
              return;
            }
          }
          showDialog(
            context: ctx,
            builder: (_) => activeWorldId != null
                ? CharacterDialog(worldId: activeWorldId)
                : const WorldDialog(),
          );
        }

        void openGraph() {
          if (isEditingText()) return;
          final activeWorldId = ref.read(activeWorldIdProvider);
          if (activeWorldId != null) {
            _router.push('/world/$activeWorldId/graph');
          }
        }

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
                openUnifiedSearch(respectTextFocus: false),
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
                openUnifiedSearch(respectTextFocus: false),
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
                openUnifiedSearch(respectTextFocus: true),
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () =>
                openUnifiedSearch(respectTextFocus: true),
            const SingleActivator(LogicalKeyboardKey.keyN, control: true):
                openNewEntity,
            const SingleActivator(LogicalKeyboardKey.keyN, meta: true):
                openNewEntity,
            const SingleActivator(LogicalKeyboardKey.keyG, control: true):
                openGraph,
            const SingleActivator(LogicalKeyboardKey.keyG, meta: true):
                openGraph,
            const SingleActivator(LogicalKeyboardKey.f1): openHelp,
            const SingleActivator(LogicalKeyboardKey.slash, control: true):
                openHelp,
            const SingleActivator(LogicalKeyboardKey.slash, meta: true):
                openHelp,
          },
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
