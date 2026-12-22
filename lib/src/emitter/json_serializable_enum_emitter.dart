import '../models/enum_entry.dart';
import '../models/enum_override.dart';
import '../naming/dart_naming.dart';
import 'enum_emitter.dart';
import 'enum_source.dart';

/// Emits a `json_serializable` enum: `@JsonEnum` with a `@JsonValue` per
/// member, plus the `fromJson` / `toJson` pair `swagger_parser` clients call.
class JsonSerializableEnumEmitter implements EnumEmitter {
  const JsonSerializableEnumEmitter({
    this.useFlutterCompute = false,
    this.unknownMember,
  });

  final bool useFlutterCompute;

  /// When set, unrecognised values decode to a member of this name, added to
  /// the enum unless it has one already.
  final String? unknownMember;

  @override
  String emit(EnumEntry entry, EnumOverride override) {
    final name = entry.className;
    final type = entry.isIntegerEnum ? 'int' : 'String';
    final requested = override.unknown ?? unknownMember;
    final unknown = requested == null ? null : _memberName(requested);
    final members = [
      for (final m in ResolvedMembers.resolve(entry, override).members)
        (name: _memberName(m.name), value: m.value),
    ];
    final addUnknown =
        unknown != null && !members.any((m) => m.name == unknown);
    final nullable = addUnknown ? '$type?' : type;

    final buffer = StringBuffer()
      ..write(generatedHeader)
      ..writeln()
      ..writeln("import 'dart:async';")
      ..writeln()
      ..writeln("import 'package:json_annotation/json_annotation.dart';")
      ..writeln()
      ..writeln('@JsonEnum()')
      ..writeln('enum $name {');
    for (var i = 0; i < members.length; i++) {
      final member = members[i];
      final last = i == members.length - 1 && !addUnknown;
      final literal = dartLiteral(member.value);
      writeMemberDocs(buffer, entry, member.value);
      buffer
        ..writeln('  @JsonValue($literal)')
        ..writeln('  ${member.name}($literal)${last ? ';' : ','}')
        ..writeln();
    }
    if (addUnknown) {
      buffer
        ..writeln('  @JsonValue(null)')
        ..writeln('  $unknown(null);')
        ..writeln();
    }

    final orElse = unknown == null ? '' : ', orElse: () => $unknown';
    buffer
      ..writeln('  const $name(this.json);')
      ..writeln()
      ..writeln('  factory $name.fromJson($type json) =>')
      ..writeln('      values.firstWhere((e) => e.json == json$orElse);')
      ..writeln()
      ..writeln('  final $nullable json;')
      ..writeln()
      ..writeln('  $nullable toJson() => json;')
      ..writeln()
      ..writeln('  @override')
      ..writeln(r"  String toString() => '$json';")
      ..writeln('}');

    if (useFlutterCompute) {
      writeComputeHelpers(
        buffer,
        name,
        type,
        decode: '$name.fromJson',
        encode: 'json',
        needsCast: false,
      );
    }
    return buffer.toString();
  }

  /// `json` and `fromJson` are taken by the field and constructor emitted here.
  String _memberName(String name) {
    final safe = DartNaming.safeMemberName(name);
    return safe == 'json' || safe == 'fromJson' ? '$safe\$' : safe;
  }
}
