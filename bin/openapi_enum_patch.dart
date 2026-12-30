import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:path/path.dart' as p;

import 'src/arg_parser.dart';

Future<void> main(List<String> arguments) async {
  final parser = buildArgParser();

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    stderr
      ..writeln(e.message)
      ..writeln()
      ..writeln(usage(parser));
    exitCode = 64; // EX_USAGE
    return;
  }

  if (args.flag('help')) {
    stdout.writeln(usage(parser));
    return;
  }
  if (args.flag('version')) {
    stdout.writeln('openapi_enum_patch $packageVersion');
    return;
  }

  final command = args.rest.isEmpty ? 'patch' : args.rest.first;
  if (!const {
    'prepare',
    'normalize',
    'patch',
    'audit',
    'reorganize',
    'init',
    'prune',
    'run',
    'list',
    'compare',
  }.contains(command)) {
    stderr
      ..writeln('Unknown command "$command".')
      ..writeln()
      ..writeln(usage(parser));
    exitCode = 64;
    return;
  }

  final format = args.flag('json') ? 'json' : args.option('format')!;
  final check = args.flag('check');
  final dryRun = check || args.flag('dry-run');
  if (dryRun && command == 'run') {
    stderr.writeln('--dry-run and --check do not support "run".');
    exitCode = 64;
    return;
  }

  final root = args.option('root')!;
  final configPath = p.join(root, args.option('config')!);

  final SwaggerParserConfig config;
  try {
    config = SwaggerParserConfig.parse(File(configPath).readAsStringSync());
  } on FileSystemException {
    stderr.writeln('Error: config not found at $configPath');
    exitCode = 1;
    return;
  } on FormatException catch (e) {
    stderr.writeln('Error: could not read $configPath — ${e.message}');
    exitCode = 1;
    return;
  }

  final schemes = args.multiOption('scheme').toSet();
  final unknownSchemes = schemes.difference({
    for (final scheme in config.schemes) scheme.name,
  });
  if (unknownSchemes.isNotEmpty ||
      (schemes.isNotEmpty && command == 'reorganize')) {
    stderr.writeln(
      unknownSchemes.isNotEmpty
          ? 'Unknown scheme: ${unknownSchemes.join(', ')}.'
          : '--scheme does not support "reorganize".',
    );
    exitCode = 64;
    return;
  }

  final patcher = EnumPatcher(
    root: root,
    config: config,
    onlySchemes: schemes.isEmpty ? null : schemes,
    emitter: args.option('serializer') == 'json_serializable'
        ? JsonSerializableEnumEmitter(
            useFlutterCompute: config.useFlutterCompute,
            unknownMember: args.option('unknown-member'),
          )
        : DartMappableEnumEmitter(
            useFlutterCompute: config.useFlutterCompute,
            unknownMember: args.option('unknown-member'),
          ),
  );
  final overridePaths = [
    args.option('overrides')!,
    ...args.multiOption('merge-overrides'),
  ];
  final nameCase = args.option('name-case') == null
      ? null
      : NameCase.values.byName(args.option('name-case')!);
  final minCoverageText = args.option('min-coverage');
  final minCoverage =
      minCoverageText == null ? null : double.tryParse(minCoverageText);
  if (minCoverageText != null &&
      !(minCoverage != null && minCoverage >= 0 && minCoverage <= 100)) {
    stderr.writeln('--min-coverage takes a number from 0 to 100.');
    exitCode = 64;
    return;
  }
  if (command == 'compare' && args.multiOption('against').isEmpty) {
    stderr.writeln('compare needs --against <older schema>.');
    exitCode = 64;
    return;
  }

  EnumOverrides readOverrides(int index) {
    final path = p.join(root, overridePaths[index]);
    try {
      // Only the main file is optional; a mistyped merge path is an error.
      return index == 0
          ? _loadOverrides(path)
          : EnumOverrides.parse(File(path).readAsStringSync());
    } on EnumOverrideFormatException catch (e) {
      throw FormatException(
        'could not read ${overridePaths[index]} — ${e.message}',
      );
    }
  }

  /// The registry and merged overrides, in the requested name case.
  Future<_Inputs> inputs({bool recase = true}) async {
    final registry = await patcher.buildRegistryParallel();
    final overrides = mergeOverrides([
      for (var i = 0; i < overridePaths.length; i++) readOverrides(i),
    ]);
    return nameCase == null || !recase
        ? (registry: registry, overrides: overrides)
        : applyNameCase(registry, overrides, nameCase);
  }

  var needsChanges = false;

  // Each command loads only the config it reads, so a typo in the overrides
  // cannot fail a `normalize` run that never looks at them.
  try {
    switch (command) {
      case 'prepare':
        needsChanges = _runPrepare(
          patcher,
          _loadPreps(p.join(root, args.option('prep')!)),
          args.option('prep')!,
          dryRun,
        );
      case 'normalize':
        needsChanges = _runNormalize(patcher, dryRun);
      case 'audit':
        _runAudit(patcher, await inputs(), args, root, format, minCoverage);
      case 'list':
        _runList(
          patcher,
          await inputs(recase: false),
          nameCase,
          args,
          root,
          format,
        );
      case 'compare':
        final breaking = _runCompare(patcher, args, root, format);
        // Not a "would change files" check, so it reports for itself.
        if (check && breaking) {
          stderr.writeln('Check failed: enum values were removed.');
          exitCode = 1;
        }
      case 'reorganize':
        needsChanges = _runReorganize(patcher, dryRun);
      case 'patch':
        needsChanges = _runPatch(
          patcher,
          await inputs(),
          args,
          format,
          dryRun,
        );
      case 'init':
        _runInit(
          patcher,
          await inputs(),
          args,
          root,
          dryRun,
        );
      case 'prune':
        needsChanges = await _runPrune(
          patcher,
          root,
          args.option('overrides')!,
          dryRun,
        );
      case 'run':
        await _runPipeline(patcher, inputs, args, root, format);
    }
    if (check && needsChanges) {
      stderr.writeln('Check failed: $command would change files.');
      exitCode = 1;
    }
  } on EnumOverrideFormatException catch (e) {
    stderr.writeln(
      'Error: could not read ${args.option('overrides')} — ${e.message}',
    );
    exitCode = 1;
  } on SchemaPrepFormatException catch (e) {
    stderr.writeln(
      'Error: could not read ${args.option('prep')} — ${e.message}',
    );
    exitCode = 1;
  } on FormatException catch (e) {
    stderr.writeln('Error: ${e.message}');
    exitCode = 1;
  } on SchemaFormatException catch (e) {
    stderr.writeln('Error: $e');
    exitCode = 1;
  } on FileSystemException catch (e) {
    stderr.writeln('Error: ${e.message} (${e.path})');
    exitCode = 1;
  } on ProcessException catch (e) {
    stderr.writeln('Error: could not run ${e.executable} — ${e.message}');
    exitCode = 1;
  }
}

