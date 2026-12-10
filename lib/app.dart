import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/theme/app_theme.dart';
import 'features/command_palette/command_palette_dialog.dart';
import 'features/main_shell.dart';
import 'features/search/search_page.dart';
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
import 'features/world/world_dialog.dart';
import 'providers/settings_provider.dart';
import 'providers/world_provider.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final _router = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (context, state) => const MainShell()),
    GoRoute(
      path: '/world/:worldId/graph',
      builder: (context, state) {
        final worldId =
            int.tryParse(state.pathParameters['worldId'] ?? '') ?? 0;
        final canvasId = int.tryParse(
          state.uri.queryParameters['canvasId'] ?? '',
        );
        return RelationEditorPage(worldId: worldId, canvasId: canvasId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/graph-v2',
      redirect: (context, state) {
        final worldId = state.pathParameters['worldId'] ?? '0';
        final canvasId = state.uri.queryParameters['canvasId'];
        if (canvasId != null && canvasId.isNotEmpty) {
          return '/world/$worldId/graph?canvasId=$canvasId';
        }
        return '/world/$worldId/graph';
      },
    ),
    GoRoute(
      path: '/world/:worldId/family-tree',
      builder: (context, state) {
        final worldId =
            int.tryParse(state.pathParameters['worldId'] ?? '') ?? 0;
        final canvasId = int.tryParse(
          state.uri.queryParameters['canvasId'] ?? '',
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
      builder: (context, state) {
        final worldId =
            int.tryParse(state.pathParameters['worldId'] ?? '') ?? 0;
        return ChroniclePage(worldId: worldId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/lore',
      builder: (context, state) {
        final worldId =
            int.tryParse(state.pathParameters['worldId'] ?? '') ?? 0;
        return LoreEncyclopediaPage(worldId: worldId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/knowledge-network',
      builder: (context, state) {
        final worldId =
            int.tryParse(state.pathParameters['worldId'] ?? '') ?? 0;
        return KnowledgeNetworkPage(worldId: worldId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/story',
      builder: (context, state) {
        final worldId =
            int.tryParse(state.pathParameters['worldId'] ?? '') ?? 0;
        return StoryWorkbenchPage(worldId: worldId);
      },
    ),
    GoRoute(
      path: '/world/:worldId/character/:characterId',
      builder: (context, state) {
        final worldId =
            int.tryParse(state.pathParameters['worldId'] ?? '') ?? 0;
        final characterId =
            int.tryParse(state.pathParameters['characterId'] ?? '') ?? 0;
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

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeModeAsync = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'OC Manager',
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      themeMode: themeModeAsync.valueOrNull ?? ThemeMode.system,
      routerConfig: _router,
      builder: (context, child) {
        bool isEditingText() {
          final w = FocusManager.instance.primaryFocus?.context?.widget;
          return w is EditableText;
        }

        void openCmdPalette() {
          final ctx = rootNavigatorKey.currentContext;
          if (ctx != null) showCommandPalette(ctx);
        }

        void openHelp() {
          final ctx = rootNavigatorKey.currentContext;
          if (ctx != null) showShortcutsHelpDialog(ctx);
        }

        void openSearch() {
          if (isEditingText()) return;
          _router.push('/search');
        }

        void openNewEntity() {
          if (isEditingText()) return;
          final ctx = rootNavigatorKey.currentContext;
          if (ctx == null) return;
          final activeWorldId = ref.read(activeWorldIdProvider);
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
            const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                openCmdPalette,
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
                openCmdPalette,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                openSearch,
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
                openSearch,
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
