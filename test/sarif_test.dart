import 'dart:convert';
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

void main() {
  test('formats findings as a SARIF 2.1.0 log', () {
    final report = AuditReport([
      AuditFinding(
        issue: AuditIssue.missingOverride,
        entry: _entry,
        values: _entry.values,
      ),
    ]);

    final log =
        jsonDecode(
              const SarifFormatter(
                overridesPath: 'enum_overrides.yaml',
              ).format(report),
            )
            as Map;

    expect(log['version'], '2.1.0');
    final run = (log['runs'] as List).single as Map;
    expect(
      (run['tool'] as Map)['driver'],
      containsPair('name', 'openapi_enum_patch'),
    );
    final result = (run['results'] as List).single as Map;
    expect(result['ruleId'], 'missingOverride');
    expect(result['level'], 'warning');
    expect((result['message'] as Map)['text'], contains('Svc.Level'));
    final uri =
        (((result['locations'] as List).single as Map)['physicalLocation']
                as Map)['artifactLocation']
            as Map;
    expect(uri['uri'], 'enum_overrides.yaml');
  });

  test('a clean report has no results', () {
    final log = jsonDecode(
      const SarifFormatter().format(const AuditReport([])),
    );
    expect((((log as Map)['runs'] as List).single as Map)['results'], isEmpty);
  });

  test('--format sarif prints SARIF from the CLI', () async {
    final root = Directory.systemTemp.createTempSync('oep_sarif_');
    addTearDown(() => root.deleteSync(recursive: true));
    File(p.join(root.path, 'swagger_parser.yaml')).writeAsStringSync(
      'swagger_parser:\n  output_directory: lib/api\n  schemes:\n'
      '    - name: svc\n      schema_path: schema.json\n',
    );
    File(p.join(root.path, 'schema.json')).writeAsStringSync(
      '{"info":{},"paths":{},"components":{"schemas":{'
      '"Svc.Level":{"type":"integer","enum":[0,1]}}}}',
    );
    Directory(p.join(root.path, 'lib/api/models')).createSync(recursive: true);
    File(
      p.join(root.path, 'lib/api/models/svc_level.dart'),
    ).writeAsStringSync('//\n');

    final result = await Process.run('dart', [
      p.absolute('bin/openapi_enum_patch.dart'),
      '--root',
      root.path,
      'audit',
      '--format',
      'sarif',
    ]);

    final log = jsonDecode(result.stdout as String) as Map;
    expect(log['version'], '2.1.0');
  });
}
