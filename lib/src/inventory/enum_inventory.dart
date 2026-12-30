import 'package:meta/meta.dart';

import '../naming/resolved_members.dart';
import '../models/enum_entry.dart';
import '../models/enum_override.dart';
import '../naming/name_case.dart';

/// Where a member's name comes from.
enum NameSource {
  /// `enum_overrides.yaml`.
  override,

  /// The export's own vendor extension.
  export,

  /// The value itself: `field0` for an integer, the text for a string.
  value,
}

/// One member an enum will be generated with.
@immutable
class ListedMember {
  const ListedMember({
    required this.name,
    required this.value,
    required this.source,
  });

  /// The Dart identifier.
  final String name;

  /// The value on the wire.
  final Object value;

  /// Where [name] comes from.
  final NameSource source;
}

/// One enum and the members it will be generated with.
@immutable
class ListedEnum {
  const ListedEnum({required this.entry, required this.members});

  /// The enum as the schema declares it.
  final EnumEntry entry;

  /// Its members, in the order they are emitted.
  final List<ListedMember> members;

  /// The enum as JSON-encodable data.
  Map<String, Object?> toJson() => {
        'schemaKey': entry.schemaKey,
        'className': entry.className,
        'file': '${entry.fileStem}.dart',
        'type': entry.isIntegerEnum ? 'int' : 'String',
        'members': [
          for (final m in members)
            {'name': m.name, 'value': m.value, 'source': m.source.name},
        ],
      };
}

/// Every enum in [registry] with the members [overrides] and the export give
/// it, sorted by schema key. With [nameCase] the names are re-cased as
/// [applyNameCase] does, and each source stays the one it was before that.
List<ListedEnum> listEnums(
  EnumRegistry registry,
  EnumOverrides overrides, {
  NameCase? nameCase,
}) {
  final named = nameCase == null
      ? (registry: registry, overrides: overrides)
      : applyNameCase(registry, overrides, nameCase);
  return [
    for (final entry in registry.sortedBySchemaKey)
      _list(
        entry,
        overrides.overrideFor(entry.schemaKey).alignedTo(entry.values),
        named.registry.bySchemaKey(entry.schemaKey)!,
        named.overrides.overrideFor(entry.schemaKey),
      ),
  ];
}

ListedEnum _list(
  EnumEntry entry,
  EnumOverride override,
  EnumEntry named,
  EnumOverride namedOverride,
) =>
    ListedEnum(
      entry: entry,
      members: [
        for (final member
            in ResolvedMembers.resolve(named, namedOverride).members)
          ListedMember(
            name: member.name,
            value: member.value,
            source: override.names.containsKey(member.value)
                ? NameSource.override
                : entry.schemaNames.containsKey(member.value)
                    ? NameSource.export
                    : NameSource.value,
          ),
      ],
    );
