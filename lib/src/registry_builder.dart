import 'models/enum_entry.dart';
import 'config/swagger_parser_config.dart';
import 'naming/dart_naming.dart';
import 'naming/schema_namer.dart';
import 'schema/schema_codec.dart';

/// Scans OpenAPI documents for enum schemas and predicts the Dart names
/// `swagger_parser` will generate for each.
class RegistryBuilder {
  const RegistryBuilder();

  /// The parallel-list extensions carrying enum member names, in the order
  /// they are consulted.
  static const _varNameKeys = [
    'x-enum-varnames',
    'x-enumNames',
    'x-enum-names',
  ];

  /// Builds a registry from several already-decoded OpenAPI documents.
  ///
  /// Later documents override earlier ones on a file-stem collision, matching
  /// the generator's own last-writer-wins behaviour.
  ///
  /// [schemes], parallel to [documents], carries each one's naming settings.
  EnumRegistry build(
    Iterable<Map<String, Object?>> documents, {
    List<SchemeConfig> schemes = const [],
  }) {
    final entries = <String, EnumEntry>{};
    final shadowed = <String, String>{};
    for (final (index, document) in documents.indexed) {
      final scheme = index < schemes.length ? schemes[index] : null;
      for (final entry in _entriesOf(document, scheme)) {
        final previous = entries[entry.fileStem];
        if (previous != null && previous.schemaKey != entry.schemaKey) {
          shadowed[previous.schemaKey] = entry.schemaKey;
        }
        entries[entry.fileStem] = entry;
        shadowed.remove(entry.schemaKey);
      }
    }
    return EnumRegistry(entries, shadowed: shadowed);
  }

  /// Builds a registry from a single JSON document.
  EnumRegistry buildFromJson(String json, {String? source}) =>
      build([decode(json, source: source, format: SchemaFormat.json)]);

  /// Builds a registry from a single YAML document.
  EnumRegistry buildFromYaml(String yaml, {String? source}) =>
      build([decode(yaml, source: source, format: SchemaFormat.yaml)]);

  /// Decodes a JSON or YAML OpenAPI document, raising a descriptive error on
  /// bad input.
  ///
  /// When [format] is omitted it is taken from [source]'s extension, falling
  /// back to sniffing [content].
  Map<String, Object?> decode(
    String content, {
    String? source,
    SchemaFormat? format,
  }) =>
      const SchemaCodec().decode(content, source: source, format: format);

  /// The namespace prefix of every component schema, as
  /// `file_prefix -> ClassPrefix` (`crm -> Crm`, `ai_analyst -> AiAnalyst`).
  ///
  /// Taken from the first dotted segment of each `components.schemas` key,
  /// which is exactly what `swagger_parser` folds into the generated file and
  /// class names. Keys with no dot contribute nothing: they are not namespaced,
  /// so there is no prefix to group or strip.
  Map<String, String> namespacePrefixes(
    Iterable<Map<String, Object?>> documents,
  ) {
    final prefixes = <String, String>{};
    for (final document in documents) {
      final components = document['components'];
      if (components is! Map) continue;
      final schemas = components['schemas'];
      if (schemas is! Map) continue;

      for (final key in schemas.keys) {
        final name = key.toString();
        final dot = name.indexOf('.');
        if (dot <= 0) continue;
        final className = DartNaming.toClassName(name.substring(0, dot));
        if (className.isEmpty) continue;
        prefixes[DartNaming.toFileStem(className)] = className;
      }
    }
    return prefixes;
  }

  List<EnumEntry> _entriesOf(
    Map<String, Object?> document,
    SchemeConfig? scheme,
  ) {
    final components = document['components'];
    if (components is! Map) return const [];
    final schemas = components['schemas'];
    if (schemas is! Map) return const [];

    final entries = <EnumEntry>[];
    for (final entry in schemas.entries) {
      if (entry.value is! Map) continue;
      final schema = exportedEnum(entry.value as Map);
      final values = schema['enum'];
      if (values is! List) continue;

      final schemaKey = entry.key.toString();
      final className = DartNaming.toClassName(
        schemaKey,
        preserveCasing: scheme?.preserveSchemaCasing ?? false,
        rules: scheme?.modelRules ?? const [],
      );
      final fileStem = DartNaming.toFileStem(className);
      // The parallel extension lists index the raw list, nulls included.
      final declared = values.whereType<Object>().toSet().toList(
            growable: false,
          );

      entries.add(
        EnumEntry(
          schemaKey: schemaKey,
          className: className,
          fileStem: fileStem,
          values: declared,
          isIntegerEnum: _isIntegerEnum(schema, declared),
          schemaNames: _schemaNames(schema, values, declared),
          schemaDescriptions: _schemaDescriptions(schema, values),
          schemaDeprecations: _schemaDeprecations(schema, values),
        ),
      );
    }
    return entries;
  }

