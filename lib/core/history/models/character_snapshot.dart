import 'dart:convert';

/// 人设版本历史快照模型 (HISTORY-001)
class CharacterSnapshot {
  final int schemaVersion;
  final String source; // 'manual', 'auto', 'restore_backup'
  final bool isMilestone;
  final String? note;
  final String name;
  final String? gender;
  final String? age;
  final String? avatarPath;
  final String description;
  final Map<String, String> customFields;

  /// Field name -> field type. Empty in snapshots written up to 2.3.0.
  final Map<String, String> customFieldTypes;
  final List<String> tags;
  final DateTime timestamp;

  const CharacterSnapshot({
    this.schemaVersion = 1,
    this.source = 'manual',
    this.isMilestone = false,
    this.note,
    required this.name,
    this.gender,
    this.age,
    this.avatarPath,
    required this.description,
    this.customFields = const {},
    this.customFieldTypes = const {},
    this.tags = const [],
    required this.timestamp,
  });

  /// 序列化为 JSON 字符串以便存入 EntityRevisions.content
  String toJsonString() {
    final map = {
      '_snapshot_type': 'character_v1',
      'schemaVersion': schemaVersion,
      'source': source,
      'isMilestone': isMilestone,
      'note': note,
      'name': name,
      'gender': gender,
      'age': age,
      'avatarPath': avatarPath,
      'description': description,
      'customFields': customFields,
      'customFieldTypes': customFieldTypes,
      'tags': tags,
      'timestamp': timestamp.toIso8601String(),
    };
    return jsonEncode(map);
  }

  /// 从字符串解析。如果是 JSON 格式则解析为结构化快照，否则作为旧版纯小传兼容
  factory CharacterSnapshot.parse(
    String rawContent, {
    String defaultName = '',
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
          final rawGender = decoded['gender'];
          final rawAge = decoded['age'];
          final rawAvatarPath = decoded['avatarPath'];
          final rawDescription = decoded['description'];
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

          final customFieldTypes = <String, String>{};
          final rawFieldTypes = decoded['customFieldTypes'];
          if (rawFieldTypes is Map) {
            for (final entry in rawFieldTypes.entries) {
              final type = entry.value;
              if (type is String && type.isNotEmpty) {
                customFieldTypes[entry.key.toString()] = type;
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

          return CharacterSnapshot(
            schemaVersion: schemaVersion,
            source: rawSource is String ? rawSource : 'auto',
            isMilestone: rawIsMilestone is bool ? rawIsMilestone : false,
            note: rawNote is String ? rawNote : null,
            name: rawName is String ? rawName : defaultName,
            gender: rawGender is String ? rawGender : null,
            age: rawAge is String ? rawAge : null,
            avatarPath: rawAvatarPath is String ? rawAvatarPath : null,
            description: rawDescription is String ? rawDescription : '',
            customFields: customFields,
            customFieldTypes: customFieldTypes,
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

    // 向上兼容旧版纯小传文本快照
    return CharacterSnapshot(
      schemaVersion: 0,
      source: 'legacy',
      isMilestone: false,
      name: defaultName,
      description: clean,
      timestamp: defaultTimestamp ?? DateTime.now(),
    );
  }

  CharacterSnapshot copyWith({
    int? schemaVersion,
    String? source,
    bool? isMilestone,
    String? note,
    String? name,
    String? gender,
    String? age,
    String? avatarPath,
    String? description,
    Map<String, String>? customFields,
    Map<String, String>? customFieldTypes,
    List<String>? tags,
    DateTime? timestamp,
  }) {
    return CharacterSnapshot(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      source: source ?? this.source,
      isMilestone: isMilestone ?? this.isMilestone,
      note: note ?? this.note,
      name: name ?? this.name,
      gender: gender ?? this.gender,
      age: age ?? this.age,
      avatarPath: avatarPath ?? this.avatarPath,
      description: description ?? this.description,
      customFields: customFields ?? this.customFields,
      customFieldTypes: customFieldTypes ?? this.customFieldTypes,
      tags: tags ?? this.tags,
      timestamp: timestamp ?? this.timestamp,
    );
  }
}
