import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:test/test.dart';

const _schema = '''
{"components":{"schemas":{"Svc.Level":{"type":"integer","enum":[0,1],
"x-enum-varnames":["low","high"],
"x-enum-descriptions":["Least urgent.\\nSecond line.","Most urgent"]}}}}
''';

void main() {
  test('registry reads x-enum-descriptions zipped with the values', () {
    final entry = const RegistryBuilder()
        .buildFromJson(_schema)
        .byStem('svc_level')!;

    expect(entry.schemaDescriptions, {
      0: 'Least urgent.\nSecond line.',
      1: 'Most urgent',
    });
  });

  test('emitter writes descriptions as doc comments above each member', () {
    final entry = const RegistryBuilder()
        .buildFromJson(_schema)
        .byStem('svc_level')!;

    final source = const DartMappableEnumEmitter().emit(
      entry,
      const EnumOverride(),
    );

    expect(
      source,
      contains(
        '  /// Least urgent.\n  /// Second line.\n'
        '  @MappableValue(0)\n  low,',
      ),
    );
    expect(source, contains('  /// Most urgent\n  @MappableValue(1)\n  high;'));
  });
}