  /// The member names [schema] declares for itself, as `value -> name`.
  ///
  /// OpenAPI itself has nowhere to put them, so every exporter that keeps them
  /// picked a vendor extension. Three cover almost all of them, and the first
  /// one that yields a name wins:
  ///
  /// - `x-enum-varnames` — openapi-generator, drf-spectacular
  /// - `x-enumNames` (or `x-enum-names`) — NSwag and the .NET exporters
  /// - `x-ms-enum: {values: [{value: 0, name: Active}]}` — AutoRest, Azure
  ///
  /// The list forms run parallel to `enum`, so they are zipped with it and any
  /// surplus on either side is ignored — a truncated list still names the
  /// values it reaches instead of throwing the whole enum away.
  Map<Object, String> _schemaNames(
    Map<Object?, Object?> schema,
    List<Object?> values,
    List<Object> declared,
  ) {
    for (final key in _varNameKeys) {
      final names = schema[key];
      if (names is! List) continue;
      final parallel = _parallel(values, names);

      final resolved = <Object, String>{};
      for (var i = 0; i < parallel.length && i < names.length; i++) {
        final value = parallel[i];
        final name = names[i]?.toString().trim() ?? '';
        if (value == null || name.isEmpty) continue;
        resolved[value] = name;
      }
      if (resolved.isNotEmpty) return resolved;
    }
    return _msEnumNames(schema['x-ms-enum'], declared);
  }

  /// The values [list] runs parallel to. Some exporters leave the `null` of a
  /// nullable enum out of their extension lists, which then are exactly as long
  /// as the other values; anything else is read against `enum` as written.
  List<Object?> _parallel(List<Object?> values, List<Object?> list) {
    final nonNull = values.whereType<Object>().toList(growable: false);
    // With a repeated value as well the lengths are ambiguous.
    final omitted = list.length == nonNull.length &&
        nonNull.toSet().length == nonNull.length;
    return omitted ? nonNull : values;
  }

  /// `x-enum-descriptions` (or `x-enumDescriptions`) runs parallel to `enum`,
  /// like the name lists; surplus on either side is ignored.
  Map<Object, String> _schemaDescriptions(
    Map<Object?, Object?> schema,
    List<Object?> values,
  ) {
    final raw = schema['x-enum-descriptions'] ?? schema['x-enumDescriptions'];
    if (raw is! List) return const {};
    final parallel = _parallel(values, raw);
    final resolved = <Object, String>{};
    for (var i = 0; i < parallel.length && i < raw.length; i++) {
      final value = parallel[i];
      final text = raw[i]?.toString().trim() ?? '';
      if (value != null && text.isNotEmpty) resolved[value] = text;
    }
    return resolved;
  }

  /// `x-enum-deprecated` (or `x-enumDeprecated`) runs parallel to `enum`: `true`
  /// or a message marks the value, anything else does not.
  Map<Object, String> _schemaDeprecations(
    Map<Object?, Object?> schema,
    List<Object?> values,
  ) {
    final raw = schema['x-enum-deprecated'] ?? schema['x-enumDeprecated'];
    if (raw is! List) return const {};
    final parallel = _parallel(values, raw);
    final resolved = <Object, String>{};
    for (var i = 0; i < parallel.length && i < raw.length; i++) {
      final value = parallel[i];
      final flag = raw[i];
      if (value == null) continue;
      if (flag == true) {
        resolved[value] = 'Deprecated by the API';
      } else if (flag is String && flag.trim().isNotEmpty) {
        resolved[value] = flag.trim();
      }
    }
    return resolved;
  }

  /// `x-ms-enum` pairs each name with its value explicitly, so declaration
  /// order does not matter here.
  Map<Object, String> _msEnumNames(Object? node, List<Object> declared) {
    if (node is! Map) return const {};
    final entries = node['values'];
    if (entries is! List) return const {};

    final byText = {for (final value in declared) '$value': value};
    final resolved = <Object, String>{};
    for (final entry in entries) {
      if (entry is! Map) continue;
      final value = entry['value'];
      final name = entry['name']?.toString().trim() ?? '';
      if (value == null || name.isEmpty) continue;
      resolved[byText['$value'] ?? value] = name;
    }
    return resolved;
  }

  /// An explicit `"type": "integer"` settles it; otherwise fall back to
  /// inspecting the values, since some exporters omit the type.
  bool _isIntegerEnum(Map<Object?, Object?> schema, List<Object> values) {
    if (schema['type'] == 'integer') return true;
    if (values.isEmpty) return false;
    return values.every((value) => value is int);
  }
}
