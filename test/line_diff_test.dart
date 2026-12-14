import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:test/test.dart';

void main() {
  test('shows a new file as all additions', () {
    final diff = unifiedDiff(path: 'a.dart', before: null, after: 'x\ny\n');

    expect(diff, contains('--- /dev/null'));
    expect(diff, contains('+++ a.dart'));
    expect(diff, contains('+x\n+y'));
  });

  test('shows only the changed lines of an existing file', () {
    final diff = unifiedDiff(
      path: 'a.dart',
      before: 'one\ntwo\nthree\n',
      after: 'one\n2\nthree\n',
    );

    expect(diff, contains('-two'));
    expect(diff, contains('+2'));
    expect(diff, contains(' one'));
  });

  test('is empty when nothing changed', () {
    expect(unifiedDiff(path: 'a', before: 'x\n', after: 'x\n'), isEmpty);
  });
}
