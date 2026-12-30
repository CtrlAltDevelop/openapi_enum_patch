import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../naming/dart_naming.dart';

/// One schema a `swagger_parser.yaml` generates from: an `inputs:` entry, or
/// the single top-level source.
@immutable
class SchemeConfig {
  const SchemeConfig({
    required this.name,
    required this.schemaPath,
    this.outputDirectory = SwaggerParserConfig.defaultOutput,
    this.namespaced = true,
    this.preserveSchemaCasing = false,
    this.modelRules = const [],
    this.enumRules = const [],
  });

  /// The input id, also the source of the namespace prefix.
  final String name;

  /// Path to the OpenAPI document, relative to the project root.
  final String schemaPath;

  /// Where this input is generated, relative to the project root.
  final String outputDirectory;

  /// Whether `normalize` qualifies this schema's component names. A single
  /// top-level source has nothing to collide with, so its class names stay as
  /// the export writes them.
  final bool namespaced;

  /// `generation.naming.preserve_schema_casing`.
  final bool preserveSchemaCasing;

  /// The `replace_rules` that target model names.
  final List<ReplaceRule> modelRules;

  /// The `replace_rules` that target enum values.
  final List<ReplaceRule> enumRules;
}

/// The subset of a `swagger_parser` 2 configuration this package needs.
///
/// Reading the generator's own config means the schema list and output
/// directories are never duplicated and cannot drift.
@immutable
class SwaggerParserConfig {
  const SwaggerParserConfig({required this.schemes});

  static const defaultOutput = 'lib/generated';

  final List<SchemeConfig> schemes;

  /// Every output directory, without repeats.
  List<String> get outputDirectories =>
      {for (final scheme in schemes) scheme.outputDirectory}.toList();

  /// Parses the config. Its relative paths are resolved against
  /// [baseDirectory], the config file's directory relative to the project root.
  ///
  /// An input read from `schema_url` is skipped: there is no file to edit.
  factory SwaggerParserConfig.parse(
    String yamlSource, {
    String baseDirectory = '',
  }) {
    final document = loadYaml(yamlSource);
    if (document is! Map) {
      throw const FormatException('Expected a YAML mapping at the root.');
    }
    final root = document['swagger_parser'] ?? document;
    if (root is! Map) {
      throw const FormatException('Missing a "swagger_parser" section.');
    }
    if (root.containsKey('schemes') ||
        root.containsKey('use_flutter_compute')) {
      throw const FormatException(
        'This is a swagger_parser 1.x config. Migrate it to 2.x; see '
        'MIGRATION.md of openapi_enum_patch.',
      );
    }
    final inputs = root['inputs'];
    if (inputs == null &&
        !root.containsKey('schema_path') &&
        !root.containsKey('schema_url') &&
        !root.containsKey('input')) {
      throw const FormatException(
        'Expected "schema_path" or "inputs" in the swagger_parser config.',
      );
    }

    String resolve(String path) => baseDirectory.isEmpty || p.isAbsolute(path)
        ? path
        : p.normalize(p.join(baseDirectory, path));

    final base = _output(root) ?? defaultOutput;
    final schemes = <SchemeConfig>[];
    void add(String name, Map<Object?, Object?> node, {required bool single}) {
      final source = (node['schema_path'] ?? node['input'])?.toString();
      if (source == null || source.isEmpty || source.startsWith('http')) return;
      final naming = {..._naming(root), if (!single) ..._naming(node)};
      final rules = naming['replace_rules'];
      List<ReplaceRule> rulesFor(String target) => [
            if (rules is List)
              for (final rule in rules)
                if (rule is Map && rule['target'] == target)
                  (
                    pattern: '${rule['pattern']}',
                    replacement: '${rule['replacement'] ?? ''}',
                  ),
          ];
      schemes.add(
        SchemeConfig(
          name: name,
          schemaPath: resolve(source),
          outputDirectory: resolve(
            single ? base : _output(node) ?? p.posix.join(base, name),
          ),
          namespaced: !single,
          preserveSchemaCasing: naming['preserve_schema_casing'] == true,
          modelRules: rulesFor('models'),
          enumRules: rulesFor('enum_values'),
        ),
      );
    }

    if (inputs is Map) {
      for (final entry in inputs.entries) {
        final node = entry.value;
        if (node is Map) add('${entry.key}', node, single: false);
      }
    } else {
      add('', root, single: true);
    }
    return SwaggerParserConfig(schemes: schemes);
  }

  static String? _output(Map<Object?, Object?> node) =>
      (node['output_directory'] ?? node['output'])?.toString();

  static Map<Object?, Object?> _naming(Map<Object?, Object?> node) {
    final generation = node['generation'];
    final naming = generation is Map ? generation['naming'] : null;
    return naming is Map ? naming : const {};
  }
}
