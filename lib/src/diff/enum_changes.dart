import 'package:meta/meta.dart';

import '../models/enum_entry.dart';

/// How one enum differs between two versions of an API.
@immutable
class EnumChange {
  const EnumChange({
    required this.schemaKey,
    this.added = const [],
    this.removed = const [],
    this.isNewEnum = false,
    this.isDeletedEnum = false,
  });

  final String schemaKey;

  /// Values only the newer version declares, and only the older one.
  final List<Object> added, removed;

  /// Whether the whole enum appeared, or disappeared.
  final bool isNewEnum, isDeletedEnum;

  /// Whether code written against the older version can stop working: a value
  /// or the whole enum is gone.
  bool get isBreaking => isDeletedEnum || removed.isNotEmpty;

  /// The change as JSON-encodable data.
  Map<String, Object?> toJson() => {
        'schemaKey': schemaKey,
        'added': added,
        'removed': removed,
        'newEnum': isNewEnum,
        'deletedEnum': isDeletedEnum,
        'breaking': isBreaking,
      };

  /// A one-line description of the change, for run output.
  String describe() {
    if (isNewEnum) return '$schemaKey: new enum $added';
    if (isDeletedEnum) return '$schemaKey: enum removed $removed';
    return [
      '$schemaKey:',
      if (added.isNotEmpty) 'added $added',
      if (removed.isNotEmpty) 'removed $removed',
    ].join(' ');
  }
}

/// The enums that differ between [before] and [after], sorted by schema key.
List<EnumChange> diffEnums(EnumRegistry before, EnumRegistry after) {
  final old = {for (final e in before.all) e.schemaKey: e.values.toSet()};
  final now = {for (final e in after.all) e.schemaKey: e.values.toSet()};
  final changes = <EnumChange>[];
  for (final key in {...old.keys, ...now.keys}.toList()..sort()) {
    final was = old[key];
    final is_ = now[key];
    final added = [...?is_?.difference(was ?? const {})];
    final removed = [...?was?.difference(is_ ?? const {})];
    if (was != null && is_ != null && added.isEmpty && removed.isEmpty) {
      continue;
    }
    changes.add(
      EnumChange(
        schemaKey: key,
        added: added,
        removed: removed,
        isNewEnum: was == null,
        isDeletedEnum: is_ == null,
      ),
    );
  }
  return changes;
}
