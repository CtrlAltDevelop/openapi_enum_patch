import 'package:args/args.dart';
import 'package:openapi_enum_patch/openapi_enum_patch.dart';

/// The command line's options.
ArgParser buildArgParser() => ArgParser()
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
    help: 'For patch and audit: exit non-zero when the audit finds any enum '
        'needing attention.',
  )
  ..addFlag('json', negatable: false, help: 'Same as --format json.')
  ..addOption(
    'format',
    abbr: 'f',
    allowed: [
      'text',
      'json',
      'markdown',
      'sarif',
      'github',
      'gitlab',
      'junit',
    ],
    defaultsTo: 'text',
    help: 'For patch and audit: how to print the report.',
  )
  ..addFlag(
    'dry-run',
    negatable: false,
    help: 'For prepare, normalize, patch, reorganize, init and prune: write '
        'nothing; report what would change.',
  )
  ..addFlag(
    'check',
    negatable: false,
    help:
        'For prepare, normalize, patch, reorganize and prune: like --dry-run, '
        'and exit non-zero when anything would change. For CI.',
  )
  ..addOption(
    'write-baseline',
    help: 'For audit: save the current findings to this file and exit.',
    valueHelp: 'path',
  )
  ..addOption(
    'baseline',
    help: 'For audit: ignore the findings saved in this file, so only new ones '
        'are reported and fail --strict.',
    valueHelp: 'path',
  )
  ..addOption(
    'unknown-member',
    help: 'For patch: add a member of this name to each generated enum and '
        'decode unrecognised values to it (@MappableEnum defaultValue).',
    valueHelp: 'name',
  )
  ..addMultiOption(
    'scheme',
    abbr: 's',
    help: 'Only work on this swagger_parser scheme (repeatable). Not for '
        'reorganize.',
    valueHelp: 'name',
  )
  ..addOption(
    'generator',
    help: 'For run: the generation command, split on spaces. Defaults to '
        '"dart run swagger_parser -f <config>".',
    valueHelp: 'command',
  )
  ..addFlag(
    'reorganize',
    defaultsTo: true,
    help: 'For run: reorganize the models after patching.',
  )
  ..addFlag(
    'build',
    defaultsTo: true,
    help: 'For run: run build_runner at the end.',
  )
  ..addMultiOption(
    'ignore',
    help: 'Leave these enums out of the report; "*" matches anything '
        '(repeatable).',
    valueHelp: 'schema key',
  )
  ..addMultiOption(
    'only',
    help: 'Report only these enums; "*" matches anything (repeatable).',
    valueHelp: 'schema key',
  )
  ..addMultiOption(
    'fail-on',
    allowed: [for (final issue in AuditIssue.values) issue.name],
    help: 'For patch and audit: exit non-zero on this kind of finding '
        '(repeatable).',
  )
  ..addFlag(
    'strict-keys',
    negatable: false,
    help: 'For patch and audit: exit non-zero when an override key is never '
        'applied.',
  )
  ..addFlag(
    'stats',
    negatable: false,
    help: 'For audit: print name coverage to stderr.',
  )
  ..addOption(
    'min-coverage',
    help: 'For audit: exit non-zero when fewer than this percentage of integer '
        'enum values have names.',
    valueHelp: 'percent',
  )
  ..addOption(
    'output',
    help: 'For audit, list and compare: write the report to this file.',
    valueHelp: 'path',
  )
  ..addMultiOption(
    'merge-overrides',
    help: 'Another overrides file, winning over --overrides (repeatable).',
    valueHelp: 'path',
  )
  ..addOption(
    'name-case',
    allowed: [for (final value in NameCase.values) value.name],
    help: 'For patch, audit, list and init: re-case member names.',
  )
  ..addFlag(
    'suggest',
    negatable: false,
    help: 'For init: pre-fill the commented names with guesses.',
  )
  ..addMultiOption(
    'against',
    help: 'For compare: the older schema file(s) (repeatable).',
    valueHelp: 'path',
  )
  ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this usage.')
  ..addFlag('version', negatable: false, help: 'Print the version.');

String usage(ArgParser parser) => '''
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
  name        Write the enum names (overrides and export) into the schemas
              as x-enum-varnames. Run AFTER normalize, BEFORE swagger_parser.
  patch       Add per-value docs, @Deprecated and unknown members to the
              generated enums, print the audit. Run AFTER swagger_parser.
              (default)
  audit       Print the audit only, changing nothing. With --strict it is a
              CI gate. Run any time.
  reorganize  Group flat models into per-namespace folders and strip the
              redundant prefix from their type names. Run AFTER patch and
              BEFORE build_runner.
  init        Scaffold enum_overrides.yaml entries for the unnamed enums.
  prune       Remove names for values the schema no longer declares.
  run         prepare, normalize, name, generate, patch, reorganize,
              build_runner.
  list        Show every enum, its members and where each name comes from.
  compare     Show enum values added or removed since the --against schema.
              With --check, fail when anything was removed.

Schemas may be JSON or YAML; the format is taken from the file extension
(.json, .yaml, .yml) and sniffed from the content for anything else.

${parser.usage}''';
