import 'dart:convert';
import '../../../data/database/app_database.dart';

/// 世界观百科实体（地点、组织、物品、种族、能力规则等）版本历史快照模型 (HISTORY-004)
class LoreSnapshot {
  final int schemaVersion;
  final String source; // 'manual', 'auto', 'restore_backup', 'legacy'
  final bool isMilestone;
  final String? note;
  final String name;
  final String
  entityType; // 'location', 'organization', 'item', 'race', 'rule', 'concept'
  final String summary;
  final String content;
  final String? coverImagePath;
  final int? parentId;
  final Map<String, String> customFields;
  final List<String> tags;
  final DateTime timestamp;

  const LoreSnapshot({
    this.schemaVersion = 1,
    this.source = 'manual',
    this.isMilestone = false,
    this.note,
    required this.name,
    required this.entityType,
    this.summary = '',
    required this.content,
    this.coverImagePath,
    this.parentId,
    this.customFields = const {},
    this.tags = const [],
    required this.timestamp,
  });

  /// 从当前数据库实体构建快照
  factory LoreSnapshot.fromEntity(
    LoreEntity entity, {
    String source = 'manual',
    bool isMilestone = false,
    String? note,
  }) {
    // 解析 tags：同时支持 JSON 数组与逗号/中文逗号/顿号/换行分隔的字符串
    List<String> parsedTags = [];
    final rawTags = entity.tags.trim();
    if (rawTags.isNotEmpty) {
      bool parsedAsJsonList = false;
      if (rawTags.startsWith('[')) {
        try {
          final dynamic decoded = jsonDecode(rawTags);
          if (decoded is List) {
            parsedTags = decoded
                .map((e) => e?.toString().trim() ?? '')
                .where((e) => e.isNotEmpty)
                .toList();
            parsedAsJsonList = true;
          }
        } catch (_) {}
      }
      if (!parsedAsJsonList) {
        parsedTags = rawTags
            .split(RegExp(r'[,，、\r\n]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    }

    // 解析 customFields
    Map<String, String> parsedFields = {};
    if (entity.customFields.trim().isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(entity.customFields);
        if (decoded is Map) {
          parsedFields = {
            for (final entry in decoded.entries)
              if (entry.key != null)
                entry.key.toString(): entry.value?.toString() ?? '',
          };
        }
      } catch (_) {}
    }

    return LoreSnapshot(
      schemaVersion: 1,
      source: source,
      isMilestone: isMilestone,
      note: note,
      name: entity.name,
      entityType: entity.entityType,
      summary: entity.summary,
      content: entity.content,
      coverImagePath: entity.coverImagePath,
      parentId: entity.parentId,
      customFields: parsedFields,
      tags: parsedTags,
      timestamp: DateTime.now(),
    );
  }

  /// 序列化为 JSON 字符串以便存入 EntityRevisions.content
  String toJsonString() {
    final map = {
      '_snapshot_type': 'lore_v1',
      'schemaVersion': schemaVersion,
      'source': source,
      'isMilestone': isMilestone,
      'note': note,
      'name': name,
      'entityType': entityType,
      'summary': summary,
      'content': content,
      'coverImagePath': coverImagePath,
      'parentId': parentId,
      'customFields': customFields,
      'tags': tags,
      'timestamp': timestamp.toIso8601String(),
    };
    return jsonEncode(map);
  }

  /// 从字符串解析。若是 JSON 则解析为结构化快照，否则降级为旧版纯文本正文快照
  factory LoreSnapshot.parse(
    String rawContent, {
    String defaultName = '',
    String defaultType = 'location',
    DateTime? defaultTimestamp,
  }) {
    final clean = rawContent.trim();
    if (clean.startsWith('{') && clean.contains('"_snapshot_type"')) {
      try {
        final decoded = jsonDecode(clean);
        if (decoded is Map<String, dynamic>) {
          final rawSchemaVersion = decoded['schemaVersion'];
          final schemaVersion = rawSchemaVersion is int
              ? rawSchemaVersion
              : (rawSchemaVersion is num
                    ? rawSchemaVersion.toInt()
                    : (rawSchemaVersion is String
                          ? int.tryParse(rawSchemaVersion) ?? 1
                          : 1));
          final rawSource = decoded['source'];
          final rawIsMilestone = decoded['isMilestone'];
          final rawNote = decoded['note'];
          final rawName = decoded['name'];
          final rawEntityType = decoded['entityType'];
          final rawSummary = decoded['summary'];
          final rawContentVal = decoded['content'];
          final rawCover = decoded['coverImagePath'];
          final rawParentId = decoded['parentId'];
          final parentId = rawParentId is int
              ? rawParentId
              : (rawParentId is num
                    ? rawParentId.toInt()
                    : (rawParentId is String
                          ? int.tryParse(rawParentId)
                          : null));
          final rawCustomFields = decoded['customFields'];
          final rawTags = decoded['tags'];
          final rawTimestamp = decoded['timestamp'];

          final customFields = <String, String>{};
          if (rawCustomFields is Map) {
            for (final entry in rawCustomFields.entries) {
              if (entry.key != null) {
                customFields[entry.key.toString()] =
                    entry.value?.toString() ?? '';
              }
            }
          }

          final tags = <String>[];
          if (rawTags is List) {
            for (final item in rawTags) {
              if (item != null) {
                tags.add(item.toString());
              }
            }
          }

          return LoreSnapshot(
            schemaVersion: schemaVersion,
            source: rawSource is String ? rawSource : 'auto',
            isMilestone: rawIsMilestone is bool ? rawIsMilestone : false,
            note: rawNote is String ? rawNote : null,
            name: rawName is String ? rawName : defaultName,
            entityType: rawEntityType is String ? rawEntityType : defaultType,
            summary: rawSummary is String ? rawSummary : '',
            content: rawContentVal is String ? rawContentVal : '',
            coverImagePath: rawCover is String ? rawCover : null,
            parentId: parentId,
            customFields: customFields,
            tags: tags,
            timestamp: rawTimestamp is String
                ? (DateTime.tryParse(rawTimestamp) ??
                      defaultTimestamp ??
                      DateTime.now())
                : (defaultTimestamp ?? DateTime.now()),
          );
        }
      } catch (_) {
        // Fallback to legacy plain text
      }
    }

    // 向上兼容旧版纯正文文本快照
    return LoreSnapshot(
      schemaVersion: 0,
      source: 'legacy',
      isMilestone: false,
      name: defaultName,
      entityType: defaultType,
      summary: '',
      content: clean,
      timestamp: defaultTimestamp ?? DateTime.now(),
    );
  }

  LoreSnapshot copyWith({
    int? schemaVersion,
    String? source,
    bool? isMilestone,
    String? note,
    String? name,
    String? entityType,
    String? summary,
    String? content,
    String? coverImagePath,
    int? parentId,
    Map<String, String>? customFields,
    List<String>? tags,
    DateTime? timestamp,
  }) {
    return LoreSnapshot(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      source: source ?? this.source,
      isMilestone: isMilestone ?? this.isMilestone,
      note: note ?? this.note,
      name: name ?? this.name,
      entityType: entityType ?? this.entityType,
      summary: summary ?? this.summary,
      content: content ?? this.content,
      coverImagePath: coverImagePath ?? this.coverImagePath,
      parentId: parentId ?? this.parentId,
      customFields: customFields ?? this.customFields,
      tags: tags ?? this.tags,
      timestamp: timestamp ?? this.timestamp,
    );
  }
}
