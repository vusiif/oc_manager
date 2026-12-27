import 'dart:convert';

final RegExp _unionAliasKeyPattern = RegExp(r'^alias_(\d+)_u_(\d+(?:_\d+)*)$');
final RegExp _genericAliasKeyPattern = RegExp(r'^alias_(\d+)(_.*)?$');

String? _remapAliasPositionKey(String key, Map<int, int> oldCharIdToNew) {
  final unionMatch = _unionAliasKeyPattern.firstMatch(key);
  if (unionMatch != null) {
    final oldCharId = int.tryParse(unionMatch.group(1)!);
    final newCharId = oldCharId != null ? oldCharIdToNew[oldCharId] : null;
    if (newCharId == null) return null;

    final rawParents = unionMatch.group(2)!.split('_');
    final mappedParents = <int>[];
    for (final token in rawParents) {
      final oldPid = int.tryParse(token);
      final newPid = oldPid != null ? oldCharIdToNew[oldPid] : null;
      if (newPid == null) return null;
      mappedParents.add(newPid);
    }
    mappedParents.sort();
    return 'alias_${newCharId}_u_${mappedParents.join('_')}';
  }

  final genericMatch = _genericAliasKeyPattern.firstMatch(key);
  if (genericMatch != null) {
    final oldCharId = int.tryParse(genericMatch.group(1)!);
    final newCharId = oldCharId != null ? oldCharIdToNew[oldCharId] : null;
    if (newCharId == null) return null;
    final suffix = genericMatch.group(2) ?? '';
    return 'alias_$newCharId$suffix';
  }

  return null;
}

/// Rewrites the group and character ids inside a canvas's stored filter
/// configuration. Ids that are missing from the maps are dropped.
String? remapCanvasFilterConfig(
  String? rawFilterConfig,
  Map<int, int> oldGroupIdToNew,
  Map<int, int> oldCharIdToNew,
) {
  if (rawFilterConfig == null || rawFilterConfig.trim().isEmpty) {
    return null;
  }
  try {
    final decoded = jsonDecode(rawFilterConfig);
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    final remapped = Map<String, dynamic>.from(decoded);

    if (remapped.containsKey('selectedGroupId')) {
      final oldGid = (remapped['selectedGroupId'] as num?)?.toInt();
      final newGid = oldGid != null ? oldGroupIdToNew[oldGid] : null;
      if (newGid != null) {
        remapped['selectedGroupId'] = newGid;
      } else {
        remapped.remove('selectedGroupId');
      }
    }

    if (remapped.containsKey('aliasPositions')) {
      final rawAliases = remapped['aliasPositions'];
      if (rawAliases is Map) {
        final mappedAliases = <String, dynamic>{};
        for (final entry in rawAliases.entries) {
          final key = entry.key?.toString();
          if (key == null || key.isEmpty) continue;
          final mappedKey = _remapAliasPositionKey(key, oldCharIdToNew);
          if (mappedKey != null) {
            mappedAliases[mappedKey] = entry.value;
          }
        }
        if (mappedAliases.isNotEmpty) {
          remapped['aliasPositions'] = mappedAliases;
        } else {
          remapped.remove('aliasPositions');
        }
      } else {
        remapped.remove('aliasPositions');
      }
    }

    return remapped.isEmpty ? null : jsonEncode(remapped);
  } catch (_) {
    return null;
  }
}
