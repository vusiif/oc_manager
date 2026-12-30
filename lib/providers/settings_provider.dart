import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'database_provider.dart';
import '../data/database/app_database.dart';
import '../data/database/daos/trash_dao.dart';

// 主题模式
final themeModeProvider = AsyncNotifierProvider<ThemeModeNotifier, ThemeMode>(
  () {
    return ThemeModeNotifier();
  },
);

class ThemeModeNotifier extends AsyncNotifier<ThemeMode> {
  @override
  Future<ThemeMode> build() async {
    final value = await ref.watch(settingsDaoProvider).getValue('theme_mode');
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = AsyncData(mode);
    await ref.read(settingsDaoProvider).setValue('theme_mode', mode.name);
  }
}

const int kMaxTrashRetentionDays = 3650;

/// Days that deleted items stay in the trash; 0 keeps them until the user
/// removes them.
final trashRetentionProvider =
    AsyncNotifierProvider<TrashRetentionNotifier, int>(
      TrashRetentionNotifier.new,
    );

class TrashRetentionNotifier extends AsyncNotifier<int> {
  static const _key = 'trash_retention_days';

  @override
  Future<int> build() async {
    final value = await ref.watch(settingsDaoProvider).getValue(_key);
    final days = int.tryParse(value ?? '');
    return days == null || days < 0 || days > kMaxTrashRetentionDays
        ? TrashDao.defaultAutoDeleteDays
        : days;
  }

  Future<void> setDays(int days) async {
    RangeError.checkValueInInterval(days, 0, kMaxTrashRetentionDays, 'days');
    await ref.read(settingsDaoProvider).setValue(_key, '$days');
    state = AsyncData(days);
  }
}

/// Whether draft characters are left out of the character list and the
/// relation graph. They always stay in the drafts page and in search.
final hideDraftsProvider = AsyncNotifierProvider<HideDraftsNotifier, bool>(
  HideDraftsNotifier.new,
);

class HideDraftsNotifier extends AsyncNotifier<bool> {
  static const _key = 'hide_draft_characters';

  @override
  Future<bool> build() async =>
      await ref.watch(settingsDaoProvider).getValue(_key) == 'true';

  Future<void> setHidden(bool hidden) async {
    state = AsyncData(hidden);
    await ref.read(settingsDaoProvider).setValue(_key, '$hidden');
  }
}

// 基本信息字段
final basicInfoFieldsProvider = FutureProvider<List<BasicInfoField>>((
  ref,
) async {
  final dao = ref.watch(settingsDaoProvider);
  await dao.initDefaultFields();
  return dao.getBasicInfoFields();
});

// 基本信息字段操作
final basicInfoFieldActionsProvider = Provider(
  (ref) => BasicInfoFieldActions(ref),
);

class BasicInfoFieldActions {
  final Ref ref;

  BasicInfoFieldActions(this.ref);

  Future<void> updateVisibility(int id, bool isVisible) async {
    await ref
        .read(settingsDaoProvider)
        .updateBasicInfoField(id, isVisible: isVisible);
    ref.invalidate(basicInfoFieldsProvider);
  }

  Future<void> updateSortOrder(int id, int sortOrder) async {
    await ref
        .read(settingsDaoProvider)
        .updateBasicInfoField(id, sortOrder: sortOrder);
    ref.invalidate(basicInfoFieldsProvider);
  }

  Future<void> addField(String fieldName) async {
    final fields = await ref.read(basicInfoFieldsProvider.future);
    await ref
        .read(settingsDaoProvider)
        .addBasicInfoField(fieldName, sortOrder: fields.length);
    ref.invalidate(basicInfoFieldsProvider);
  }

  Future<void> deleteField(int id) async {
    await ref.read(settingsDaoProvider).deleteBasicInfoField(id);
    ref.invalidate(basicInfoFieldsProvider);
  }
}
