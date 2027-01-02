import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/design/ui/ui.dart';
import 'core/theme/app_theme.dart';
import 'features/main_shell.dart';
import 'features/search/unified_search_dialog.dart';
import 'features/tag/tag_management_page.dart';
import 'features/trash/drafts_page.dart';
import 'features/trash/trash_page.dart';
import 'features/relation_editor/domain/graph_document.dart'
    show GraphWorkspaceMode;
import 'features/relation_editor/presentation/relation_editor_page.dart';
import 'features/settings/settings_page.dart';
import 'features/shell/app_shell_chrome.dart';
import 'features/shell/shell_navigation.dart';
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

String? _requireWorldId(BuildContext context, GoRouterState state) =>
    _parsePositiveInt(state.pathParameters['worldId']) == null ? '/' : null;

/// A place inside a world, shown in a shell on top of the current page.
GoRoute _shellRoute(
  String path,
  ShellTarget Function(int worldId, GoRouterState state) target,
) => GoRoute(
  path: path,
  redirect: _requireWorldId,
  builder: (context, state) => MainShell(
    target: target(_parsePositiveInt(state.pathParameters['worldId'])!, state),
  ),
);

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
      path: '/world/:worldId/family-tree/edit',
      redirect: _requireWorldId,
      builder: (context, state) => RelationEditorPage(
        worldId: _parsePositiveInt(state.pathParameters['worldId'])!,
        canvasId: _parsePositiveInt(state.uri.queryParameters['canvasId']),
        workspaceMode: GraphWorkspaceMode.family,
      ),
    ),
    _shellRoute('/world/:worldId', (id, _) {
      return ShellTarget.tab(id, WorldTab.people);
    }),
    _shellRoute('/world/:worldId/relations', (id, _) {
      return ShellTarget.tab(id, WorldTab.rel);
    }),
    _shellRoute('/world/:worldId/family-tree', (id, _) {
      return ShellTarget.tab(id, WorldTab.rel, familyTree: true);
    }),
    _shellRoute('/world/:worldId/chronicle', (id, state) {
      final eventId = _parsePositiveInt(state.uri.queryParameters['eventId']);
      return eventId != null
          ? ShellTarget.event(id, eventId)
          : ShellTarget.tab(id, WorldTab.time);
    }),
    _shellRoute('/world/:worldId/lore', (id, state) {
      if (state.uri.queryParameters['new'] == '1') {
        return ShellTarget.newLore(id);
      }
      final loreId = _parsePositiveInt(state.uri.queryParameters['loreId']);
      return loreId != null
          ? ShellTarget.lore(id, loreId)
          : ShellTarget.tab(id, WorldTab.lore);
    }),
    _shellRoute('/world/:worldId/knowledge-network', (id, _) {
      return ShellTarget.tab(id, WorldTab.lore, loreNetwork: true);
    }),
    _shellRoute(
      '/world/:worldId/story',
      (id, state) => ShellTarget.story(
        id,
        workId: _parsePositiveInt(state.uri.queryParameters['workId']),
        sceneId: _parsePositiveInt(state.uri.queryParameters['sceneId']),
      ),
    ),
    _shellRoute('/world/:worldId/character/new', (id, _) {
      return ShellTarget.newCharacter(id);
    }),
    GoRoute(
      path: '/world/:worldId/character/:characterId',
      redirect: (context, state) =>
          _parsePositiveInt(state.pathParameters['characterId']) == null
          ? '/'
          : _requireWorldId(context, state),
      builder: (context, state) => MainShell(
        target: ShellTarget.character(
          _parsePositiveInt(state.pathParameters['worldId'])!,
          _parsePositiveInt(state.pathParameters['characterId'])!,
        ),
      ),
    ),
    // Address of the old search page.
    GoRoute(
      path: '/search',
      redirect: (context, state) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openSearch());
        return '/';
      },
    ),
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

/// Opens the search in the shell in front, or over any other page.
void _openSearch() {
  final context = rootNavigatorKey.currentContext;
  if (context == null) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final shell = container.read(shellHostsProvider).frontmost;
  if (shell != null) {
    shell.openSearch();
    return;
  }
  final worldId = container.read(activeWorldIdProvider);
  showUnifiedSearchDialog(
    context,
    activeWorldId: worldId,
    isWorldLocked:
        worldId != null &&
        (container.read(worldByIdProvider(worldId)).value?.isLocked ?? false),
  );
}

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
          _openSearch();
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
          // Not on top of an open dialog.
          Route<void>? top;
          rootNavigatorKey.currentState?.popUntil((route) {
            top = route;
            return true;
          });
          if (top is PopupRoute) return;
          final shell = ref.read(shellHostsProvider).frontmost;
          final worldId = shell != null
              ? shell.shownWorldId
              : ref.read(activeWorldIdProvider);
          if (worldId == null) {
            final container = ProviderScope.containerOf(context, listen: false);
            showUiDialog<Object?>(
              context: ctx,
              builder: (_) => const WorldDialog(),
            ).then((createdId) {
              if (createdId is int && ctx.mounted) {
                openShellTarget(
                  ctx,
                  container,
                  ShellTarget.tab(createdId, WorldTab.people),
                );
              }
            });
            return;
          }
          if (ref.read(worldByIdProvider(worldId)).value?.isLocked ?? false) {
            showUiToast(ctx, '已锁定，解除锁定后才能新建');
            return;
          }
          openShellTarget(
            ctx,
            ProviderScope.containerOf(context, listen: false),
            ShellTarget.newCharacter(worldId),
          );
        }

        void openGraph() {
          if (isEditingText()) return;
          final shell = ref.read(shellHostsProvider).frontmost;
          final worldId = shell != null
              ? shell.shownWorldId
              : ref.read(activeWorldIdProvider);
          if (worldId != null) {
            _router.push('/world/$worldId/graph');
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
          child: _SystemBars(child: child ?? const SizedBox.shrink()),
        );
      },
    );
  }
}

/// Keeps the system bars in the colours of the app, which may be dark while
/// the phone is light, or the other way round.
class _SystemBars extends StatelessWidget {
  final Widget child;

  const _SystemBars({required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final icons = isDark ? Brightness.light : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: icons,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: context.uiColors.bg,
        systemNavigationBarIconBrightness: icons,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          // Since Android 15 the app reaches below the navigation buttons, and
          // the system would back them in the colours of the phone. With
          // gestures there are no buttons, and the sides are reserved instead.
          if (media.viewPadding.bottom > 0 &&
              media.systemGestureInsets.left == 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: media.viewPadding.bottom,
              child: IgnorePointer(
                child: ColoredBox(
                  color: context.uiColors.bg.withValues(alpha: 0.85),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
