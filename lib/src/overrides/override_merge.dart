import '../models/enum_override.dart';

/// Combines several overrides documents, such as one per service.
///
/// Later documents win value by value: their names replace earlier ones,
/// `extra` values add up, and the last `unknown` set is kept.
EnumOverrides mergeOverrides(Iterable<EnumOverrides> documents) {
  final merged = <String, EnumOverride>{};
  for (final document in documents) {
    for (final MapEntry(:key, :value) in document.bySchemaKey.entries) {
      final earlier = merged[key] ?? const EnumOverride();
      merged[key] = EnumOverride(
        names: {...earlier.names, ...value.names},
        extra: {...earlier.extra, ...value.extra}.toList(),
        unknown: value.unknown ?? earlier.unknown,
      );
    }
  }
  return EnumOverrides(merged);
}
