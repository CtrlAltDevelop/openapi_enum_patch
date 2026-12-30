import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:test/test.dart';

import 'support.dart';

const _schema = '''
{"components":{"schemas":{"Svc.Level":{"type":"integer","enum":[0,1],
"x-enum-varnames":["low","high"],
"x-enum-descriptions":["Least urgent.\\nSecond line.","Most urgent"]}}}}
''';

void main() {
  test('registry reads x-enum-descriptions zipped with the values', () {
    final entry =
        const RegistryBuilder().buildFromJson(_schema).byStem('svc_level')!;

    expect(entry.schemaDescriptions, {
      0: 'Least urgent.\nSecond line.',
      1: 'Most urgent',
    });
  });

  test('annotator writes descriptions above each member, once', () {
    final entry =
        const RegistryBuilder().buildFromJson(_schema).byStem('svc_level')!;
    String annotate(String source) => annotateEnum(
          source,
          className: 'SvcLevel',
          entry: entry,
          override: const EnumOverride(),
        );

    final source = annotate(plainEnum('SvcLevel', {'low': 0, 'high': 1}));

    expect(
      source,
      contains('  /// Least urgent.\n  /// Second line.\n  low(0),'),
    );
    expect(source, contains('  /// Most urgent\n  high(1);'));
    expect(annotate(source), source);
  });
}
