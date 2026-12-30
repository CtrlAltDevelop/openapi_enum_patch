import 'dart:io';

import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

EnumEntry _entry(Map<String, Object?> schema) => const RegistryBuilder().build([
      {
        'components': {
          'schemas': {'S': schema},
        },
      },
    ]).bySchemaKey('S')!;

void main() {
  test('a null or repeated value does not shift the parallel lists', () {
    final entry = _entry({
      'enum': [null, 0, 1, 1],
      'x-enum-varnames': ['none', 'off', 'on'],
      'x-enum-descriptions': ['n', 'Off', 'On'],
      'x-enum-deprecated': [false, false, true],
    });
    expect(entry.values, [0, 1]);
    expect(entry.schemaNames, {0: 'off', 1: 'on'});
    expect(entry.schemaDescriptions, {0: 'Off', 1: 'On'});
    expect(entry.schemaDeprecations.keys, [1]);
  });

  test('lists that leave out the null still line up', () {
    final entry = _entry({
      'enum': [null, 0, 1],
      'x-enum-varnames': ['off', 'on'],
      'x-enum-descriptions': ['Off', 'On'],
      'x-enum-deprecated': [false, true],
    });
    expect(entry.schemaNames, {0: 'off', 1: 'on'});
    expect(entry.schemaDescriptions, {0: 'Off', 1: 'On'});
    expect(entry.schemaDeprecations.keys, [1]);
  });

  test('x-ms-enum values written as text match integer values', () {
    final entry = _entry({
      'enum': [0],
      'x-ms-enum': {
        'values': [
          {'value': '0', 'name': 'off'},
        ],
      },
    });
    expect(entry.schemaNames, {0: 'off'});
  });

  test('an empty override name is not the member "null"', () {
    final overrides = EnumOverrides.parse(
      'enums:\n  S:\n    names:\n      0:\n      1: ""\n      2: two\n',
    );
    expect(overrides.overrideFor('S').names, {2: 'two'});
  });

  test('a repeated extra value is one member', () {
    final members = ResolvedMembers.resolve(
      _entry({
        'enum': [0],
      }),
      const EnumOverride(extra: [3, 3]),
    ).members;
    expect(members.map((m) => m.name), ['field0', 'field3']);
  });

  test('a carriage return in a description stays inside the comment', () {
    final source = annotateEnum(
      'enum S {\n  field0(0);\n\n  const S(this.value);\n}\n',
      className: 'S',
      entry: _entry({
        'enum': [0],
        'x-enum-descriptions': ['one\rtwo'],
      }),
      override: const EnumOverride(),
    );
    expect(source, contains('  /// one\n  /// two\n'));
  });

  test('YAML output keeps carriage returns and control characters', () {
    const document = <String, Object?>{
      'cr': 'a\rb',
      'bell': 'a\x07b',
      'key\x1b': ['x\u007f'],
    };
    final yaml = const YamlEncoder().convert(document);
    expect(yaml, isNot(contains('\r')));
    expect(
        const SchemaCodec().decode(yaml, format: SchemaFormat.yaml), document);
  });

  test('normalize drops path-level and referenced version parameters', () {
    final document = <String, Object?>{
      'paths': <String, Object?>{
        '/v{version}/a': <String, Object?>{
          'parameters': [
            {'in': 'path', 'name': 'version'},
          ],
          'get': <String, Object?>{
            'parameters': [
              {r'$ref': '#/components/parameters/V'},
              {'in': 'query', 'name': 'q'},
            ],
          },
        },
      },
      'components': <String, Object?>{
        'parameters': {
          'V': {'in': 'path', 'name': 'version'},
        },
      },
    };
    const SchemaNormalizer().normalize(document);
    final item = (document['paths']! as Map)['/v1/a'] as Map;
    expect(item['parameters'], isEmpty);
    expect((item['get'] as Map)['parameters'], [
      {'in': 'query', 'name': 'q'},
    ]);
  });

  test('a markdown table survives pipes and line breaks in values', () {
    final markdown = const MarkdownAuditFormatter().format(
      AuditReport([
        AuditFinding(
          issue: AuditIssue.duplicateNames,
          entry: _entry({
            'enum': ['a'],
          }),
          values: ['a|b', 'c\nd'],
        ),
      ]),
    );
    expect(markdown, contains(r'a\|b, c d |'));
  });

  test('a single top-level schema_path is a scheme', () {
    final config = SwaggerParserConfig.parse(
      'swagger_parser:\n  schema_path: api.json\n',
    );
    expect(config.schemes.single.schemaPath, 'api.json');
    expect(config.schemes.single.namespaced, isFalse);
  });

  test('normalize does not prefix a single top-level schema', () {
    final root = Directory.systemTemp.createTempSync('oep_single_');
    addTearDown(() => root.deleteSync(recursive: true));
    const source = '{"components":{"schemas":{"User":{"type":"object"}}}}';
    final file = File(p.join(root.path, 'api.json'))..writeAsStringSync(source);
    final results = EnumPatcher(
      root: root.path,
      config: SwaggerParserConfig.parse(
        'swagger_parser:\n  schema_path: api.json\n',
      ),
    ).normalizeSchemas();
    expect(results, isEmpty);
    expect(file.readAsStringSync(), source);
  });

  test('a CRLF checkout is not reported as a change or rewritten', () {
    final root = Directory.systemTemp.createTempSync('oep_crlf_');
    addTearDown(() => root.deleteSync(recursive: true));
    File(p.join(root.path, 's.json')).writeAsStringSync(
      '{"components":{"schemas":{"S":{"type":"integer","enum":[0]}}}}',
    );
    final patcher = EnumPatcher(
      root: root.path,
      config: const SwaggerParserConfig(
        schemes: [
          SchemeConfig(
            name: 'a',
            schemaPath: 's.json',
            outputDirectory: 'out',
          ),
        ],
      ),
    );
    const overrides = EnumOverrides({
      'S': EnumOverride(unknown: 'unknown'),
    });
    final file = File(p.join(root.path, 'out/models/s.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync(plainEnum('S', {'field0': 0}));
    patcher.patch(overrides);
    final crlf = file.readAsStringSync().replaceAll('\n', '\r\n');
    file.writeAsStringSync(crlf);

    expect(patcher.patch(overrides).hasChanges, isFalse);
    expect(file.readAsStringSync(), crlf);
  });

  test('a diff keeps the unchanged lines around an edit', () {
    expect(
      unifiedDiff(path: 'f', before: 'a\nb\nc\n', after: 'a\nx\nc\n'),
      '--- f\n+++ f\n a\n-b\n+x\n c\n',
    );
    expect(
      unifiedDiff(path: 'f', before: 'a\n', after: 'a\na\n'),
      '--- f\n+++ f\n a\n+a\n',
    );
  });
}
