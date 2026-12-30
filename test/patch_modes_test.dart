import 'dart:io';

import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

const _schema = '{"info":{"version":"v1"},"paths":{},"components":{"schemas":{'
    '"Svc.Level":{"type":"integer","enum":[0,1]}}}}';

const _overrides = EnumOverrides({
  'Svc.Level': EnumOverride(unknown: 'unknown'),
});

void main() {
  late Directory root;
  late EnumPatcher patcher;

  EnumPatcher build() => EnumPatcher(
        root: root.path,
        config: SwaggerParserConfig.parse('''
swagger_parser:
  output_directory: lib/api
  schema_path: schema.json
'''),
      );

  setUp(() {
    root = Directory.systemTemp.createTempSync('oep_modes_');
    File(p.join(root.path, 'schema.json')).writeAsStringSync(_schema);
    Directory(p.join(root.path, 'lib/api/models')).createSync(recursive: true);
    File(
      p.join(root.path, 'lib/api/models/svc_level.dart'),
    ).writeAsStringSync(plainEnum('SvcLevel', {'field0': 0, 'field1': 1}));
    patcher = build();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('dry run records the change and writes nothing', () {
    final result = patcher.patch(_overrides, dryRun: true);

    final file = File(p.join(root.path, 'lib/api/models/svc_level.dart'));
    expect(file.readAsStringSync(),
        plainEnum('SvcLevel', {'field0': 0, 'field1': 1}));
    expect(result.dryRun, isTrue);
    expect(result.changes.single.diff(), contains('+  unknown(null);'));
    expect(result.toJson()['dryRun'], true);
    expect(result.hasChanges, isTrue);
  });

  test('a real run writes the same content the dry run predicted', () {
    final predicted = patcher.patch(_overrides, dryRun: true).changes.single;
    patcher.patch(_overrides);

    final file = File(p.join(root.path, 'lib/api/models/svc_level.dart'));
    expect(file.readAsStringSync(), predicted.after);
  });

  test('a second run has no changes to report', () {
    patcher.patch(_overrides);
    expect(patcher.patch(_overrides, dryRun: true).hasChanges, isFalse);
  });

  test('normalize dry run leaves the schema alone', () {
    final schema = File(p.join(root.path, 'schema.json'))
      ..writeAsStringSync(
        '{"info":{},"paths":{},"components":{"schemas":{"Level":{"enum":[0,1]}}}}',
      );
    final before = schema.readAsStringSync();
    final results = EnumPatcher(
      root: root.path,
      config: SwaggerParserConfig.parse(
        'inputs:\n  svc:\n    schema_path: schema.json\n',
      ),
    ).normalizeSchemas(dryRun: true);

    expect(results, isNotEmpty);
    expect(File(p.join(root.path, 'schema.json')).readAsStringSync(), before);
  });

  test('parallel registry matches the sequential one', () async {
    final parallel = await patcher.buildRegistryParallel();

    expect(parallel.entries.keys, patcher.buildRegistry().entries.keys);
  });
}
