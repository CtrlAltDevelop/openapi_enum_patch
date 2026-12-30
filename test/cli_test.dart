import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Directory root;
  late String script;

  Future<ProcessResult> run(List<String> args) =>
      Process.run('dart', [script, '--root', root.path, ...args]);

  setUp(() {
    script = p.absolute('bin/openapi_enum_patch.dart');
    root = Directory.systemTemp.createTempSync('oep_cli_');
    File(p.join(root.path, 'swagger_parser.yaml')).writeAsStringSync('''
swagger_parser:
  output_directory: lib/api
  schema_path: schema.json
''');
    File(p.join(root.path, 'schema.json')).writeAsStringSync(
      '{"info":{},"paths":{},"components":{"schemas":{'
      '"Svc.Level":{"type":"integer","enum":[0,1]}}}}',
    );
    File(p.join(root.path, 'enum_overrides.yaml')).writeAsStringSync(
      'enums:\n  Svc.Level:\n    names:\n      0: low\n      1: high\n',
    );
    Directory(p.join(root.path, 'lib/api/models')).createSync(recursive: true);
    File(
      p.join(root.path, 'lib/api/models/svc_level.dart'),
    ).writeAsStringSync(
      plainEnum('SvcLevel', {'low': 0, 'high': 1}),
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  File target() => File(p.join(root.path, 'lib/api/models/svc_level.dart'));

  String schema() => File(p.join(root.path, 'schema.json')).readAsStringSync();

  test('name --dry-run writes nothing', () async {
    final before = schema();
    final result = await run(['name', '--dry-run']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('Would name enums in schema.json'));
    expect(schema(), before);
  });

  test('name --check exits non-zero while changes are needed', () async {
    expect((await run(['name', '--check'])).exitCode, 1);
    expect((await run(['name'])).exitCode, 0);
    expect(schema(), contains('"x-enum-varnames"'));
    expect((await run(['name', '--check'])).exitCode, 0);
  });

  test('--format json prints the patch result as JSON', () async {
    final result = await run(
      ['patch', '--dry-run', '--unknown-member', 'unknown', '--format', 'json'],
    );

    final json = jsonDecode(result.stdout as String) as Map;
    expect(json['dryRun'], true);
    expect(json['changedFiles'], hasLength(1));
  });

  test('--format markdown prints a markdown audit', () async {
    final result = await run(['audit', '--format', 'markdown']);

    expect(result.stdout, startsWith('## Enum override audit'));
  });

  test('--unknown-member adds the member on patch', () async {
    await run(['patch', '--unknown-member', 'unknown']);

    expect(target().readAsStringSync(), contains('unknown(null);'));
  });

  test('--json still works for audit', () async {
    final result = await run(['audit', '--json']);

    expect((jsonDecode(result.stdout as String) as Map)['clean'], true);
  });
}
