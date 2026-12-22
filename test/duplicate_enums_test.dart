import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:test/test.dart';

EnumEntry _e(String key, List<Object> values, {bool int = true}) => EnumEntry(
      schemaKey: key,
      className: key,
      fileStem: key.toLowerCase(),
      values: values,
      isIntegerEnum: int,
    );

void main() {
  test('groups enums that declare the same values in any order', () {
    final groups = findDuplicateEnums([
      _e('A', [1, 2, 3]),
      _e('B', [3, 2, 1]),
      _e('C', [1, 2]),
    ]);

    expect(groups, hasLength(1));
    expect(groups.single.map((e) => e.schemaKey), ['A', 'B']);
  });

  test('does not mix integer and string enums', () {
    expect(
      findDuplicateEnums([
        _e('A', [1, 2]),
        _e('B', ['1', '2'], int: false),
      ]),
      isEmpty,
    );
  });

  test('ignores single-value enums', () {
    expect(
      findDuplicateEnums([
        _e('A', [1]),
        _e('B', [1]),
      ]),
      isEmpty,
    );
  });

  test('audit reports duplicates without making the report unclean', () {
    final registry = EnumRegistry({
      'a': _e('A', ['x', 'y'], int: false).copyWithStem('a'),
      'b': _e('B', ['x', 'y'], int: false).copyWithStem('b'),
    });
    final report = const EnumAuditor().audit(
      registry: registry,
      overrides: const EnumOverrides.empty(),
    );

    expect(report.isClean, isTrue);
    expect(report.duplicateEnums, hasLength(1));
    expect(report.toJson()['duplicateEnums'], [
      ['A', 'B'],
    ]);
    expect(AuditFormatter().format(report), contains('DUPLICATE ENUMS'));
  });
}

extension on EnumEntry {
  EnumEntry copyWithStem(String stem) => EnumEntry(
        schemaKey: schemaKey,
        className: className,
        fileStem: stem,
        values: values,
        isIntegerEnum: isIntegerEnum,
      );
}
