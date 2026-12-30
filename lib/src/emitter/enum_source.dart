import '../models/enum_entry.dart';

/// The lines every generated enum file starts with, up to its imports.
const generatedHeader = '// coverage:ignore-file\n'
    '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
    '// ignore_for_file: type=lint, unused_import, '
    'invalid_annotation_target, unnecessary_import\n';

final RegExp _lineBreak = RegExp(r'\r\n|\r|\n');

/// Writes what the export says about [value] above its member.
void writeMemberDocs(StringBuffer buffer, EnumEntry entry, Object value) {
  final description = entry.schemaDescriptions[value];
  if (description != null) {
    for (final line in description.split(_lineBreak)) {
      buffer.writeln(line.trim().isEmpty ? '  ///' : '  /// ${line.trim()}');
    }
  }
  final deprecation = entry.schemaDeprecations[value];
  if (deprecation != null) {
    buffer.writeln('  @Deprecated(${dartLiteral(deprecation)})');
  }
}

/// String values must be quoted; integers must not.
///
/// A `$` has to be escaped along with the quote and the backslash: a value
/// like `USD$` would otherwise emit `'USD$'`, which Dart reads as the start
/// of an interpolation and refuses to compile. Control characters are
/// escaped too, so a value carrying a newline stays on one line.
String dartLiteral(Object value) {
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

/// The top-level helpers `swagger_parser` expects beside each enum when
/// `use_flutter_compute` is on. [decode] is a tear-off turning one raw value
/// into a member, [encode] the getter turning a member back.
void writeComputeHelpers(
  StringBuffer buffer,
  String className,
  String dartType, {
  required String decode,
  required String encode,
  bool needsCast = true,
}) {
  final cast = needsCast ? ' as $dartType?' : '';
  buffer
    ..writeln()
    ..writeln('// Flutter compute serialization functions for $className')
    ..writeln('FutureOr<$className> deserialize$className($dartType json) =>')
    ..writeln('    $decode(json);')
    ..writeln()
    ..writeln(
      'FutureOr<List<$className>> '
      'deserialize${className}List(List<$dartType> json) =>',
    )
    ..writeln('    json.map($decode).toList();')
    ..writeln()
    ..writeln('FutureOr<$dartType?> serialize$className($className? object) =>')
    ..writeln('    object?.$encode$cast;')
    ..writeln()
    ..writeln(
      'FutureOr<List<$dartType?>> '
      'serialize${className}List(List<$className>? objects) =>',
    )
    ..writeln('    objects?.map((e) => e.$encode$cast).toList() ?? [];');
}
