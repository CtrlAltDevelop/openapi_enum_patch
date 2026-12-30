import 'dart:convert';

import '../audit/enum_audit.dart';

/// The `enum_overrides.yaml` entries that would answer the unnamed enums in
/// [report], or an empty string when there are none.
///
/// Every name is left commented out, so the audit keeps failing until someone
/// writes a real one. With [header] false the `enums:` line is omitted, for
/// pasting into an existing file. A name in [suggestions] (see
/// `suggestNames`) replaces the `fieldN` placeholder of its line.
String scaffoldOverrides(
  AuditReport report, {
  bool header = true,
  Map<String, Map<Object, String>> suggestions = const {},
}) {
  final unnamed = report.findings.where(
    (f) =>
        f.issue == AuditIssue.missingOverride ||
        f.issue == AuditIssue.missingNames,
  );
  if (unnamed.isEmpty) return '';

  final buffer = StringBuffer();
  if (header) buffer.writeln('enums:');
  for (final finding in unnamed) {
    buffer
      ..writeln('  ${jsonEncode(finding.entry.schemaKey)}:')
      ..writeln('    names:');
    for (final value in finding.values) {
      final guess = suggestions[finding.entry.schemaKey]?[value];
      buffer.writeln(
        '      # ${jsonEncode(value)}: '
        '${guess == null ? 'field$value' : jsonEncode(guess)}',
      );
    }
  }
  return buffer.toString();
}
