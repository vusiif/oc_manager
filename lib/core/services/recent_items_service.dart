import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/database/daos/settings_dao.dart';
import '../../providers/character_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/world_provider.dart';

/// Entity kind tracked by [RecentItemsNotifier].
enum RecentItemType { world, character }

/// Represents a recently accessed or pinned workspace item.
class RecentItem {
  final RecentItemType type;
  final int id;
  final int worldId;
  final String title;
  final String subtitle;
  final bool isPinned;
  final DateTime accessedAt;

  const RecentItem({
    required this.type,
    required this.id,
    required this.worldId,
    required this.title,
    this.subtitle = '',
    this.isPinned = false,
    required this.accessedAt,
  });

  String get uniqueKey => '${type.name}:$id';

  RecentItem copyWith({
    String? title,
    String? subtitle,
    bool? isPinned,
    DateTime? accessedAt,
  }) {
    return RecentItem(
      type: type,
      id: id,
      worldId: worldId,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      isPinned: isPinned ?? this.isPinned,
      accessedAt: accessedAt ?? this.accessedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'id': id,
    'worldId': worldId,
    'title': title,
    'subtitle': subtitle,
    'isPinned': isPinned,
    'accessedAt': accessedAt.toIso8601String(),
  };

  static RecentItem? fromJson(Map<String, dynamic> map) {
    final typeName = map['type'] as String?;
    final id = map['id'] as int?;
    final worldId = map['worldId'] as int?;
    final title = map['title'] as String?;
    if (typeName == null || id == null || worldId == null || title == null) {
      return null;
    }
    final type = RecentItemType.values
        .where((e) => e.name == typeName)
        .firstOrNull;
    if (type == null) return null;

    final rawDate = map['accessedAt'] as String?;
    final accessedAt =
        (rawDate != null ? DateTime.tryParse(rawDate) : null) ?? DateTime.now();

    return RecentItem(
      type: type,
      id: id,
      worldId: worldId,
      title: title,
      subtitle: (map['subtitle'] as String?) ?? '',
      isPinned: (map['isPinned'] as bool?) ?? false,
      accessedAt: accessedAt,
    );
  }
}

/// Pure helpers for managing recent & pinned workspace items.
class RecentItemsLogic {
  static const int defaultMaxUnpinned = 12;

  /// Inserts or updates [item] at the top while preserving pinned state.
  static List<RecentItem> upsertItem(
    List<RecentItem> current,
    RecentItem item, {
    int maxUnpinned = defaultMaxUnpinned,
  }) {
    final existing = current
        .where((e) => e.uniqueKey == item.uniqueKey)
        .firstOrNull;
    final merged = item.copyWith(
      isPinned: item.isPinned || (existing?.isPinned ?? false),
    );

    final filtered = current
        .where((e) => e.uniqueKey != item.uniqueKey)
        .toList();
    final updated = [merged, ...filtered];

    final pinned = updated.where((e) => e.isPinned).toList();
    final unpinned = updated
        .where((e) => !e.isPinned)
        .take(maxUnpinned)
        .toList();
    return [...pinned, ...unpinned];
  }

  /// Toggles pin status for an item identified by [uniqueKey].
  static List<RecentItem> togglePin(
    List<RecentItem> current,
    String uniqueKey,
  ) {
    final updated = current.map((e) {
      if (e.uniqueKey == uniqueKey) {
        return e.copyWith(isPinned: !e.isPinned);
      }
      return e;
    }).toList();
    final pinned = updated.where((e) => e.isPinned).toList();
    final unpinned = updated.where((e) => !e.isPinned).toList();
    return [...pinned, ...unpinned];
  }

  /// Serializes items into JSON string.
  static String encode(List<RecentItem> items) {
    return jsonEncode(items.map((e) => e.toJson()).toList());
  }

  /// Decodes JSON string defensively, ignoring malformed entries.
  static List<RecentItem> decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final result = <RecentItem>[];
      for (final entry in decoded) {
        if (entry is Map<String, dynamic>) {
          final parsed = RecentItem.fromJson(entry);
          if (parsed != null) result.add(parsed);
        } else if (entry is Map) {
          final parsed = RecentItem.fromJson(Map<String, dynamic>.from(entry));
          if (parsed != null) result.add(parsed);
        }
      }
      return result;
    } catch (_) {
      return [];
    }
  }
}

