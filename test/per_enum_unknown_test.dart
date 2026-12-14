import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:test/test.dart';

const _entry = EnumEntry(
  schemaKey: 'Svc.Level',
  className: 'SvcLevel',
  fileStem: 'svc_level',
  values: [0, 1],
  isIntegerEnum: true,
);

void main() {
  test('parses an unknown member from an override', () {
    final overrides = EnumOverrides.parse(
      'enums:\n  Svc.Level:\n    unknown: other\n',
    );

    expect(overrides.overrideFor('Svc.Level').unknown, 'other');
    expect(overrides.overrideFor('Svc.Level').isEmpty, isFalse);
  });

  test('the override unknown member wins over the global one', () {
    final source = const DartMappableEnumEmitter(
      unknownMember: 'unknown',
    ).emit(_entry, const EnumOverride(unknown: 'other'));

    expect(source, contains('@MappableEnum(defaultValue: #other)'));
    expect(source, contains('  other;'));
    expect(source, isNot(contains('unknown')));
  });

  test('an override alone enables the unknown member for that enum', () {
    final source = const DartMappableEnumEmitter().emit(
      _entry,
      const EnumOverride(unknown: 'other'),
    );

    expect(source, contains('@MappableEnum(defaultValue: #other)'));
  });

  test('survives alignment to declared values', () {
    const override = EnumOverride(names: {0: 'a'}, unknown: 'other');

    expect(override.alignedTo(const [0, 1]).unknown, 'other');
  });
}
