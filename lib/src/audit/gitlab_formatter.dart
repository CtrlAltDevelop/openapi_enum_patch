import 'dart:convert';

import 'audit_baseline.dart';
import 'enum_audit.dart';

/// Renders an [AuditReport] as a GitLab Code Quality report, one issue per
/// finding, located at [overridesPath].
class GitlabFormatter {
  const GitlabFormatter({this.overridesPath = 'enum_overrides.yaml'});

  /// The file each issue points at, where it is fixed.
  final String overridesPath;

  /// [report] as a JSON array of Code Quality issues.
  String format(AuditReport report) {
    final issues = [
      for (final finding in report.findings)
        {
          'description': '${finding.issue.shortName}: '
              '${finding.entry.schemaKey} (${finding.entry.className}) '
              '${finding.detail == null ? '' : '${finding.detail} '}'
              '[${finding.values.join(', ')}]',
          'check_name': finding.issue.name,
          'fingerprint': AuditBaseline.keyOf(finding),
          'severity': 'minor',
          'location': {
            'path': overridesPath,
            'lines': {'begin': 1},
          },
        },
    ];
    return '${const JsonEncoder.withIndent('  ').convert(issues)}\n';
  }
}
