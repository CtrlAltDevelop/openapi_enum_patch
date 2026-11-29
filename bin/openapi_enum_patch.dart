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

  final patcher = EnumPatcher(root: root, config: config);

  // Each command loads only the config it reads, so a typo in the overrides
  // cannot fail a `normalize` run that never looks at them.
  try {
    switch (command) {
      case 'prepare':
        _runPrepare(
          patcher,
          _loadPreps(p.join(root, args.option('prep')!)),
          args.option('prep')!,
        );
      case 'normalize':
        _runNormalize(patcher);
      case 'audit':
        final report = patcher.patchDryRunReport(
          _loadOverrides(p.join(root, args.option('overrides')!)),
        );
        if (args.flag('json')) {
          stdout.writeln(
            const JsonEncoder.withIndent('  ').convert(report.toJson()),
          );
        } else {
          _printAudit(report, args.option('overrides')!);
        }
        if (args.flag('strict') && !report.isClean) exitCode = 1;
      case 'reorganize':
        final result = patcher.reorganizeModels();
        stdout.writeln('  ${result.describe()}');
      case 'patch':
        final result = patcher.patch(
          _loadOverrides(p.join(root, args.option('overrides')!)),
        );
        _printPatch(result);
        _printAudit(result.report, args.option('overrides')!);
        if (args.flag('strict') && !result.report.isClean) exitCode = 1;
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

void _runPrepare(EnumPatcher patcher, SchemaPreps preps, String prepPath) {
  if (preps.isEmpty) {
    stdout.writeln('  No passes configured in $prepPath; nothing to prepare.');
    return;
  }

  final results = patcher.prepareSchemas(preps);
  if (results.isEmpty) {
    stdout.writeln('  No configured scheme matched a schema; nothing to do.');
    return;
  }
  for (final entry in results.entries) {
    final result = entry.value;
    stdout.writeln(
      '  ${entry.key}: '
      '${result.changed ? result.describe() : 'already prepared'}',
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
}

EnumOverrides _loadOverrides(String path) {
  final file = File(path);
  if (!file.existsSync()) return const EnumOverrides.empty();
  return EnumOverrides.parse(file.readAsStringSync());
}

void _runNormalize(EnumPatcher patcher) {
  final results = patcher.normalizeSchemas();
  if (results.isEmpty) {
    stdout.writeln('  Schemas already normalized.');
    return;
  }
  for (final result in results) {
    stdout.writeln('  Normalized ${result.describe()}');
  }
}

void _printPatch(PatchResult result) {
  for (final stem in result.generated) {
    stdout.writeln('  Generated (missing): $stem.dart');
  }
  for (final entry in result.overridden.entries) {
    stdout.writeln('  Overridden (${entry.value}): ${entry.key}.dart');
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
  if (result.didNothing) stdout.writeln('  Nothing to do.');
}

void _printAudit(AuditReport report, String overridesPath) {
  stdout.write(AuditFormatter(overridesPath: overridesPath).format(report));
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
  ..addFlag(
    'json',
    negatable: false,
    help: 'For audit: print the report as JSON instead of text.',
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
