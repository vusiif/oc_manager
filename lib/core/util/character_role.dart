import '../../data/database/app_database.dart';

/// Field name the 3.0 character form stores its "身份" input under.
const String kCharacterRoleFieldName = '身份';

/// Older profiles and templates kept the same information under this name.
const String kLegacyCharacterRoleFieldName = '职业';

/// Returns the one field shown as the character's role, if any.
///
/// Only this row may be left out of the ordinary profile fields: a character
/// can have both "身份" and "职业", or several fields with the same name, and
/// each of them is content the user wrote.
CharacterField? findCharacterRoleField(List<CharacterField> fields) {
  bool hasValue(CharacterField f) => f.value?.trim().isNotEmpty ?? false;
  for (final name in const [
    kCharacterRoleFieldName,
    kLegacyCharacterRoleFieldName,
  ]) {
    for (final f in fields) {
      if (f.fieldName == name && hasValue(f)) return f;
    }
  }
  return null;
}
