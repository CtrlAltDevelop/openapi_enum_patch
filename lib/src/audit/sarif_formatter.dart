import 'dart:convert';

import '../version.dart';
import 'enum_audit.dart';

/// Renders an [AuditReport] as a SARIF 2.1.0 log, so GitHub code scanning and
/// other CI tools can show each finding as an annotation.
///
/// Every finding points at [overridesPath], the file where it is fixed.
class SarifFormatter {
  const SarifFormatter({this.overridesPath = 'enum_overrides.yaml'});

  final String overridesPath;

  String format(AuditReport report) {
    final log = {
      r'$schema': 'https://json.schemastore.org/sarif-2.1.0.json',
      'version': '2.1.0',
      'runs': [
        {
          'tool': {
            'driver': {
              'name': 'openapi_enum_patch',
              'version': packageVersion,
              'rules': [
                for (final issue in AuditIssue.values)
                  {
                    'id': issue.name,
                    'name': issue.shortName,
                    'shortDescription': {'text': issue.explanation},
                  },
              ],
            },
          },
          'results': [
            for (final finding in report.findings)
              {
                'ruleId': finding.issue.name,
                'level': 'warning',
                'message': {
                  'text':
                      '${finding.issue.shortName}: ${finding.entry.schemaKey} '
                          '(${finding.entry.className}) '
                          '${finding.detail == null ? '' : '${finding.detail} '}'
                          '[${finding.values.join(', ')}]',
                },
                'locations': [
                  {
                    'physicalLocation': {
                      'artifactLocation': {'uri': overridesPath},
                    },
                  },
                ],
              },
          ],
        },
      ],
    };
    return '${const JsonEncoder.withIndent('  ').convert(log)}\n';
  }
}
