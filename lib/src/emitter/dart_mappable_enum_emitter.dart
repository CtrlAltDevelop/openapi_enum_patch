import '../models/enum_entry.dart';
import '../naming/dart_naming.dart';
import '../models/enum_override.dart';
import 'enum_emitter.dart';
import 'enum_source.dart';

/// Emits a `dart_mappable` enum, matching the shape `swagger_parser` produces
/// so the generated file drops straight into the existing output tree.
class DartMappableEnumEmitter implements EnumEmitter {
  const DartMappableEnumEmitter({
    this.useFlutterCompute = false,
    this.unknownMember,
  });

  /// When set, the enum gets a member of this name (unless it has one already)
  /// and `@MappableEnum(defaultValue: #name)`, so a value the schema does not
  /// declare decodes to it instead of throwing.
  final String? unknownMember;

  /// Mirrors `swagger_parser`'s `use_flutter_compute` option: when enabled the
  /// generator expects top-level `serialize…`/`deserialize…` helpers to exist
  /// alongside each enum, so they are emitted too.
  final bool useFlutterCompute;

  @override
  String emit(EnumEntry entry, EnumOverride override) {
    final resolved = ResolvedMembers.resolve(entry, override);
    final dartType = entry.isIntegerEnum ? 'int' : 'String';
    final requestedUnknown = override.unknown ?? unknownMember;
    final unknown = requestedUnknown == null
        ? null
        : DartNaming.safeMemberName(requestedUnknown);

    final buffer = StringBuffer()
      ..write(generatedHeader)
      ..writeln()
      ..writeln("import 'dart:async';")
      ..writeln()
      ..writeln("import 'package:dart_mappable/dart_mappable.dart';")
      ..writeln()
      ..writeln("part '${entry.fileStem}.mapper.dart';")
      ..writeln()
      ..writeln(
        unknown == null
            ? '@MappableEnum()'
            : '@MappableEnum(defaultValue: #$unknown)',
      )
      ..writeln('enum ${entry.className} {');

    final addUnknown =
        unknown != null && !resolved.members.any((m) => m.name == unknown);
    for (var i = 0; i < resolved.members.length; i++) {
      final member = resolved.members[i];
      final terminator = i == resolved.members.length - 1 && !addUnknown
          ? ';'
          : ',';
      if (i > 0) buffer.writeln();
      writeMemberDocs(buffer, entry, member.value);
      buffer
        ..writeln('  @MappableValue(${dartLiteral(member.value)})')
        ..writeln('  ${member.name}$terminator');
    }
    if (addUnknown) {
      if (resolved.members.isNotEmpty) buffer.writeln();
      buffer.writeln('  $unknown;');
    }

    buffer
      ..writeln()
      ..writeln('  String toJson() => toValue().toString();')
      ..writeln()
      ..writeln('  @override')
      ..writeln('  String toString() => toValue().toString();')
      ..writeln('}');

    if (useFlutterCompute) {
      writeComputeHelpers(
        buffer,
        entry.className,
        dartType,
        decode: '${entry.className}Mapper.fromValue',
        encode: 'toValue()',
      );
    }

    return buffer.toString();
  }
}
