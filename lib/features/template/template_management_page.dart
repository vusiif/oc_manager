import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/template_provider.dart';
import '../search/unified_search_dialog.dart';
import '../shell/app_shell_chrome.dart';
import 'template_dialog.dart';
import 'template_transfer_dialogs.dart';

/// 3.0 Character templates management page (`e4-03`: 人物模板).
class TemplateManagementPage extends ConsumerWidget {
  final VoidCallback? onBack;

  const TemplateManagementPage({super.key, this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final templatesAsync = ref.watch(globalTemplatesProvider);

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShellHeader(
            title: '人物模板',
            onBack: onBack ?? () => Navigator.of(context).maybePop(),
            leadingActions: [
              UiButton.primary(
                label: '新建模板',
                onPressed: () => _showCreateDialog(context, ref),
              ),
            ],
            onSearch: () => showUnifiedSearchDialog(context),
          ),
          Expanded(
            child: templatesAsync.when(
              loading: () => const UiDelayedLoading(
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
              ),
              error: (_, _) => Center(
                child: UiErrorState(
                  onRetry: () => ref.invalidate(globalTemplatesProvider),
                ),
              ),
              data: (templates) {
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
                            '模板决定新人物有哪些资料项。编辑人物时点“套用模板”就能用。',
                            style: AppUiType.body(c, color: c.mute),
                          ),
                          const SizedBox(height: AppUiSpace.s14),
                          if (templates.isEmpty)
                            const UiEmptyState(
                              title: '还没有模板',
                              description: '可以自己建一个，也可以先看看官方模板。',
                              padding: EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 40,
                              ),
                            )
                          else
                            for (final template in templates)
                              _TemplateRow(template: template),
                          const SizedBox(height: AppUiSpace.s22),
                          Wrap(
                            spacing: AppUiSpace.s8,
                            runSpacing: AppUiSpace.s8,
                            children: [
                              UiButton.quiet(
                                label: '添加官方模板',
                                onPressed: () =>
                                    TemplateTransferDialogs.showOfficialPresetsDialog(
                                      context,
                                      ref,
                                    ),
                              ),
                              UiButton.quiet(
                                label: '从文件导入',
                                onPressed: () =>
                                    TemplateTransferDialogs.importFromJsonFile(
                                      context,
                                      ref,
                                    ),
                              ),
                              UiButton.quiet(
                                label: '全部导出',
                                onPressed: () =>
                                    TemplateTransferDialogs.exportTemplates(
                                      context,
                                      ref,
                                    ),
                              ),
                            ],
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

  void _showCreateDialog(BuildContext context, WidgetRef ref) {
    showUiDialog<void>(
      context: context,
      builder: (_) => const TemplateDialog(),
    ).then((_) {
      if (context.mounted) {
        ref.invalidate(globalTemplatesProvider);
      }
    });
  }
}

class _TemplateRow extends ConsumerWidget {
  final Template template;

  const _TemplateRow({required this.template});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.uiColors;
    final fieldsAsync = ref.watch(templateFieldsProvider(template.id));
    final fieldsSummary = fieldsAsync.when(
      data: (fields) =>
          fields.isEmpty ? '还没有资料项' : fields.map((f) => f.fieldName).join('、'),
      loading: () => '…',
      error: (_, _) => '',
    );

    final moreKey = GlobalKey();

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    template.name,
                    style: AppUiType.body(c, weight: FontWeight.w600),
                  ),
                  if (fieldsSummary.isNotEmpty)
                    Text(fieldsSummary, style: AppUiType.caption(c)),
                ],
              ),
            ),
            const SizedBox(width: AppUiSpace.s14),
            UiButton.quiet(
              label: '编辑',
              onPressed: () => _showEditDialog(context, ref),
            ),
            const SizedBox(width: AppUiSpace.s4),
            UiIconButton(
              key: moreKey,
              icon: UiIconName.more,
              color: c.mute,
              semanticLabel: '${template.name}的更多操作',
              onPressed: () {
                showUiMenu(
                  context: context,
                  anchorContext: moreKey.currentContext ?? context,
                  items: [
                    UiMenuItem(
                      label: '导出这个模板',
                      onTap: () => TemplateTransferDialogs.exportTemplates(
                        context,
                        ref,
                        targetTemplates: [template],
                      ),
                    ),
                    UiMenuItem(
                      label: '删除模板',
                      isDanger: true,
                      onTap: () => _confirmDelete(context, ref),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showEditDialog(BuildContext context, WidgetRef ref) {
    showUiDialog<void>(
      context: context,
      builder: (_) => TemplateDialog(template: template),
    ).then((_) {
      if (!context.mounted) return;
      ref.invalidate(globalTemplatesProvider);
      ref.invalidate(templateFieldsProvider(template.id));
    });
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showUiDialog<bool>(
      context: context,
      builder: (dialogCtx) => UiDialog(
        title: '删除模板“${template.name}”？',
        mini: true,
        body: Text('已经建好的人物不受影响。', style: AppUiType.body(dialogCtx.uiColors)),
        actions: [
          UiButton.quiet(
            label: '取消',
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          UiButton.dangerConfirm(
            label: '删除模板',
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(templateActionsProvider).delete(template.id);
      if (!context.mounted) return;
      ref.invalidate(globalTemplatesProvider);
      showUiToast(context, '已删除模板“${template.name}”');
    } catch (e) {
      if (context.mounted) {
        final msg = e is WorldLockedException ? e.toString() : '删除模板失败：$e';
        showUiToast(context, msg);
      }
    }
  }
}
