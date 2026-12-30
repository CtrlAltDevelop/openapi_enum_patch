import '../models/enum_override.dart';
import '../models/enum_entry.dart';
import 'dart_naming.dart';
import 'resolved_members.dart';

/// Keeps what the export wrote, so naming a schema twice gives the same result
/// and a removed override really is removed.
const enumSourceKey = 'x-openapi-enum-patch';

const _nameKeys = ['x-enumNames', 'x-enum-varnames'];
const _touchedKeys = ['enum', ..._nameKeys];

/// [schema] as the export wrote it, without what [nameEnums] added.
Map<Object?, Object?> exportedEnum(Map<Object?, Object?> schema) {
  final source = schema[enumSourceKey];
  if (source is! Map) return schema;
  return {
    for (final MapEntry(:key, :value) in schema.entries)
      if (key != enumSourceKey && !_touchedKeys.contains(key)) key: value,
    ...source,
  };
}

/// Writes `x-enum-varnames` (and any `extra` values) into every component enum
/// of [document] that has names, which `swagger_parser` 2 reads natively.
///
/// Returns whether [document] changed.
bool nameEnums(
  Map<String, Object?> document, {
  required EnumRegistry registry,
  required EnumOverrides overrides,
  List<ReplaceRule> enumRules = const [],
}) {
  final components = document['components'];
  final schemas = components is Map ? components['schemas'] : null;
  if (schemas is! Map) return false;

  var changed = false;
  for (final key in schemas.keys.toList()) {
    final schema = schemas[key];
    if (schema is! Map || exportedEnum(schema)['enum'] is! List) continue;
    final entry = registry.bySchemaKey('$key');
    if (entry == null) continue;

    final named = _named(
      exportedEnum(schema),
      entry,
      overrides.overrideFor(entry.schemaKey),
      enumRules,
    );
    if ('$named' == '$schema') continue;
    schemas[key] = named;
    changed = true;
  }
  return changed;
}

Map<String, Object?> _named(
  Map<Object?, Object?> exported,
  EnumEntry entry,
  EnumOverride override,
  List<ReplaceRule> enumRules,
) {
  final original = {
    for (final MapEntry(:key, :value) in exported.entries) '$key': value,
  };
  final resolved = ResolvedMembers.resolve(entry, override);
  final hasNames = _nameKeys.any(original.containsKey) ||
      entry.schemaNames.isNotEmpty ||
      override.names.isNotEmpty ||
      override.extra.isNotEmpty;
  if (!hasNames) return original;

  final raw = original['enum']! as List;
  final byValue = {for (final m in resolved.members) m.value: m.name};
  final values = [
    ...raw,
    for (final m in resolved.members)
      if (!raw.contains(m.value)) m.value,
  ];
  return {
    for (final MapEntry(:key, :value) in original.entries)
      if (!_nameKeys.contains(key)) key: value,
    'enum': values,
    // One label per position, nulls included: the generator insists.
    'x-enum-varnames': [
      for (final value in values)
        value == null
            ? 'null'
            : DartNaming.applyRules(byValue[value] ?? '$value', enumRules),
    ],
    enumSourceKey: {
      for (final key in _touchedKeys)
        if (original.containsKey(key)) key: original[key],
    },
  };
}