typedef _Inputs = ({EnumRegistry registry, EnumOverrides overrides});

bool _runPatch(
  EnumPatcher patcher,
  _Inputs inputs,
  ArgResults args,
  String format,
  bool dryRun,
) {
  final patched = patcher.patch(
    inputs.overrides,
    dryRun: dryRun,
    registry: inputs.registry,
  );
  final result = PatchResult(
    generated: patched.generated,
    overridden: patched.overridden,
    report: _filtered(patched.report, args),
    unknownOverrideKeys: patched.unknownOverrideKeys,
    shadowedOverrideKeys: patched.shadowedOverrideKeys,
    unresolvedImports: patched.unresolvedImports,
    changes: patched.changes,
    dryRun: patched.dryRun,
  );
  _printPatch(result, args.option('overrides')!, format);
  _applyGates(args, result.report);
  if (args.flag('strict-keys') &&
      (result.unknownOverrideKeys.isNotEmpty ||
          result.shadowedOverrideKeys.isNotEmpty)) {
    exitCode = 1;
  }
  return result.hasChanges;
}

AuditReport _filtered(AuditReport report, ArgResults args) => filterReport(
      report,
      ignore: args.multiOption('ignore'),
      only: args.multiOption('only'),
    );

/// Sets the exit code for `--strict` and `--fail-on`.
void _applyGates(ArgResults args, AuditReport report) {
  final failOn = args.multiOption('fail-on');
  if ((args.flag('strict') && !report.isClean) ||
      report.findings.any((f) => failOn.contains(f.issue.name))) {
    exitCode = 1;
  }
}

