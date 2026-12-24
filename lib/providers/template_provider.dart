import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart';
import '../core/services/world_lock_guard.dart';
import '../data/database/app_database.dart';
import 'database_provider.dart';

final templatesByWorldProvider = FutureProvider.family<List<Template>, int>((
  ref,
  worldId,
) {
  return ref.watch(templateDaoProvider).getTemplatesByWorld(worldId);
});

final globalTemplatesProvider = FutureProvider<List<Template>>((ref) {
  return ref.watch(templateDaoProvider).getGlobalTemplates();
});

final templateFieldsProvider = FutureProvider.family<List<TemplateField>, int>((
  ref,
  templateId,
) {
  return ref.watch(templateDaoProvider).getTemplateFields(templateId);
});

final templateActionsProvider = Provider((ref) => TemplateActions(ref));

class TemplateActions {
  final Ref _ref;

  TemplateActions(this._ref);

  Future<Template?> _getTemplateOrNull(int templateId) {
    final db = _ref.read(databaseProvider);
    return (db.select(
      db.templates,
    )..where((t) => t.id.equals(templateId))).getSingleOrNull();
  }

  Future<void> _assertWorldUnlockedIfScoped(int? worldId) async {
    if (worldId != null) {
      await WorldLockGuard.assertUnlocked(_ref.read(databaseProvider), worldId);
    }
  }

  void _invalidateTemplateProviders({int? worldId, int? templateId}) {
    if (worldId != null) {
      _ref.invalidate(templatesByWorldProvider(worldId));
    } else {
      _ref.invalidate(globalTemplatesProvider);
    }
    if (templateId != null) {
      _ref.invalidate(templateFieldsProvider(templateId));
    }
  }

  Future<int> create({required String name, int? worldId}) async {
    await _assertWorldUnlockedIfScoped(worldId);
    final id = await _ref
        .read(templateDaoProvider)
        .createTemplate(
          TemplatesCompanion(name: Value(name), worldId: Value(worldId)),
        );
    _invalidateTemplateProviders(worldId: worldId);
    return id;
  }

  Future<bool> update(int id, String name) async {
    final template = await _ref.read(templateDaoProvider).getTemplateById(id);
    await _assertWorldUnlockedIfScoped(template.worldId);
    final updated = await _ref
        .read(templateDaoProvider)
        .updateTemplate(
          TemplatesCompanion(
            id: Value(id),
            name: Value(name),
            worldId: Value(template.worldId),
          ),
        );
    _invalidateTemplateProviders(worldId: template.worldId, templateId: id);
    return updated;
  }

  Future<void> delete(int id) async {
    final template = await _getTemplateOrNull(id);
    await _assertWorldUnlockedIfScoped(template?.worldId);
    await _ref.read(templateDaoProvider).deleteTemplate(id);
    _invalidateTemplateProviders(worldId: template?.worldId, templateId: id);
    if (template == null) {
      _ref.invalidate(templatesByWorldProvider);
    }
  }

  Future<int> addField({
    required int templateId,
    required String fieldName,
    required String fieldType,
    String? defaultValue,
    int sortOrder = 0,
  }) async {
    final template = await _getTemplateOrNull(templateId);
    await _assertWorldUnlockedIfScoped(template?.worldId);
    final id = await _ref
        .read(templateDaoProvider)
        .createTemplateField(
          TemplateFieldsCompanion(
            templateId: Value(templateId),
            fieldName: Value(fieldName),
            fieldType: Value(fieldType),
            defaultValue: Value(defaultValue),
            sortOrder: Value(sortOrder),
          ),
        );
    _invalidateTemplateProviders(
      worldId: template?.worldId,
      templateId: templateId,
    );
    return id;
  }

  Future<void> removeField(int fieldId) async {
    final db = _ref.read(databaseProvider);
    final field = await (db.select(
      db.templateFields,
    )..where((f) => f.id.equals(fieldId))).getSingleOrNull();
    Template? template;
    if (field != null) {
      template = await _getTemplateOrNull(field.templateId);
      await _assertWorldUnlockedIfScoped(template?.worldId);
    }
    await _ref.read(templateDaoProvider).deleteTemplateField(fieldId);
    if (field != null) {
      _invalidateTemplateProviders(
        worldId: template?.worldId,
        templateId: field.templateId,
      );
    } else {
      _ref.invalidate(templateFieldsProvider);
      _ref.invalidate(templatesByWorldProvider);
      _ref.invalidate(globalTemplatesProvider);
    }
  }
}
