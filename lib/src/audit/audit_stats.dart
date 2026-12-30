import 'package:meta/meta.dart';

import '../models/enum_entry.dart';
import '../models/enum_override.dart';
import 'enum_audit.dart';

/// How much of a project's integer enums has names.
@immutable
class AuditStats {
  const AuditStats({
    required this.enums,
    required this.namedEnums,
    required this.values,
    required this.namedValues,
  });

  /// Counts the integer enums among [entries], naming them the way
  /// [EnumAuditor] does: from the export and from [overrides].
  factory AuditStats.of(
    Iterable<EnumEntry> entries,
    EnumOverrides overrides,
  ) {
    var enums = 0, namedEnums = 0, values = 0, namedValues = 0;
    for (final entry in entries) {
      if (!entry.isIntegerEnum) continue;
      final override =
          overrides.overrideFor(entry.schemaKey).alignedTo(entry.values);
      final all = <Object>{...entry.values, ...override.extra};
      final named = all
          .where(
            (v) =>
                override.names.containsKey(v) ||
                entry.schemaNames.containsKey(v),
          )
          .length;
      enums++;
      if (named == all.length) namedEnums++;
      values += all.length;
      namedValues += named;
    }
    return AuditStats(
      enums: enums,
      namedEnums: namedEnums,
      values: values,
      namedValues: namedValues,
    );
  }

  /// Integer enums counted, and how many of them are fully named.
  final int enums, namedEnums;

  /// Values of those enums, and how many of them have a name.
  final int values, namedValues;

  /// The share of values that have a name, from 0 to 100. A project with no
  /// integer enums is fully covered.
  double get coverage => values == 0 ? 100 : namedValues * 100 / values;

  /// The counts and [coverage] as JSON-encodable data.
  Map<String, Object?> toJson() => {
        'enums': enums,
        'namedEnums': namedEnums,
        'values': values,
        'namedValues': namedValues,
        'coverage': double.parse(coverage.toStringAsFixed(2)),
      };

  /// A one-line summary, for run output.
  String describe() => '$namedValues of $values values named '
      '(${coverage.toStringAsFixed(1)}%); '
      '$namedEnums of $enums integer enums complete';
}