void _runAudit(
  EnumPatcher patcher,
  _Inputs inputs,
  ArgResults args,
  String root,
  String format,
  double? minCoverage,
) {
  var report = _filtered(
    patcher.patchDryRunReport(inputs.overrides, registry: inputs.registry),
    args,
  );
  final writePath = args.option('write-baseline');
  if (writePath != null) {
    _writeFile(
      p.join(root, writePath),
      AuditBaseline.fromReport(report).toJsonString(),
    );
    stdout.writeln('  Wrote baseline to $writePath');
    return;
  }
  final baselinePath = args.option('baseline');
  if (baselinePath != null) {
    report = AuditBaseline.parse(
      File(p.join(root, baselinePath)).readAsStringSync(),
    ).newFindingsOf(report);
  }
  _emit(
    args,
    root,
    _renderAudit(report, args.option('overrides')!, format),
  );
  _applyGates(args, report);

  if (args.flag('strict-keys')) {
    final known = {
      ...inputs.registry.stemsBySchemaKey.keys,
    };
    final unknown = inputs.overrides.bySchemaKey.keys
        .where((key) => !known.contains(key))
        .toList();
    for (final key in unknown) {
      stderr.writeln('  WARNING: override key "$key" is never applied');
    }
    if (unknown.isNotEmpty) exitCode = 1;
  }

  if (!args.flag('stats') && minCoverage == null) return;
  final stats = patcher.stats(
    inputs.overrides,
    registry: inputs.registry,
    ignore: args.multiOption('ignore'),
    only: args.multiOption('only'),
  );
  // stderr keeps a JSON, SARIF or JUnit report on stdout parseable.
  if (args.flag('stats')) stderr.writeln('  ${stats.describe()}');
  if (minCoverage != null && stats.coverage < minCoverage) {
    stderr.writeln(
      'Coverage ${stats.coverage.toStringAsFixed(1)}% is below $minCoverage%.',
    );
    exitCode = 1;
  }
}

void _runList(
  EnumPatcher patcher,
  _Inputs inputs,
  NameCase? nameCase,
  ArgResults args,
  String root,
  String format,
) {
  final selected = patcher.onlySchemes == null
      ? null
      : const RegistryBuilder()
          .build(_currentSchemas(patcher, root))
          .stemsBySchemaKey;
  final only = args.multiOption('only');
  final enums = [
    for (final e in listEnums(
      inputs.registry,
      inputs.overrides,
      nameCase: nameCase,
    ))
      if ((selected?.containsKey(e.entry.schemaKey) ?? true) &&
          (only.isEmpty || matchesSchemaKey(e.entry.schemaKey, only)) &&
          !matchesSchemaKey(e.entry.schemaKey, args.multiOption('ignore')))
        e,
  ];
  _emit(
    args,
    root,
    format == 'json'
        ? '${const JsonEncoder.withIndent('  ').convert([
                for (final e in enums) e.toJson(),
              ])}\n'
        : [
            for (final e in enums) ...[
              '${e.entry.schemaKey}  (${e.entry.className})\n',
              for (final m in e.members)
                '  ${m.value} = ${m.name}  [${m.source.name}]\n',
            ],
          ].join(),
  );
}

/// Returns whether the change from the `--against` schemas is breaking.
bool _runCompare(
  EnumPatcher patcher,
  ArgResults args,
  String root,
  String format,
) {
  const builder = RegistryBuilder();

  final only = args.multiOption('only');
  final changes = diffEnums(
    builder.build([
      for (final path in args.multiOption('against'))
        _readSchema(p.join(root, path)),
    ]),
    builder.build(_currentSchemas(patcher, root)),
  )
      .where(
        (c) =>
            (only.isEmpty || matchesSchemaKey(c.schemaKey, only)) &&
            !matchesSchemaKey(c.schemaKey, args.multiOption('ignore')),
      )
      .toList();
  _emit(
    args,
    root,
    format == 'json'
        ? '${const JsonEncoder.withIndent('  ').convert([
                for (final c in changes) c.toJson(),
              ])}\n'
        : changes.isEmpty
            ? '  No enum changes.\n'
            : [
                for (final c in changes)
                  '  ${c.isBreaking ? 'BREAKING ' : ''}${c.describe()}\n',
              ].join(),
  );
  return changes.any((c) => c.isBreaking);
}

/// The configured schemas that exist, limited to `--scheme`.
List<Map<String, Object?>> _currentSchemas(EnumPatcher patcher, String root) =>
    [
      for (final scheme in patcher.config.schemes)
        if ((patcher.onlySchemes?.contains(scheme.name) ?? true) &&
            File(p.join(root, scheme.schemaPath)).existsSync())
          _readSchema(p.join(root, scheme.schemaPath)),
    ];

Map<String, Object?> _readSchema(String path) => const RegistryBuilder().decode(
      File(path).readAsStringSync(),
      source: path,
    );

void _writeFile(String path, String content) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(content);

/// Prints [content], or writes it to `--output`.
void _emit(ArgResults args, String root, String content) {
  final output = args.option('output');
  if (output == null) {
    stdout.write(content);
  } else {
    _writeFile(p.join(root, output), content);
  }
}

