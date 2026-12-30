import 'enum_audit.dart';

/// Renders an [AuditReport] as JUnit XML, which Jenkins, GitLab, Azure
/// Pipelines and most other CI servers show as test results. Each finding is a
/// failed test case; a clean report is one passing case.
class JunitAuditFormatter {
  const JunitAuditFormatter();

  /// [report] as one `testsuite` document.
  String format(AuditReport report) {
    final count = report.findings.length;
    final buffer = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<testsuite name="openapi_enum_patch" '
        'tests="${count == 0 ? 1 : count}" failures="$count">',
      );
    if (count == 0) {
      buffer.writeln('  <testcase classname="enum_audit" name="all named"/>');
    }
    for (final finding in report.findings) {
      final detail = finding.detail == null ? '' : ' ${finding.detail}';
      buffer
        ..writeln(
          '  <testcase classname="${_escape(finding.entry.schemaKey)}" '
          'name="${_escape('${finding.issue.name}$detail')}">',
        )
        ..writeln(
          '    <failure message="${_escape(finding.issue.explanation)}">'
          '${_escape('${finding.entry.className}: ${finding.values}')}'
          '</failure>',
        )
        ..writeln('  </testcase>');
    }
    buffer.writeln('</testsuite>');
    return buffer.toString();
  }

  /// Characters XML 1.0 cannot carry even escaped.
  static final RegExp _illegal = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]');

  static String _escape(String value) => value
      .replaceAll(_illegal, '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
