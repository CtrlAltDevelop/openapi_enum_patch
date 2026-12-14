import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> arguments) async {
  final parser = _buildArgParser();

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    stderr
      ..writeln(e.message)
      ..writeln()
      ..writeln(_usage(parser));
    exitCode = 64; // EX_USAGE
    return;
  }

  if (args.flag('help')) {
    stdout.writeln(_usage(parser));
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
  }.contains(command)) {
    stderr
      ..writeln('Unknown command "$command".')
      ..writeln()
      ..writeln(_usage(parser));
    exitCode = 64;
    return;
  }

  final format = args.flag('json') ? 'json' : args.option('format')!;
  final check = args.flag('check');
  final dryRun = check || args.flag('dry-run');
  if (dryRun && command == 'reorganize') {
    stderr.writeln('--dry-run and --check do not support "reorganize".');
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

  final patcher = EnumPatcher(
    root: root,
    config: config,
    emitter: DartMappableEnumEmitter(
      useFlutterCompute: config.useFlutterCompute,
      unknownMember: args.option('unknown-member'),
    ),
  );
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
        var report = patcher.patchDryRunReport(
          _loadOverrides(p.join(root, args.option('overrides')!)),
          registry: await patcher.buildRegistryParallel(),
        );
        final writePath = args.option('write-baseline');
        if (writePath != null) {
          File(
            p.join(root, writePath),
          ).writeAsStringSync(AuditBaseline.fromReport(report).toJsonString());
          stdout.writeln('  Wrote baseline to $writePath');
          return;
        }
        final baselinePath = args.option('baseline');
        if (baselinePath != null) {
          report = AuditBaseline.parse(
            File(p.join(root, baselinePath)).readAsStringSync(),
          ).newFindingsOf(report);
        }
        _printAudit(report, args.option('overrides')!, format);
        if (args.flag('strict') && !report.isClean) exitCode = 1;
      case 'reorganize':
        final result = patcher.reorganizeModels();
        stdout.writeln('  ${result.describe()}');
      case 'patch':
        final result = patcher.patch(
          _loadOverrides(p.join(root, args.option('overrides')!)),
          dryRun: dryRun,
          registry: await patcher.buildRegistryParallel(),
        );
        _printPatch(result, args.option('overrides')!, format);
        needsChanges = result.hasChanges;
        if (args.flag('strict') && !result.report.isClean) exitCode = 1;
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
  }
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
  if (format == 'sarif') {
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
  if (result.dryRun) {
    for (final change in result.changes) {
      stdout.write(markdown ? '```diff\n${change.diff()}```\n' : change.diff());
    }
  }
  if (!markdown && result.didNothing) stdout.writeln('  Nothing to do.');
  _printAudit(result.report, overridesPath, format);
}

void _printAudit(AuditReport report, String overridesPath, String format) {
  switch (format) {
    case 'json':
      stdout.writeln(
        const JsonEncoder.withIndent('  ').convert(report.toJson()),
      );
    case 'sarif':
      stdout.write(SarifFormatter(overridesPath: overridesPath).format(report));
    case 'markdown':
      stdout.write(
        MarkdownAuditFormatter(overridesPath: overridesPath).format(report),
      );
    default:
      stdout.write(AuditFormatter(overridesPath: overridesPath).format(report));
  }
}

ArgParser _buildArgParser() => ArgParser()
  ..addOption(
    'root',
    abbr: 'r',
    defaultsTo: '.',
    help: 'Project root that config paths are relative to.',
    valueHelp: 'path',
  )
  ..addOption(
    'config',
    abbr: 'c',
    defaultsTo: 'swagger_parser.yaml',
    help: 'Path to swagger_parser.yaml, relative to --root.',
    valueHelp: 'path',
  )
  ..addOption(
    'overrides',
    abbr: 'o',
    defaultsTo: 'enum_overrides.yaml',
    help: 'Path to enum_overrides.yaml, relative to --root.',
    valueHelp: 'path',
  )
  ..addOption(
    'prep',
    abbr: 'p',
    defaultsTo: 'schema_prep.yaml',
    help: 'Path to schema_prep.yaml, relative to --root.',
    valueHelp: 'path',
  )
  ..addFlag(
    'strict',
    negatable: false,
    help:
        'For patch and audit: exit non-zero when the audit finds any enum '
        'needing attention.',
  )
  ..addFlag('json', negatable: false, help: 'Same as --format json.')
  ..addOption(
    'format',
    abbr: 'f',
    allowed: ['text', 'json', 'markdown', 'sarif'],
    defaultsTo: 'text',
    help: 'For patch and audit: how to print the report.',
  )
  ..addFlag(
    'dry-run',
    negatable: false,
    help:
        'For prepare, normalize and patch: write nothing; report what would '
        'change (patch also prints a diff of each enum file).',
  )
  ..addFlag(
    'check',
    negatable: false,
    help:
        'For prepare, normalize and patch: like --dry-run, and exit non-zero '
        'when anything would change. For CI.',
  )
  ..addOption(
    'write-baseline',
    help: 'For audit: save the current findings to this file and exit.',
    valueHelp: 'path',
  )
  ..addOption(
    'baseline',
    help:
        'For audit: ignore the findings saved in this file, so only new ones '
        'are reported and fail --strict.',
    valueHelp: 'path',
  )
  ..addOption(
    'unknown-member',
    help:
        'For patch: add a member of this name to each generated enum and '
        'decode unrecognised values to it (@MappableEnum defaultValue).',
    valueHelp: 'name',
  )
  ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this usage.')
  ..addFlag('version', negatable: false, help: 'Print the version.');

String _usage(ArgParser parser) => '''
Prepare an OpenAPI export for generation, then name, complete and audit the
integer enums swagger_parser makes of it.

Usage: dart run openapi_enum_patch <command> [options]

Commands:
  prepare     Apply the schema_prep.yaml passes to each schema: name
              hash-named components, hoist repeated inline enums, keep one
              request media type, and replace response envelopes with their
              payload. Run FIRST, before normalize.
  normalize   Rewrite {version} path templates and qualify bare schema names.
              Run BEFORE swagger_parser.
  patch       Generate skipped enum files, apply overrides, print the audit.
              Run AFTER swagger_parser. (default)
  audit       Print the audit only, changing nothing. With --strict it is a
              CI gate. Run any time.
  reorganize  Group flat models into per-namespace folders and strip the
              redundant prefix from their type names. Run AFTER patch and
              BEFORE build_runner.

Schemas may be JSON or YAML; the format is taken from the file extension
(.json, .yaml, .yml) and sniffed from the content for anything else.

${parser.usage}''';