/// Riverpod notifier persisting recent & pinned items in SettingsDao.
class RecentItemsNotifier extends Notifier<List<RecentItem>> {
  static const _settingsKey = 'recent_items_v1';

  late Future<void> _loaded;

  @override
  List<RecentItem> build() {
    _loaded = _load(ref, ref.watch(settingsDaoProvider));
    return const [];
  }

  /// Applies [change] to the saved items. Before they are loaded, a change
  /// would be lost or, worse, overwrite all of them.
  Future<void> _update(
    List<RecentItem> Function(List<RecentItem> items) change,
  ) async {
    await _loaded;
    if (!ref.mounted) return;
    state = change(state);
    await _persist();
  }

  Future<void> _load(Ref ref, SettingsDao dao) async {
    try {
      final raw = await dao.getValue(_settingsKey);
      if (!ref.mounted) return;
      state = RecentItemsLogic.decode(raw);
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      await ref
          .read(settingsDaoProvider)
          .setValue(_settingsKey, RecentItemsLogic.encode(state));
    } catch (_) {}
  }

  Future<void> recordWorld({
    required int worldId,
    required String worldName,
  }) async {
    final item = RecentItem(
      type: RecentItemType.world,
      id: worldId,
      worldId: worldId,
      title: worldName,
      subtitle: '世界观',
      accessedAt: DateTime.now(),
    );
    await _update((items) => RecentItemsLogic.upsertItem(items, item));
  }

  Future<void> recordCharacter({
    required int characterId,
    required int worldId,
    required String characterName,
    String worldName = '',
  }) async {
    final item = RecentItem(
      type: RecentItemType.character,
      id: characterId,
      worldId: worldId,
      title: characterName,
      subtitle: worldName.isNotEmpty ? worldName : '人物档案',
      accessedAt: DateTime.now(),
    );
    await _update((items) => RecentItemsLogic.upsertItem(items, item));
  }

  Future<void> togglePin(String uniqueKey) async {
    await _update((items) => RecentItemsLogic.togglePin(items, uniqueKey));
  }

  Future<void> removeItem(String uniqueKey) async {
    await _update(
      (items) => items.where((e) => e.uniqueKey != uniqueKey).toList(),
    );
  }

  Future<void> clearUnpinned() async {
    await _update((items) => items.where((e) => e.isPinned).toList());
  }

  /// Resolves world name from provider and records access.
  Future<void> recordWorldById(int worldId) async {
    try {
      final world = await ref.read(worldByIdProvider(worldId).future);
      if (!ref.mounted) return;
      await recordWorld(worldId: world.id, worldName: world.name);
    } catch (_) {}
  }

  /// Resolves character & world names from providers and records access.
  Future<void> recordCharacterById(int worldId, int characterId) async {
    try {
      final char = await ref.read(characterByIdProvider(characterId).future);
      final world = await ref.read(worldByIdProvider(worldId).future);
      if (!ref.mounted) return;
      await recordCharacter(
        characterId: char.id,
        worldId: worldId,
        characterName: char.name,
        worldName: world.name,
      );
    } catch (_) {}
  }
}

final recentItemsProvider =
    NotifierProvider<RecentItemsNotifier, List<RecentItem>>(
      RecentItemsNotifier.new,
    );

final _existingRecentCharacterIdsProvider = StreamProvider<Set<int>>((ref) {
  final ids = ref
      .watch(recentItemsProvider)
      .where((e) => e.type == RecentItemType.character)
      .map((e) => e.id)
      .toList();
  return ref.watch(characterDaoProvider).watchExistingIds(ids);
});

/// Recent items whose world or character still exists.
///
/// Deleted entries are hidden instead of removed, so restoring one from the
/// trash also brings back its recent entry and pin.
final visibleRecentItemsProvider = Provider<List<RecentItem>>((ref) {
  final items = ref.watch(recentItemsProvider);
  if (items.isEmpty) return const [];

  final worlds = ref.watch(worldsProvider).value;
  final characterIds = ref.watch(_existingRecentCharacterIdsProvider).value;
  if (worlds == null || characterIds == null) return const [];

  final worldIds = worlds.map((w) => w.id).toSet();
  return items
      .where(
        (e) =>
            worldIds.contains(e.worldId) &&
            (e.type == RecentItemType.world || characterIds.contains(e.id)),
      )
      .toList();
});
