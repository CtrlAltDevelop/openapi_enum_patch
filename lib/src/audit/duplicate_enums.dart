import '../models/enum_entry.dart';

/// Groups of two or more enums that declare exactly the same values, in any
/// order — usually one enum copy-pasted under another name, generating two
/// identical Dart types. Single-value enums are skipped: they match by chance.
///
/// Each group and the list of groups are sorted by schema key.
List<List<EnumEntry>> findDuplicateEnums(Iterable<EnumEntry> entries) {
  final groups = <String, List<EnumEntry>>{};
  for (final entry in entries) {
    if (entry.values.length < 2) continue;
    final values = entry.values.map((v) => v.toString()).toList()..sort();
    final signature = '${entry.isIntegerEnum}|${values.join('\u0000')}';
    (groups[signature] ??= []).add(entry);
  }
  final duplicates = [
    for (final group in groups.values)
      if (group.length > 1)
        group..sort((a, b) => a.schemaKey.compareTo(b.schemaKey)),
  ]..sort((a, b) => a.first.schemaKey.compareTo(b.first.schemaKey));
  return duplicates;
}