/// Returns whether any model moved (or, in a dry run, would move).
bool _runReorganize(EnumPatcher patcher, bool dryRun) {
  final result = patcher.reorganizeModels(dryRun: dryRun);
  if (!dryRun || !result.changed) {
    stdout.writeln('  ${result.describe()}');
    return result.changed;
  }
  for (final move in result.plannedMoves.entries) {
    stdout.writeln('  Would move ${move.key} -> ${move.value}');
  }
  return true;
}

/// Writes a new overrides file, or prints the entries an existing one lacks:
/// an existing file is hand-written, so it is never edited.
void _runInit(
  EnumPatcher patcher,
  _Inputs inputs,
  ArgResults args,
  String root,
  bool dryRun,
) {
  final overridesPath = args.option('overrides')!;
  final file = File(p.join(root, overridesPath));
  final exists = file.existsSync();
  final scaffold = scaffoldOverrides(
    _filtered(
      patcher.patchDryRunReport(inputs.overrides, registry: inputs.registry),
      args,
    ),
    header: !exists,
    suggestions: args.flag('suggest')
        ? suggestNames(inputs.registry, inputs.overrides)
        : const {},
  );
  if (scaffold.isEmpty) {
    stdout.writeln('  Every generated integer enum is named; nothing to add.');
  } else if (exists || dryRun) {
    if (exists) {
      stderr.writeln('$overridesPath exists; merge these entries under enums:');
    }
    stdout.write(scaffold);
  } else {
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(scaffold);
    stdout.writeln('  Wrote $overridesPath; uncomment and name each value.');
  }
}

Future<bool> _runPrune(
  EnumPatcher patcher,
  String root,
  String overridesPath,
  bool dryRun,
) async {
  final file = File(p.join(root, overridesPath));
  if (!file.existsSync()) {
    stdout.writeln('  No $overridesPath; nothing to prune.');
    return false;
  }
  final source = file.readAsStringSync();
  final result = pruneStaleNames(
    source,
    patcher.patchDryRunReport(
      EnumOverrides.parse(source),
      registry: await patcher.buildRegistryParallel(),
    ),
  );
  for (final entry in result.skipped.entries) {
    stderr.writeln(
      '  WARNING: remove by hand from "${entry.key}": ${entry.value}',
    );
  }
  for (final entry in result.removed.entries) {
    stdout.writeln(
      '  ${dryRun ? 'Would remove' : 'Removed'} from ${entry.key}: '
      '${entry.value}',
    );
  }
  if (!result.changed) stdout.writeln('  No stale names to remove.');
  if (result.changed && !dryRun) file.writeAsStringSync(result.content);
  return result.changed;
}

/// Runs every stage in order, stopping at the first external tool that fails.
Future<void> _runPipeline(
  EnumPatcher patcher,
  Future<_Inputs> Function() inputs,
  ArgResults args,
  String root,
  String format,
) async {
  final prep = args.option('prep')!;
  _runPrepare(patcher, _loadPreps(p.join(root, prep)), prep, false);
  _runNormalize(patcher, false);

  final generator = args.option('generator')?.trim().split(RegExp(r'\s+')) ??
      ['dart', 'run', 'swagger_parser', '-f', args.option('config')!];
  if (!await _exec(generator, root)) return;

  _runPatch(patcher, await inputs(), args, format, false);
  if (args.flag('reorganize')) _runReorganize(patcher, false);
  if (args.flag('build')) {
    await _exec([
      'dart',
      'run',
      'build_runner',
      'build',
      '--delete-conflicting-outputs',
    ], root);
  }
}

Future<bool> _exec(List<String> command, String root) async {
  await stdout.flush();
  final process = await Process.start(
    command.first,
    command.sublist(1),
    workingDirectory: root,
    mode: ProcessStartMode.inheritStdio,
    runInShell: Platform.isWindows,
  );
  final code = await process.exitCode;
  if (code == 0) return true;
  stderr.writeln('Error: "${command.join(' ')}" exited with $code.');
  exitCode = code;
  return false;
}

SchemaPreps _loadPreps(String path) {
  final file = File(path);
  if (!file.existsSync()) return const SchemaPreps.empty();
  return SchemaPreps.parse(file.readAsStringSync());
}

