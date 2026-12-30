import '../models/enum_entry.dart';
import '../models/enum_override.dart';
import '../naming/dart_naming.dart';
import '../naming/resolved_members.dart';

final RegExp _lineBreak = RegExp(r'\r\n|\r|\n');

/// [value] as a single-quoted Dart string literal.
String dartLiteral(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll(r'$', r'\$')
      .replaceAll("'", r"\'")
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r')
      .replaceAll('\t', r'\t');
  return "'$escaped'";
}

/// Adds to a generated enum what `swagger_parser` has no option for: a doc
/// comment and `@Deprecated` per value, and a per-enum `unknown` member.
///
/// Returns [source] unchanged when it declares no `enum [className]`. Running
/// it again on its own output changes nothing.
String annotateEnum(
  String source, {
  required String className,
  required EnumEntry entry,
  required EnumOverride override,
  String? unknownMember,
}) {
  final name = RegExp.escape(className);
  final body = RegExp(
    '^enum $name \\{\\n(.*?);\\n\\n  const $name\\(',
    multiLine: true,
    dotAll: true,
  ).firstMatch(source);
  if (body == null) return source;

  var members = body.group(1)!;
  for (final member in ResolvedMembers.resolve(entry, override).members) {
    final doc = entry.schemaDescriptions[member.value];
    final deprecation = entry.schemaDeprecations[member.value];
    if (doc == null && deprecation == null) continue;
    final line = RegExp(
      '((?:^  (?:///|@Deprecated).*\\n)*)'
      '((?:^  @MappableValue.*\\n)?^  ${RegExp.escape(member.name)}\\()',
      multiLine: true,
    );
    members = members.replaceFirstMapped(line, (match) {
      final added = StringBuffer();
      if (doc != null) {
        for (final text in doc.split(_lineBreak)) {
          added.writeln(text.trim().isEmpty ? '  ///' : '  /// ${text.trim()}');
        }
      }
      if (deprecation != null) {
        added.writeln('  @Deprecated(${dartLiteral(deprecation)})');
      }
      return '$added${match[2]}';
    });
  }

  final requested = override.unknown ?? unknownMember;
  final unknown = requested == null
      ? null
      : DartNaming.safeMemberName(requested, enumName: className);
  final addUnknown = unknown != null &&
      !RegExp('^  ${RegExp.escape(unknown)}\\(', multiLine: true)
          .hasMatch(members);
  if (addUnknown) {
    final annotation =
        members.contains('@MappableValue') ? '  @MappableValue(null)\n' : '';
    members = '$members,\n$annotation  $unknown(null)';
  }

  var result = source.replaceRange(
    body.start,
    body.end,
    'enum $className {\n$members;\n\n  const $className(',
  );
  if (!addUnknown) return result;

  // The unknown member has no wire value, so the field turns nullable and the
  // factory the generated models call stops throwing.
  result = result
      .replaceFirstMapped(
        RegExp('^  final (\\w+) value;', multiLine: true),
        (m) => '  final ${m[1]}? value;',
      )
      .replaceFirstMapped(
        RegExp(r'^  (\w+) toJson\(\) =>', multiLine: true),
        (m) => '  ${m[1]}? toJson() =>',
      )
      .replaceFirst(
          '_\$${className}EnumMap[this]!', '_\$${className}EnumMap[this]')
      .replaceFirst(
        '\$enumDecode(_\$${className}EnumMap, json)',
        '\$enumDecode(\n        _\$${className}EnumMap,\n        json,\n'
            '        unknownValue: $className.$unknown,\n      )',
      )
      .replaceFirst(
        RegExp(
          'orElse: \\(\\) =>\\s*throw FormatException\\([^\\n]*?$name value[^\\n]*?, json\\),',
        ),
        'orElse: () => $unknown,',
      );
  return result;
}
