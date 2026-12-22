import 'dart:io';

import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _entry = EnumEntry(
  schemaKey: 'Svc.Level',
  className: 'SvcLevel',
  fileStem: 'svc_level',
  values: [0, 1],
  isIntegerEnum: true,
);

AuditFinding _finding(List<Object> values) =>
    AuditFinding(issue: AuditIssue.missingNames, entry: _entry, values: values);

void main() {
  test('filters out findings already in the baseline', () {
    final baseline = AuditBaseline.fromReport(
      AuditReport([
        _finding([0]),
      ]),
    );

    final filtered = baseline.newFindingsOf(
      AuditReport([
        _finding([0]),
        _finding([1]),
      ]),
    );

    expect(filtered.findings.map((f) => f.values), [
      [1],
    ]);
  });

  test('round-trips through JSON', () {
    final baseline = AuditBaseline.fromReport(
      AuditReport([
        _finding([0]),
      ]),
    );

    final parsed = AuditBaseline.parse(baseline.toJsonString());

    expect(
      parsed
          .newFindingsOf(
            AuditReport([
              _finding([0]),
            ]),
          )
          .isClean,
      isTrue,
    );
  });

  test('rejects a document that is not a baseline', () {
    expect(() => AuditBaseline.parse('[1]'), throwsFormatException);
  });

  group('CLI', () {
    late Directory root;
    Future<ProcessResult> run(List<String> args) => Process.run('dart', [
          p.absolute('bin/openapi_enum_patch.dart'),
          '--root',
          root.path,
          ...args,
        ]);

    setUp(() {
      root = Directory.systemTemp.createTempSync('oep_baseline_');
      File(p.join(root.path, 'swagger_parser.yaml')).writeAsStringSync(
        'swagger_parser:\n  output_directory: lib/api\n  schemes:\n'
        '    - name: svc\n      schema_path: schema.json\n',
      );
      File(p.join(root.path, 'schema.json')).writeAsStringSync(
        '{"info":{},"paths":{},"components":{"schemas":{'
        '"Svc.Level":{"type":"integer","enum":[0,1]}}}}',
      );
      Directory(
        p.join(root.path, 'lib/api/models'),
      ).createSync(recursive: true);
      File(
        p.join(root.path, 'lib/api/models/svc_level.dart'),
      ).writeAsStringSync('//\n');
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('--strict fails until the findings are baselined', () async {
      expect((await run(['audit', '--strict'])).exitCode, 1);

      final written = await run(['audit', '--write-baseline', 'base.json']);
      expect(written.exitCode, 0);
      expect(File(p.join(root.path, 'base.json')).existsSync(), isTrue);

      final gated = await run(['audit', '--strict', '--baseline', 'base.json']);
      expect(gated.exitCode, 0);
    });

    test('a missing baseline file is an error', () async {
      final result = await run(['audit', '--baseline', 'nope.json']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('nope.json'));
    });
  });
}
