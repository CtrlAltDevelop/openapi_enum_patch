import '../models/enum_entry.dart';
import '../naming/dart_naming.dart';
import '../models/enum_override.dart';
import 'enum_emitter.dart';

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
      ..writeln('// coverage:ignore-file')
      ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND')
      ..writeln(
        '// ignore_for_file: type=lint, unused_import, '
        'invalid_annotation_target, unnecessary_import',
      )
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
      final description = entry.schemaDescriptions[member.value];
      if (description != null) {
        for (final line in description.split('\n')) {
          buffer.writeln(
            line.trim().isEmpty ? '  ///' : '  /// ${line.trim()}',
          );
        }
      }
      buffer
        ..writeln('  @MappableValue(${_literal(member.value)})')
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
      _writeComputeHelpers(buffer, entry.className, dartType);
    }

    return buffer.toString();
  }

  void _writeComputeHelpers(
    StringBuffer buffer,
    String className,
    String dartType,
  ) {
    buffer
      ..writeln()
      ..writeln('// Flutter compute serialization functions for $className')
      ..writeln('FutureOr<$className> deserialize$className($dartType json) =>')
      ..writeln('    ${className}Mapper.fromValue(json);')
      ..writeln()
      ..writeln(
        'FutureOr<List<$className>> '
        'deserialize${className}List(List<$dartType> json) =>',
      )
      ..writeln('    json.map(${className}Mapper.fromValue).toList();')
      ..writeln()
      ..writeln(
        'FutureOr<$dartType?> '
        'serialize$className($className? object) =>',
      )
      ..writeln('    object?.toValue() as $dartType?;')
      ..writeln()
      ..writeln(
        'FutureOr<List<$dartType?>> '
        'serialize${className}List(List<$className>? objects) =>',
      )
      ..writeln(
        '    objects?.map((e) => e.toValue() as $dartType?).toList() '
        '?? [];',
      );
  }

  /// String values must be quoted; integers must not.
  ///
  /// A `$` has to be escaped along with the quote and the backslash: a value
  /// like `USD$` would otherwise emit `'USD$'`, which Dart reads as the start
  /// of an interpolation and refuses to compile. Control characters are
  /// escaped too, so a value carrying a newline stays on one line.
  String _literal(Object value) {
    if (value is int) return '$value';
    final escaped = value
        .toString()
        .replaceAll(r'\', r'\\')
        .replaceAll(r'$', r'\$')
        .replaceAll("'", r"\'")
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r')
        .replaceAll('\t', r'\t');
    return "'$escaped'";
  }
}
