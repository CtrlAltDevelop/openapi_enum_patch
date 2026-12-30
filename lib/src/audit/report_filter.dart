import '../models/enum_entry.dart';
import 'enum_audit.dart';

/// Whether [schemaKey] matches any of [patterns], where `*` stands for any run
/// of characters and everything else is literal.
bool matchesSchemaKey(String schemaKey, Iterable<String> patterns) =>
    patterns.any(
      (pattern) => RegExp(
        '^${pattern.split('*').map(RegExp.escape).join('.*')}\$',
        dotAll: true,
      ).hasMatch(schemaKey),
    );

/// [report] without the enums whose schema key matches [ignore], and, when
/// [only] is not empty, limited to the ones matching it.
///
/// Patterns are those of [matchesSchemaKey].
AuditReport filterReport(
  AuditReport report, {
  Iterable<String> ignore = const [],
  Iterable<String> only = const [],
}) {
  bool keep(EnumEntry entry) =>
      (only.isEmpty || matchesSchemaKey(entry.schemaKey, only)) &&
      !matchesSchemaKey(entry.schemaKey, ignore);

  return AuditReport(
    [
      for (final finding in report.findings)
        if (keep(finding.entry)) finding,
    ],
    schemaNamed: report.schemaNamed,
    duplicateEnums: [
      for (final group in report.duplicateEnums)
        if (group.where(keep).length > 1) group.where(keep).toList(),
    ],
  );
}
