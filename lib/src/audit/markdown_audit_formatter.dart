import 'enum_audit.dart';

/// Renders an [AuditReport] as Markdown, for PR comments and CI summaries.
class MarkdownAuditFormatter {
  const MarkdownAuditFormatter({this.overridesPath});

  final String? overridesPath;

  String format(AuditReport report) {
    final buffer = StringBuffer()
      ..writeln('## Enum override audit')
      ..writeln();

    if (report.findings.isNotEmpty) {
      buffer
        ..writeln('| Issue | Schema | Class | Values |')
        ..writeln('| --- | --- | --- | --- |');
      for (final finding in report.findings) {
        final detail = finding.detail == null ? '' : '`${finding.detail}`: ';
        buffer.writeln(
          '| ${finding.issue.shortName} | `${finding.entry.schemaKey}` | '
          '`${finding.entry.className}` | '
          '${_cell('$detail${finding.values.join(', ')}')} |',
        );
      }
      buffer.writeln();
    }

    if (report.duplicateEnums.isNotEmpty) {
      buffer
        ..writeln('### Duplicate enums')
        ..writeln();
      for (final group in report.duplicateEnums) {
        buffer.writeln('- ${group.map((e) => '`${e.schemaKey}`').join(', ')}');
      }
      buffer.writeln();
    }

    if (report.schemaNamed > 0) {
      buffer.writeln(
        '${report.schemaNamed} enum(s) took their member names from the '
        'export itself.',
      );
    }
    if (report.isClean) {
      buffer.writeln('All generated integer enums are fully named.');
    } else {
      buffer.writeln(
        '${report.findings.length} enum(s) need attention in '
        '${overridesPath ?? 'the overrides file'}.',
      );
    }
    return buffer.toString();
  }

  static final RegExp _lineBreaks = RegExp(r'[\r\n]+');

  static String _cell(String text) =>
      text.replaceAll('|', r'\|').replaceAll(_lineBreaks, ' ');
}
