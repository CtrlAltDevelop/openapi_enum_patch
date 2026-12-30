import '../models/enum_entry.dart';
import '../models/enum_override.dart';

/// A casing convention for enum member names.
enum NameCase {
  /// `lowerCamelCase`, as the Dart style guide asks for.
  camel,

  /// `lower_snake_case`.
  snake;

  static final RegExp _acronym =
      RegExp(r'(\p{Lu}+)(\p{Lu}\p{Ll})', unicode: true);
  static final RegExp _boundary = RegExp(
      r'([\p{Ll}\p{N}])(\p{Lu}\p{Ll})|'
      r'(\p{Ll})(\p{Lu})',
      unicode: true);
  static final RegExp _separators = RegExp(r'[^\p{L}\p{N}$]+', unicode: true);

  /// [name] in this convention: `IN_PROGRESS` and `InProgress` both become
  /// `inProgress` in [camel]. A name with no letter or digit is returned as is.
  String apply(String name) {
    final words = name
        .replaceAllMapped(_acronym, (m) => '${m[1]} ${m[2]}')
        .replaceAllMapped(
          _boundary,
          (m) => '${m[1] ?? m[3]} ${m[2] ?? m[4]}',
        )
        .split(_separators)
        .where((word) => word.isNotEmpty)
        .map((word) => word.toLowerCase())
        .toList();
    if (words.isEmpty) return name;
    return switch (this) {
      NameCase.snake => words.join('_'),
      NameCase.camel => words.first +
          words.skip(1).map((w) => w[0].toUpperCase() + w.substring(1)).join(),
    };
  }
}

/// Re-cases every member name, whether it comes from [overrides], from the
/// export or from a string value.
///
/// Pass both results on to `patch` and the audit, so that names which only
/// collide once re-cased are still reported. String values come back as
/// `schemaNames`; to see where each name comes from, pass the case to
/// `listEnums` instead.
({EnumRegistry registry, EnumOverrides overrides}) applyNameCase(
  EnumRegistry registry,
  EnumOverrides overrides,
  NameCase nameCase,
) {
  Map<Object, String> recase(Map<Object, String> names) => {
        for (final MapEntry(:key, :value) in names.entries)
          key: nameCase.apply(value),
      };

  return (
    registry: EnumRegistry(
      {
        for (final MapEntry(key: stem, value: e) in registry.entries.entries)
          stem: EnumEntry(
            schemaKey: e.schemaKey,
            className: e.className,
            fileStem: e.fileStem,
            values: e.values,
            isIntegerEnum: e.isIntegerEnum,
            schemaNames: recase({
              if (!e.isIntegerEnum)
                for (final value in e.values.whereType<String>()) value: value,
              ...e.schemaNames,
            }),
            schemaDescriptions: e.schemaDescriptions,
            schemaDeprecations: e.schemaDeprecations,
          ),
      },
      shadowed: registry.shadowed,
    ),
    overrides: EnumOverrides({
      for (final MapEntry(:key, :value) in overrides.bySchemaKey.entries)
        key: EnumOverride(
          names: recase(value.names),
          extra: value.extra,
          unknown: value.unknown,
        ),
    }),
  );
}