/// Returns whether any schema changed (or, in a dry run, would change).
bool _runPrepare(
  EnumPatcher patcher,
  SchemaPreps preps,
  String prepPath,
  bool dryRun,
) {
  if (preps.isEmpty) {
    stdout.writeln('  No passes configured in $prepPath; nothing to prepare.');
    return false;
  }

  final results = patcher.prepareSchemas(preps, dryRun: dryRun);
  if (results.isEmpty) {
    stdout.writeln('  No configured scheme matched a schema; nothing to do.');
    return false;
  }
  final verb = dryRun ? 'would ' : '';
  for (final entry in results.entries) {
    final result = entry.value;
    stdout.writeln(
      '  ${entry.key}: '
      '${result.changed ? '$verb${result.describe()}' : 'already prepared'}',
    );
    if (result.unnamedSchemas.isNotEmpty) {
      stderr.writeln(
        '  WARNING: ${result.unnamedSchemas.length} component(s) in scope are '
        'still named after their shape and will generate unreadable classes; '
        'add them to rename_schemas: '
        '${result.unnamedSchemas.take(3).join(', ')}'
        '${result.unnamedSchemas.length > 3 ? ', …' : ''}',
      );
    }
  }
  return results.values.any((result) => result.changed);
}

EnumOverrides _loadOverrides(String path) {
  final file = File(path);
  if (!file.existsSync()) return const EnumOverrides.empty();
  return EnumOverrides.parse(file.readAsStringSync());
}

/// Returns whether any schema changed (or, in a dry run, would change).
bool _runNormalize(EnumPatcher patcher, bool dryRun) {
  final results = patcher.normalizeSchemas(dryRun: dryRun);
  if (results.isEmpty) {
    stdout.writeln('  Schemas already normalized.');
    return false;
  }
  for (final result in results) {
    stdout.writeln(
      '  ${dryRun ? 'Would normalize' : 'Normalized'} ${result.describe()}',
    );
  }
  return true;
}

void _printPatch(PatchResult result, String overridesPath, String format) {
  if (format == 'json') {
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(result.toJson()));
    return;
  }
  for (final key in result.unknownOverrideKeys) {
    stderr.writeln('  WARNING: override key "$key" is not in any schema');
  }
  for (final entry in result.shadowedOverrideKeys.entries) {
    stderr.writeln(
      '  WARNING: override key "${entry.key}" is ignored: its schema generates '
      'the same file as "${entry.value}", which overwrites it',
    );
  }
  for (final stem in result.unresolvedImports) {
    stderr.writeln(
      '  WARNING: import "$stem" is missing and is not an enum in any schema',
    );
  }
  if (const {'sarif', 'github', 'gitlab', 'junit'}.contains(format)) {
    _printAudit(result.report, overridesPath, format);
    return;
  }
  final markdown = format == 'markdown';
  final verb = result.dryRun ? 'Would generate' : 'Generated';
  final overrideVerb = result.dryRun ? 'Would override' : 'Overridden';
  if (markdown) {
    stdout
      ..writeln('## Enum patch${result.dryRun ? ' (dry run)' : ''}')
      ..writeln();
    for (final stem in result.generated) {
      stdout.writeln('- $verb `$stem.dart`');
    }
    for (final entry in result.overridden.entries) {
      stdout.writeln('- $overrideVerb `${entry.key}.dart` (${entry.value})');
    }
    if (result.didNothing) stdout.writeln('Nothing to do.');
    stdout.writeln();
  } else {
    for (final stem in result.generated) {
      stdout.writeln('  $verb (missing): $stem.dart');
    }
    for (final entry in result.overridden.entries) {
      stdout.writeln('  $overrideVerb (${entry.value}): ${entry.key}.dart');
    }
  }
  if (result.dryRun) {
    for (final change in result.changes) {
      stdout.write(markdown ? '```diff\n${change.diff()}```\n' : change.diff());
    }
  }
  if (!markdown && result.didNothing) stdout.writeln('  Nothing to do.');
  _printAudit(result.report, overridesPath, format);
}

void _printAudit(AuditReport report, String overridesPath, String format) =>
    stdout.write(_renderAudit(report, overridesPath, format));

String _renderAudit(
  AuditReport report,
  String overridesPath,
  String format,
) =>
    switch (format) {
      'json' =>
        '${const JsonEncoder.withIndent('  ').convert(report.toJson())}\n',
      'sarif' =>
        SarifFormatter(overridesPath: _uriPath(overridesPath)).format(report),
      'github' => GithubFormatter(overridesPath: overridesPath).format(report),
      'gitlab' =>
        GitlabFormatter(overridesPath: _uriPath(overridesPath)).format(report),
      'junit' => const JunitAuditFormatter().format(report),
      'markdown' =>
        MarkdownAuditFormatter(overridesPath: overridesPath).format(report),
      _ => AuditFormatter(overridesPath: overridesPath).format(report),
    };

/// CI viewers expect `/`, whatever the host uses.
String _uriPath(String path) => p.split(path).join('/');
