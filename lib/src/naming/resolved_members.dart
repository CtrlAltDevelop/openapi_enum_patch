import '../models/enum_entry.dart';
import '../models/enum_override.dart';
import '../naming/dart_naming.dart';

/// The member names and values the generator will emit, after applying an
/// override on top of the schema.
class ResolvedMembers {
  const ResolvedMembers(this.members, {this.collisions = const {}});

  /// Builds the effective member list: schema values first, then any `extra`
  /// values the override adds that the schema does not declare.
  ///
  /// Each value takes its name from the first source that has one — the
  /// override, then the names the export declares, then the `fieldN` fallback
  /// that made this package necessary.
  factory ResolvedMembers.resolve(EnumEntry entry, EnumOverride rawOverride) {
    final override = rawOverride.alignedTo(entry.values);
    final declared = entry.values.toSet();
    final values = <Object>[
      ...entry.values,
      ...override.extra.toSet().difference(declared),
    ];

    // Pass 1 — the identifier each value asks for.
    final requested = <({String name, Object value})>[
      for (final value in values)
        (name: memberNameFor(entry, override, value), value: value),
    ];

    final valuesByName = <String, List<Object>>{};
    for (final member in requested) {
      (valuesByName[member.name] ??= <Object>[]).add(member.value);
    }

    // Pass 2 — the generator suffixes a repeated identifier 2, 3, …
    final used = <String>{};
    final members = <({String name, Object value})>[];
    for (final member in requested) {
      var name = member.name;
      for (var n = 2; !used.add(name); n++) {
        name = '${member.name}$n';
      }
      members.add((name: name, value: member.value));
    }

    return ResolvedMembers(
      members,
      collisions: {
        for (final entry in valuesByName.entries)
          if (entry.value.length > 1) entry.key: entry.value,
      },
    );
  }

  /// The identifier [value] generates as, before collisions are resolved.
  static String memberNameFor(
    EnumEntry entry,
    EnumOverride override,
    Object value,
  ) =>
      DartNaming.safeMemberName(
        override.names[value] ??
            entry.schemaNames[value] ??
            (value is num && value < 0
                ? 'fieldMinus${value.abs()}'.replaceAll('.', 'Point')
                : '$value'),
        enumName: entry.className,
      );

  final List<({String name, Object value})> members;

  /// Identifiers that more than one value asked for, as `name -> values`.
  ///
  /// Empty for a healthy enum. The audit reports these, because a suffixed
  /// pair in the output is a naming mistake made visible, not a fix.
  final Map<String, List<Object>> collisions;

  bool get isEmpty => members.isEmpty;
}
