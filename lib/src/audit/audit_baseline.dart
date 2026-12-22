import 'dart:convert';

import 'package:meta/meta.dart';

import 'enum_audit.dart';

/// A snapshot of the findings a project already knows about, so CI can fail
/// only on findings that are new since the snapshot was taken.
@immutable
class AuditBaseline {
  const AuditBaseline(this.keys);

  factory AuditBaseline.fromReport(AuditReport report) =>
      AuditBaseline({for (final finding in report.findings) keyOf(finding)});

  /// Reads the JSON written by [toJsonString]. Throws [FormatException] when
  /// [source] is not a baseline document.
  factory AuditBaseline.parse(String source) {
    final Object? document = jsonDecode(source);
    final findings = document is Map ? document['findings'] : null;
    if (findings is! List) {
      throw const FormatException('Expected an object with a "findings" list.');
    }
    return AuditBaseline({for (final key in findings) key.toString()});
  }

  final Set<String> keys;

  /// A finding's identity: the issue, the enum and the exact values.
  static String keyOf(AuditFinding finding) =>
      '${finding.issue.name}|${finding.entry.schemaKey}|'
      '${finding.detail ?? ''}|${finding.values.join(',')}';

  /// [report] without the findings this baseline already contains.
  AuditReport newFindingsOf(AuditReport report) => AuditReport(
        [
          for (final finding in report.findings)
            if (!keys.contains(keyOf(finding))) finding,
        ],
        schemaNamed: report.schemaNamed,
        duplicateEnums: report.duplicateEnums,
      );

  String toJsonString() => '${const JsonEncoder.withIndent('  ').convert({
            'findings': keys.toList()..sort()
          })}\n';
}
