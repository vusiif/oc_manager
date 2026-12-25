import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/world_lock_guard.dart';
import '../../data/database/app_database.dart';
import '../../providers/lore_provider.dart';
import '../world/lore_entity_detail_dialog.dart';

/// 角色所属势力、地点归属、随身装备、种族与能力展示区块 (LORE-002 ~ LORE-006)
class CharacterLoreSection extends ConsumerWidget {
  final int worldId;
  final int characterId;

  const CharacterLoreSection({
    super.key,
    required this.worldId,
    required this.characterId,
  });

  void _showLinkLoreDialog(
    BuildContext context,
    List<LoreEntity> allLores,
    Set<int> alreadyLinkedLoreIds,
  ) {
    final available = allLores
        .where((l) => !alreadyLinkedLoreIds.contains(l.id))
        .toList();

    if (available.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前世界观暂无未关联的百科条目或势力。')));
      return;
    }

    showDialog<void>(
      context: context,
      builder: (_) => _LinkLoreDialog(
        worldId: worldId,
        characterId: characterId,
        available: available,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final affiliationsAsync = ref.watch(characterLoresProvider(characterId));
    final affiliations = affiliationsAsync.valueOrNull ?? [];

    final allLoresAsync = ref.watch(loreEntitiesByWorldProvider(worldId));
    final allLores = allLoresAsync.valueOrNull ?? [];
    final alreadyLinkedIds = affiliations.map((a) => a.lore.id).toSet();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.account_balance_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '所属势力与地点归属 / 随身装备 / 种族与能力 (${affiliations.length})',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                TextButton.icon(
                  onPressed: () =>
                      _showLinkLoreDialog(context, allLores, alreadyLinkedIds),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('关联'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
            const Divider(),
            if (affiliations.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Center(
                  child: Text(
                    '尚未归属任何势力、种族、地点、装备或能力，点击右上角快速关联。',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: affiliations.map((aff) {
                  final lore = aff.lore;
                  final rel = aff.relation;
                  final typeConfig = LoreEntityType.fromKey(lore.entityType);

                  return InputChip(
                    avatar: Icon(
                      typeConfig.icon,
                      size: 16,
                      color: typeConfig.color,
                    ),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            lore.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: typeConfig.color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            rel.role,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: typeConfig.color,
                            ),
                          ),
                        ),
                      ],
                    ),
                    onPressed: () {
                      LoreEntityDetailDialog.show(context, entity: lore);
                    },
                    onDeleted: () async {
                      try {
                        await ref
                            .read(loreActionsProvider)
                            .unlinkCharacter(
                              loreId: lore.id,
                              characterId: characterId,
                            );
                      } catch (e) {
                        if (context.mounted) {
                          final msg = e is WorldLockedException
                              ? e.toString()
                              : '解除百科关联失败: $e';
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(msg),
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.error,
                            ),
                          );
                        }
                      }
                    },
                    deleteIconColor: theme.colorScheme.outline,
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }
}

class _LinkLoreDialog extends ConsumerStatefulWidget {
  final int worldId;
  final int characterId;
  final List<LoreEntity> available;

  const _LinkLoreDialog({
    required this.worldId,
    required this.characterId,
    required this.available,
  });

  @override
  ConsumerState<_LinkLoreDialog> createState() => _LinkLoreDialogState();
}

class _LinkLoreDialogState extends ConsumerState<_LinkLoreDialog> {
  static const _defaultRoles = {'成员', '常驻', '持有者', '纯血统', '精通修习'};

  late int _selectedLoreId;
  late final TextEditingController _roleController;
  bool _saving = false;

  static String _defaultRoleFor(String entityType) {
    switch (entityType) {
      case 'faction':
        return '成员';
      case 'item':
        return '持有者';
      case 'race':
        return '纯血统';
      case 'ability':
        return '精通修习';
      default:
        return '常驻';
    }
  }

  @override
  void initState() {
    super.initState();
    final first = widget.available.first;
    _selectedLoreId = first.id;
    _roleController = TextEditingController(
      text: _defaultRoleFor(first.entityType),
    );
  }

  @override
  void dispose() {
    _roleController.dispose();
    super.dispose();
  }

  Future<void> _submit(LoreEntity selectedLore) async {
    if (_saving) return;
    setState(() => _saving = true);
    final role = _roleController.text.trim().isEmpty
        ? _defaultRoleFor(selectedLore.entityType)
        : _roleController.text.trim();
    try {
      await ref
          .read(loreActionsProvider)
          .linkCharacter(
            worldId: widget.worldId,
            loreId: _selectedLoreId,
            characterId: widget.characterId,
            role: role,
          );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        final msg = e is WorldLockedException ? e.toString() : '关联百科设定失败: $e';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedLore = widget.available.firstWhere(
      (l) => l.id == _selectedLoreId,
    );

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Icon(
            Icons.shield_outlined,
            color: Theme.of(context).colorScheme.primary,
            size: 22,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '关联百科设定 (势力 / 地点 / 装备 / 种族 / 能力)',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<int>(
                initialValue: _selectedLoreId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '选择百科实体 / 组织 / 装备 / 种族 / 能力 *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: widget.available.map((l) {
                  final typeConfig = LoreEntityType.fromKey(l.entityType);
                  return DropdownMenuItem<int>(
                    value: l.id,
                    child: Row(
                      children: [
                        Icon(
                          typeConfig.icon,
                          size: 16,
                          color: typeConfig.color,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${l.name} (${typeConfig.label})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: _saving
                    ? null
                    : (val) {
                        if (val != null) {
                          setState(() {
                            _selectedLoreId = val;
                            final newLore = widget.available.firstWhere(
                              (l) => l.id == val,
                            );
                            if (_defaultRoles.contains(
                              _roleController.text.trim(),
                            )) {
                              _roleController.text = _defaultRoleFor(
                                newLore.entityType,
                              );
                            }
                          });
                        }
                      },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _roleController,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: selectedLore.entityType == 'faction'
                      ? '组织身份 / 职务'
                      : selectedLore.entityType == 'item'
                      ? '佩戴角色 / 身份'
                      : selectedLore.entityType == 'race'
                      ? '种族血脉 / 身份'
                      : selectedLore.entityType == 'ability'
                      ? '能力掌握 / 境界'
                      : '地理关联 / 身份',
                  hintText: selectedLore.entityType == 'faction'
                      ? '如：领袖、副会长、军团长、成员'
                      : selectedLore.entityType == 'item'
                      ? '如：持有者、锻造工匠、守护使者'
                      : selectedLore.entityType == 'race'
                      ? '如：纯血统、混血后裔、始祖、王室血脉'
                      : selectedLore.entityType == 'ability'
                      ? '如：创造宗师、大成境界、精通修习、血脉传承'
                      : '如：出生地、常驻、领主、隐士',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : () => _submit(selectedLore),
          child: const Text('关联'),
        ),
      ],
    );
  }
}
