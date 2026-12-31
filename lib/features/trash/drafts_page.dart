import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/world_provider.dart';
import '../search/unified_search_dialog.dart';
import '../shell/app_shell_chrome.dart';
import 'trash_retention_dialog.dart';

/// 3.0 Drafts page (`e4-06`: 草稿箱).
class DraftsPage extends ConsumerStatefulWidget {
  final VoidCallback? onBack;

  const DraftsPage({super.key, this.onBack});

  @override
  ConsumerState<DraftsPage> createState() => _DraftsPageState();
}

class _DraftsPageState extends ConsumerState<DraftsPage> {
  late Future<List<Character>> _draftsFuture;

  @override
  void initState() {
    super.initState();
    _draftsFuture = _loadDrafts();
  }

  Future<List<Character>> _loadDrafts() {
    return ref.read(characterDaoProvider).getDraftCharacters();
  }

  void _refreshDrafts() {
    setState(() {
      _draftsFuture = _loadDrafts();
    });
  }

  void _showError(Object error, {required String prefix}) {
    if (!mounted) return;
    final message = error is WorldLockedException
        ? error.toString()
        : '$prefix：$error';
    showUiToast(context, message);
  }

  Future<void> _publishDraft(Character character) async {
    try {
      // The page may be gone by the time "撤销" is tapped.
      final container = ProviderScope.containerOf(context, listen: false);
      await ref.read(characterActionsProvider).updateStatus(character.id, 0);
      if (!mounted) return;
      _refreshDrafts();
      showUiToast(
        context,
        '“${character.name}”已移出草稿箱',
        actionLabel: '撤销',
        onAction: () async {
          try {
            await container
                .read(characterActionsProvider)
                .updateStatus(character.id, 1);
            if (mounted) _refreshDrafts();
          } catch (e) {
            _showError(e, prefix: '撤销失败');
          }
        },
      );
    } catch (e) {
      _showError(e, prefix: '移出草稿箱失败');
    }
  }

  Future<void> _confirmDelete(Character character) async {
    final notice = await trashMoveNotice(ref);
    if (!mounted) return;
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除“${character.name}”？',
        mini: true,
        body: Text(notice, style: AppUiType.body(dialogCtx.uiColors)),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '移到回收站',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(characterActionsProvider).delete(character.id);
      if (!mounted) return;
      _refreshDrafts();
      showUiToast(context, '“${character.name}”已移到回收站');
    } catch (e) {
      _showError(e, prefix: '删除草稿失败');
    }
  }

  Future<void> _openCharacter(Character draft) async {
    if (GoRouter.maybeOf(context) == null) return;
    await context.push('/world/${draft.worldId}/character/${draft.id}');
    if (mounted) {
      _refreshDrafts();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Restoring a backup replaces the database.
    ref.listen(databaseProvider, (_, _) => _refreshDrafts());
    final c = context.uiColors;
    final pad = context.uiPagePad;

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(
            title: '草稿箱',
            onBack: widget.onBack ?? () => Navigator.of(context).maybePop(),
            onSearch: () => showUnifiedSearchDialog(context),
          ),
          Expanded(
            child: FutureBuilder<List<Character>>(
              future: _draftsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const UiDelayedLoading(
                    placeholder: Padding(
                      padding: EdgeInsets.all(AppUiSpace.s22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          UiSkeleton(height: 56),
                          SizedBox(height: AppUiSpace.s14),
                          UiSkeleton(height: 56),
                        ],
                      ),
                    ),
                  );
                }

                if (snapshot.hasError) {
                  return Center(child: UiErrorState(onRetry: _refreshDrafts));
                }

                final drafts = snapshot.data ?? const <Character>[];
                if (drafts.isEmpty) {
                  return const Center(
                    child: UiEmptyState(
                      title: '没有草稿',
                      description: '状态设为“草稿”的人物会出现在这里。',
                    ),
                  );
                }

                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(pad, 10, pad, 48),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 736),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '所有世界观里还是“草稿”的人物。',
                            style: AppUiType.body(c, color: c.mute),
                          ),
                          const SizedBox(height: AppUiSpace.s14),
                          for (final draft in drafts)
                            _DraftRow(
                              draft: draft,
                              onOpen: () => _openCharacter(draft),
                              onPublish: () => _publishDraft(draft),
                              onDelete: () => _confirmDelete(draft),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DraftRow extends ConsumerStatefulWidget {
  final Character draft;
  final VoidCallback onOpen;
  final VoidCallback onPublish;
  final VoidCallback onDelete;

  const _DraftRow({
    required this.draft,
    required this.onOpen,
    required this.onPublish,
    required this.onDelete,
  });

  @override
  ConsumerState<_DraftRow> createState() => _DraftRowState();
}

class _DraftRowState extends ConsumerState<_DraftRow> {
  final GlobalKey _moreKey = GlobalKey();
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final draft = widget.draft;
    final worldName =
        ref.watch(worldByIdProvider(draft.worldId)).value?.name ?? '';

    final personTile = Semantics(
      button: true,
      label: worldName.isNotEmpty ? '${draft.name}，$worldName' : draft.name,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onOpen();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpen,
          child: UiFocusRing(
            show: _focused,
            borderRadius: AppUiRadius.input,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: UiAvatar(
                      isDraft: true,
                      avatarPath: draft.avatarPath,
                      name: draft.name,
                      size: 44,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          draft.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppUiType.body(c, weight: FontWeight.w600),
                        ),
                        if (worldName.isNotEmpty)
                          Text(
                            worldName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppUiType.caption(c),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        UiButton.quiet(label: '不再是草稿', onPressed: widget.onPublish),
        const SizedBox(width: AppUiSpace.s4),
        UiIconButton(
          key: _moreKey,
          icon: UiIconName.more,
          color: c.mute,
          semanticLabel: '${draft.name}的更多操作',
          onPressed: () {
            showUiMenu(
              context: context,
              anchorContext: _moreKey.currentContext ?? context,
              items: [
                UiMenuItem(
                  label: '删除人物',
                  isDanger: true,
                  onTap: widget.onDelete,
                ),
              ],
            );
          },
        ),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWideRow = constraints.maxWidth >= 460;
            if (isWideRow) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: personTile),
                  const SizedBox(width: AppUiSpace.s14),
                  actions,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                personTile,
                const SizedBox(height: AppUiSpace.s8),
                actions,
              ],
            );
          },
        ),
      ),
    );
  }
}
