import 'dart:io';

import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _schema =
    '{"components":{"schemas":{"Svc.Level":{"type":"integer","enum":[0,1],'
    '"x-enum-varnames":["low","high"],"x-enum-deprecated":[false,"use low"],'
    '"x-enum-descriptions":["Lowest","Highest"]}}}}';

EnumEntry _level() => const RegistryBuilder().buildFromJson(_schema).all.single;

AuditReport _audit(EnumOverrides overrides) => const EnumAuditor().audit(
      registry: const RegistryBuilder().buildFromJson(
        '{"components":{"schemas":{"Svc.Kind":{"type":"integer","enum":[0,1]}}}}',
      ),
      overrides: overrides,
    );

void main() {
  test('scaffold lists unnamed values, commented out so audit still fails', () {
    final yaml = scaffoldOverrides(_audit(const EnumOverrides.empty()));

    expect(yaml, contains('# 0: value0'));
    final parsed = EnumOverrides.parse(yaml);
    expect(parsed.bySchemaKey.keys, ['Svc.Kind']);
    expect(_audit(parsed).isClean, isFalse);
    expect(
      scaffoldOverrides(_audit(parsed), header: false),
      startsWith('  "Svc.Kind":'),
    );
  });

  test('prune removes only stale lines and keeps comments', () {
    const source = '''
# mine
enums:
  Svc.Kind:
    names:
      0: a # first
      1: b
      7: gone # old
''';

    final result = pruneStaleNames(source, _audit(EnumOverrides.parse(source)));

    expect(result.removed, {
      'Svc.Kind': [7],
    });
    expect(result.content, source.replaceFirst('      7: gone # old\n', ''));
  });

  test('prune leaves a flow mapping for the user', () {
    const source = 'enums:\n  Svc.Kind:\n    names: {0: a, 1: b, 7: c}\n';

    final result = pruneStaleNames(source, _audit(EnumOverrides.parse(source)));

    expect(result.changed, isFalse);
    expect(result.content, source);
    expect(result.skipped, {
      'Svc.Kind': [7],
    });
  });

  test('both emitters mark deprecated values', () {
    for (final emitter in const <EnumEmitter>[
      DartMappableEnumEmitter(),
      JsonSerializableEnumEmitter(),
    ]) {
      final out = emitter.emit(_level(), const EnumOverride());

      expect(out, contains("/// Highest\n  @Deprecated('use low')"));
      expect('@Deprecated'.allMatches(out), hasLength(1));
    }
  });

  test('json_serializable emitter emits values, unknown and helpers', () {
    final out = const JsonSerializableEnumEmitter(
      useFlutterCompute: true,
      unknownMember: 'unknown',
    ).emit(_level(), const EnumOverride(names: {0: 'json'}));

    expect(out, contains('@JsonEnum()\nenum SvcLevel {'));
    expect(out, contains('@JsonValue(0)\n  json\$(0),'));
    expect(out, contains('@JsonValue(null)\n  unknown(null);'));
    expect(out, contains('orElse: () => unknown'));
    expect(out, contains("String toString() => '\$json';"));
    expect(out, contains('json.map(SvcLevel.fromJson).toList();'));
  });

  test('GitHub formatter escapes and is silent when clean', () {
    final report = _audit(const EnumOverrides.empty());

    expect(
      const GithubFormatter(overridesPath: 'a,b.yaml').format(report),
      startsWith(
        '::warning file=a%2Cb.yaml,title=MISSING OVERRIDE::Svc.Kind (SvcKind)',
      ),
    );
    expect(const GithubFormatter().format(const AuditReport([])), isEmpty);
  });

  test('hoists enums from parameters and items only when asked', () {
    Map<String, Object?> document() => const SchemaCodec().decode('''
{"paths":{"/a":{
  "parameters":[{"name":"p","schema":{"type":"string","enum":["x"]}}],
  "get":{"parameters":[{"name":"q","schema":
    {"type":"array","items":{"type":"string","enum":["x"]}}}]}}},
 "components":{"schemas":{"A":{"properties":{"list":
   {"type":"array","items":{"type":"string","enum":["x"]}}}}}}}''');
    int hoist({required bool deep}) => const SchemaPreparer()
        .prepare(
          document(),
          SchemaPrep(
            hoistEnums: const {
              'Kind': ['x'],
            },
            hoistParametersAndItems: deep,
          ),
        )
        .hoistedEnums;

    expect(hoist(deep: false), 0);
    expect(hoist(deep: true), 3);
    expect(
      SchemaPreps.parse(
        'schemas:\n  s:\n    hoist_parameters_and_items: true\n',
      ).prepFor('s').hoistParametersAndItems,
      isTrue,
    );
  });

  group('project', () {
    late Directory root;

    File file(String path) => File(p.join(root.path, path));
    void write(String path, String content) => file(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    final script = p.absolute('bin/openapi_enum_patch.dart');
    Future<ProcessResult> run(List<String> args) =>
        Process.run('dart', [script, '--root', root.path, ...args]);

    setUp(() {
      root = Directory.systemTemp.createTempSync('oep_features_');
      write('swagger_parser.yaml', '''
swagger_parser:
  output_directory: lib/api
  schemes:
    - name: one
      schema_path: one.json
    - name: two
      schema_path: two.json
''');
      for (final (name, type) in [('one', 'One.Kind'), ('two', 'Two.Kind')]) {
        write(
          '$name.json',
          '{"paths":{},"components":{"schemas":'
              '{"$type":{"type":"integer","enum":[0]}}}}',
        );
        write('lib/api/models/${name}_kind.dart', '// old\n');
      }
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('--scheme limits patch and the audit', () async {
      write(
        'enum_overrides.yaml',
        'enums:\n  One.Kind:\n    names:\n      0: a\n'
            '  Two.Kind:\n    names:\n      0: b\n',
      );

      final result = await run(['patch', '--scheme', 'one', '--strict']);

      expect(result.exitCode, 0);
      expect(result.stderr, isEmpty);
      expect(
        file('lib/api/models/one_kind.dart').readAsStringSync(),
        contains('a;'),
      );
      expect(
        file('lib/api/models/two_kind.dart').readAsStringSync(),
        '// old\n',
      );
      expect((await run(['audit', '--scheme', 'nope'])).exitCode, 64);
    });

    test('init writes a new file and never edits an existing one', () async {
      expect((await run(['init', '--scheme', 'one'])).exitCode, 0);
      final created = file('enum_overrides.yaml').readAsStringSync();
      expect(created, contains('"One.Kind"'));
      expect(created, isNot(contains('Two.Kind')));

      final again = await run(['init']);
      expect(again.stdout, contains('"Two.Kind"'));
      expect(file('enum_overrides.yaml').readAsStringSync(), created);
    });

    test('prune --check reports without writing', () async {
      const source =
          'enums:\n  One.Kind:\n    names:\n      0: a\n      5: z\n';
      write('enum_overrides.yaml', source);

      expect((await run(['prune', '--check'])).exitCode, 1);
      expect(file('enum_overrides.yaml').readAsStringSync(), source);

      expect((await run(['prune'])).exitCode, 0);
      expect(
        file('enum_overrides.yaml').readAsStringSync(),
        isNot(contains('5: z')),
      );
    });

    test('reorganize --check lists moves and changes nothing', () async {
      final result = await run(['reorganize', '--check']);

      expect(result.exitCode, 1);
      expect(result.stdout, contains('Would move one_kind -> one/kind'));
      expect(file('lib/api/models/one_kind.dart').existsSync(), isTrue);
      expect(
        Directory(p.join(root.path, 'lib/api/models/one')).existsSync(),
        isFalse,
      );
    });

    test('run chains the stages and stops when the generator fails', () async {
      final ok = await run([
        'run',
        '--generator',
        'dart --version',
        '--no-build',
      ]);
      expect(ok.exitCode, 0, reason: '${ok.stderr}');
      expect(file('lib/api/models/one/kind.dart').existsSync(), isTrue);

      final failed = await run(['run', '--generator', 'dart nope.dart']);
      expect(failed.exitCode, isNot(0));
      expect(failed.stderr, contains('exited with'));
      expect(failed.stdout, isNot(contains('Enum override audit')));
    });
  });
}
