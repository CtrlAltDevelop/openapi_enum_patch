import 'dart:convert';
import 'dart:io';

import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

EnumRegistry _registry(Map<String, Object?> schemas) =>
    const RegistryBuilder().build([
      {
        'components': {'schemas': schemas},
      },
    ]);

Map<String, Object?> _int(List<Object?> values, [Map<String, Object?>? more]) =>
    {'type': 'integer', 'enum': values, ...?more};

void main() {
  final registry = _registry({
    'A.Level': _int([0, 1]),
    'B.Level': _int([
      0,
      1,
    ], {
      'x-enum-varnames': ['Low', 'IN_PROGRESS'],
    }),
    'Legacy.Kind': _int([5]),
  });
  const none = EnumOverrides.empty();
  final report = const EnumAuditor().audit(registry: registry, overrides: none);

  test('filterReport ignores and limits by pattern', () {
    expect(matchesSchemaKey('A.Level', ['A.*']), isTrue);
    expect(matchesSchemaKey('AxLevel', ['A.*']), isFalse);
    final ignored = filterReport(report, ignore: ['Legacy.*']);
    expect(ignored.findings.map((f) => f.entry.schemaKey), ['A.Level']);
    expect(filterReport(report, only: ['Legacy.*']).findings, hasLength(1));
  });

  test('AuditStats counts named values', () {
    final stats = AuditStats.of(registry.all, none);
    expect((stats.enums, stats.namedEnums), (3, 1));
    expect((stats.values, stats.namedValues), (5, 2));
    expect(stats.coverage, 40);
    expect(stats.toJson()['coverage'], 40);
    expect(AuditStats.of([], none).coverage, 100);
  });

  test('listEnums reports where each name comes from', () {
    final listed = listEnums(
      registry,
      EnumOverrides.parse('enums:\n  A.Level:\n    names:\n      0: low\n'),
    );
    expect(
      listed.first.members.map((m) => '${m.name}:${m.source.name}'),
      ['low:override', 'value1:value'],
    );
    expect(listed[1].members.first.source, NameSource.export);
    expect(listed.first.toJson()['type'], 'int');
  });

  test('listEnums re-cases names without changing their source', () {
    final listed = listEnums(
      _registry({
        'S': {
          'type': 'string',
          'enum': ['NOT_FOUND'],
        },
      }),
      none,
      nameCase: NameCase.camel,
    );
    final member = listed.single.members.single;
    expect((member.name, member.source), ('notFound', NameSource.value));
  });

  test('diffEnums finds additions, removals and breaking changes', () {
    final before = _registry({
      'S': _int([0, 1]),
      'Gone': _int([0]),
      'Same': _int([0]),
    });
    final after = _registry({
      'S': _int([0, 2]),
      'Same': _int([0]),
      'New': _int([0]),
    });
    final changes = diffEnums(before, after);
    expect(changes.map((c) => c.schemaKey), ['Gone', 'New', 'S']);
    expect(changes.map((c) => c.isBreaking), [true, false, true]);
    expect(changes.last.describe(), 'S: added [2] removed [1]');
  });

  test('JunitAuditFormatter escapes and passes when clean', () {
    final xml = const JunitAuditFormatter().format(
      const EnumAuditor().audit(
        registry: _registry({
          'A<&"B': _int([0])
        }),
        overrides: none,
      ),
    );
    expect(xml, contains('classname="A&lt;&amp;&quot;B"'));
    expect(xml, contains('failures="1"'));
    expect(
      const JunitAuditFormatter().format(const AuditReport([])),
      contains('tests="1" failures="0"'),
    );
  });

  test('GitlabFormatter writes one issue with a unique fingerprint', () {
    final issues =
        jsonDecode(const GitlabFormatter().format(report)) as List<Object?>;
    expect(issues, hasLength(2));
    expect(
      {for (final i in issues) (i! as Map)['fingerprint']},
      hasLength(2),
    );
  });

  test('mergeOverrides lets later documents win value by value', () {
    final merged = mergeOverrides([
      EnumOverrides.parse(
        'enums:\n  S:\n    names: {0: a, 1: b}\n    extra: [3]\n'
        '    unknown: u\n',
      ),
      EnumOverrides.parse('enums:\n  S:\n    names: {1: c}\n    extra: [3]\n'),
    ]);
    final s = merged.overrideFor('S');
    expect(s.names, {0: 'a', 1: 'c'});
    expect(s.extra, [3]);
    expect(s.unknown, 'u');
  });

  test('NameCase converts common exporter spellings', () {
    expect(NameCase.camel.apply('IN_PROGRESS'), 'inProgress');
    expect(NameCase.camel.apply('InProgress'), 'inProgress');
    expect(NameCase.camel.apply('HTTPError'), 'httpError');
    expect(NameCase.camel.apply('inProgress'), 'inProgress');
    expect(NameCase.snake.apply('In Progress'), 'in_progress');
    expect(NameCase.camel.apply('+'), '+');
  });

  test('applyNameCase covers export, override and string names', () {
    final cased = applyNameCase(
      _registry({
        'S': {
          'type': 'string',
          'enum': ['NOT_FOUND', 'notFound'],
        },
        'B': _int([
          0
        ], {
          'x-enum-varnames': ['VeryLow'],
        }),
      }),
      EnumOverrides.parse('enums:\n  A:\n    names: {0: Very_High}\n'),
      NameCase.camel,
    );
    expect(cased.registry.bySchemaKey('B')!.schemaNames, {0: 'veryLow'});
    expect(cased.overrides.overrideFor('A').names, {0: 'veryHigh'});
    // Names that only collide once re-cased are still audited.
    final audit = const EnumAuditor().audit(
      registry: cased.registry,
      overrides: cased.overrides,
    );
    expect(audit.byIssue(AuditIssue.duplicateNames), hasLength(1));
  });

  test('suggestNames uses descriptions, then a named twin', () {
    final r = _registry({
      'Described': _int([
        7,
        8,
      ], {
        'x-enum-descriptions': [
          'Not found',
          'a much too long description here'
        ],
      }),
      'Named': _int([
        0,
        1,
      ], {
        'x-enum-varnames': ['off', 'on'],
      }),
      'Twin': _int([0, 1]),
    });
    final suggestions = suggestNames(r, none);
    expect(suggestions['Described'], {7: 'notFound'});
    expect(suggestions['Twin'], {0: 'off', 1: 'on'});
    final scaffold = scaffoldOverrides(
      const EnumAuditor().audit(registry: r, overrides: none),
      suggestions: suggestions,
    );
    expect(scaffold, contains('# 0: "off"'));
    expect(scaffold, contains('# 8: value8'));
    expect(EnumOverrides.parse(scaffold).overrideFor('Twin').names, isEmpty);
  });

  group('CLI', () {
    late Directory root;
    final script = p.absolute('bin/openapi_enum_patch.dart');
    Future<ProcessResult> run(List<String> args) =>
        Process.run('dart', [script, '--root', root.path, ...args]);
    void write(String path, String content) => File(p.join(root.path, path))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    String read(String path) =>
        File(p.join(root.path, path)).readAsStringSync();

    setUp(() {
      root = Directory.systemTemp.createTempSync('oep_v17_');
      write(
        'swagger_parser.yaml',
        'swagger_parser:\n  output_directory: lib/api\n'
            '  schema_path: schema.json\n',
      );
      write(
        'schema.json',
        '{"components":{"schemas":{"Level":{"type":"integer",'
            '"enum":[0,1],"x-enum-varnames":["VeryLow"]}}}}',
      );
      write(
          'old.json', '{"components":{"schemas":{"Level":{"enum":[0,1,2]}}}}');
      write('lib/api/models/level.dart', '// old\n@MappableEnum()\n');
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('gates: --fail-on, --min-coverage, --stats, --strict-keys', () async {
      expect((await run(['audit'])).exitCode, 0);
      expect((await run(['audit', '--fail-on', 'staleNames'])).exitCode, 0);
      expect((await run(['audit', '--fail-on', 'missingNames'])).exitCode, 1);
      final stats = await run(['audit', '--stats', '--min-coverage', '60']);
      expect(stats.stderr, contains('1 of 2 values named'));
      expect(stats.exitCode, 1);
      for (final bad in ['x', 'nan', '101', '-1']) {
        expect((await run(['audit', '--min-coverage', bad])).exitCode, 64);
      }
      write('enum_overrides.yaml', 'enums:\n  Typo:\n    names: {0: a}\n');
      expect((await run(['audit', '--strict-keys'])).exitCode, 1);
      final patch = await run(['patch', '--strict-keys', '-f', 'junit']);
      expect(patch.exitCode, 1);
      expect(patch.stderr, contains('override key "Typo"'));
    });

    test('--ignore, --output, --format junit and gitlab', () async {
      final clean = await run(['audit', '--strict', '--ignore', 'Lev*']);
      expect(clean.exitCode, 0);
      await run(['audit', '--format', 'junit', '--output', 'out/a.xml']);
      expect(read('out/a.xml'), contains('<testsuite'));
      final gitlab = await run(['audit', '--format', 'gitlab']);
      expect(jsonDecode(gitlab.stdout as String), hasLength(1));
    });

    test('list and compare', () async {
      final list = await run(['list', '--format', 'json']);
      expect(
        (jsonDecode(list.stdout as String) as List).single,
        containsPair('schemaKey', 'Level'),
      );
      final compare =
          await run(['compare', '--against', 'old.json', '--check']);
      expect(compare.stdout, contains('BREAKING Level: removed [2]'));
      expect(compare.exitCode, 1);
      expect((await run(['compare'])).exitCode, 64);
      final only = await run(
        ['compare', '--against', 'old.json', '--only', 'Other', '--check'],
      );
      expect(only.exitCode, 0);
      write('bad.yaml', 'enums: 1\n');
      final bad = await run(['list', '--merge-overrides', 'bad.yaml']);
      expect(bad.stderr, contains('could not read bad.yaml'));
    });

    test('--name-case and --merge-overrides reach patch', () async {
      write('extra.yaml', 'enums:\n  Level:\n    names: {1: Very_High}\n');
      final result = await run(
        ['patch', '--name-case', 'camel', '--merge-overrides', 'extra.yaml'],
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(read('lib/api/models/level.dart'), contains('veryLow'));
      expect(read('lib/api/models/level.dart'), contains('veryHigh'));
      expect(
        (await run(['patch', '--merge-overrides', 'nope.yaml'])).exitCode,
        1,
      );
    });

    test('init --suggest and nested --write-baseline', () async {
      final init = await run(['init', '--suggest', '--dry-run']);
      expect(init.stdout, contains('# 1: value1'));
      final baseline = await run(['audit', '--write-baseline', 'ci/b.json']);
      expect(baseline.exitCode, 0);
      expect(read('ci/b.json'), contains('findings'));
    });
  });
}
