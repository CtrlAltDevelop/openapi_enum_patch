# Changelog

## 2.0.0 - 2026-12-30

**Breaking:** works with `swagger_parser` 2.x only. See
[MIGRATION.md](MIGRATION.md).

- New `name` command (`EnumPatcher.nameSchemas`): enum names go into the schema
  as `x-enum-varnames` before generation. `run` includes it.
- `patch` no longer rewrites enum files; it adds per-value docs, `@Deprecated`
  and `unknown` members to the generated ones (`annotateEnum`).
- Reads the 2.x config (`inputs`, `generation`), with paths relative to the
  config file.
- Predicts 2.x names (`field0`, `AIStatus`, `inProgress`, `values2`).
- `reorganize` handles the per-client `models/` folders, `.g.dart` and
  `.freezed.dart` parts and primary constructors.
- `freezed` and `plain` serializers are supported too.
- Removed the enum emitters, `--serializer` and the synthesis of skipped enums.

## 1.7.0 - 2026-12-30

Added:

- `list` command and `listEnums`: every enum, its members and where each name
  comes from.
- `compare --against` command and `diffEnums`: values added or removed between
  schema versions; `--check` fails on removals.
- `--ignore` / `--only` (`filterReport`, `matchesSchemaKey`).
- `--fail-on <issue>` and `--strict-keys` CI gates.
- `audit --stats` / `--min-coverage` (`AuditStats`, `EnumPatcher.stats`).
- `--format junit` (`JunitAuditFormatter`) and `--format gitlab`
  (`GitlabFormatter`).
- `--output <path>` for `audit`, `list` and `compare`.
- `--merge-overrides` (`mergeOverrides`).
- `--name-case camel|snake` (`NameCase`, `applyNameCase`).
- `init --suggest` (`suggestNames`; `scaffoldOverrides(suggestions:)`).
- A top-level `schema_path` in `swagger_parser.yaml` is read; before, such a
  config silently did nothing. Its component names are not prefixed
  (`SchemeConfig.namespaced`). Check the `--dry-run` output after upgrading.

Fixed:

- A `null` or repeated value in `enum` shifted the names, descriptions and
  deprecations onto the wrong members.
- `x-ms-enum` values written as text now match integer values.
- An empty override name (`0:`) generated a member called `null$`.
- A value repeated under `extra` generated two members.
- A carriage return in a description produced a file that does not compile.
- `normalize` left the `version` parameter behind when declared on the path
  itself or through a `$ref`.
- `normalize` / `prepare` wrote YAML that changed or corrupted strings holding
  carriage returns or control characters.
- `patch` reported every enum as changed (failing `--check`) on a CRLF checkout.
- `|` or a line break in a value broke the Markdown report table.
- `--write-baseline` failed when the folder did not exist, and `--generator`
  with repeated spaces passed empty arguments.

Faster:

- `patch` no longer rewrites enum files whose content is unchanged.
- Dry-run diffs only compare the lines between the shared start and end.
- `reorganize` looks up each identifier once instead of once per suffix.

## 1.6.1

No change to the package's API or behaviour.

- Search engines: canonical URL, clearer title, description and introduction on the published web page.
- CI: updated the GitHub Actions versions used by the workflows.

## 1.6.0

- The minimum Dart SDK is now 3.4 (was 3.12).
- **`init`** scaffolds override entries for unnamed enums; **`prune`** removes
  stale names, keeping comments.
- **`run`** chains the whole pipeline (`--generator`, `--no-reorganize`,
  `--no-build`).
- **`--scheme`** (`-s`) limits prepare, normalize, patch and audit.
- **`--dry-run` / `--check`** now work with `reorganize`.
- **`hoist_parameters_and_items: true`** hoists inline enums from parameters and
  array items.
- **`--serializer json_serializable`** (`JsonSerializableEnumEmitter`).
- **`x-enum-deprecated`** emits `@Deprecated` members.
- **`--format github`** prints GitHub Actions annotations.
- Fixed: `reorganize` rewrites imports for any `output_directory`, not only
  `generated/api_clients`.
- Fixed: `reorganize` no longer renames identifiers that merely start with a
  model name (`CrmUserService`). Behaviour change: only the type itself and
  generator-derived names (`Mapper`, `CopyWith`, `FromJson`, …) are renamed.
- Fixed: `patch` applies export-declared names to integer enum files that
  already exist. Behaviour change: such files are now rewritten, and `--check`
  reports them.
- Fixed: `normalize` and `prepare` rewrite `discriminator.mapping`.
- Fixed: renaming onto an existing, different component is now an error instead
  of silently discarding one.
- Dry-run diffs use about an eighth of the table memory.

## 1.5.0

- **`--dry-run`** for `prepare`, `normalize` and `patch`: writes nothing and
  reports what would change; `patch` also prints a diff of each enum file.
- **`--check`** is `--dry-run` plus a non-zero exit when anything would change,
  for CI.
- **`--format text|json|markdown`** (`-f`) for `patch` and `audit`. `--json`
  still works and means `--format json`. `patch` JSON carries the changed files
  and the audit.
- **Duplicate enum detection**: the audit lists enums that declare identical
  values under different names. Informational; it does not affect `--strict`.
  JSON gains a `duplicateEnums` key only when there are any.
- **`--unknown-member <name>`** adds an `unknown` member to each emitted enum
  and sets `@MappableEnum(defaultValue: #unknown)`, so unrecognised values
  decode instead of throwing. Off by default.
- **Parallel schema loading**: `audit` and `patch` read and decode each schema
  in its own isolate (`EnumPatcher.buildRegistryParallel`).
- **`x-enum-descriptions`** (and `x-enumDescriptions`): per-value descriptions
  are emitted as `///` doc comments above each generated enum member.
- **`--format sarif`** for `audit` and `patch` prints the findings as a SARIF
  2.1.0 log for GitHub code scanning and other CI tools.
- **Baseline for `audit`**: `--write-baseline <file>` saves today's findings and
  `--baseline <file>` reports (and `--strict` fails on) only findings not in it,
  so a project can adopt the gate before it has named every enum.
- **Per-enum `unknown:`** in `enum_overrides.yaml` sets the unknown member for
  one enum, and enables it there without `--unknown-member`.

## 1.4.1

- Licensed under BSD-3-Clause. Requires a newer Dart SDK; dependencies upgraded. No change to the public API.

## 1.4.0

- **`audit --json`** prints the report as JSON (`clean`, `schemaNamed` and a
  `findings` list) instead of the text block, for CI annotations and
  dashboards. `--strict` still sets the exit code. The same data is available
  as `AuditReport.toJson()`.
- **Live playground** at https://ctrlaltdevelop.github.io/openapi_enum_patch/:
  paste a schema and an `enum_overrides.yaml` and see the audit and the
  generated enums, running the package's own code in the browser. Source in
  `example/web`, published by a new Pages workflow on every merge to `main`.
- **Faster on large enums.** The audit and `patch` no longer scan a list for
  every value they check — a 30,000-value enum with 3,000 extra values audits
  about 5× faster — and `patch` stats each imported model file once instead of
  once per import. No change to output.

## 1.3.1

- **Fixes to generated enum member names.**
  - A value named `values`, `index`, `hashCode`, `runtimeType`, `toString`,
    `noSuchMethod` or `toJson` now gets a `$` suffix; it used to generate a file
    that did not compile.
  - Non-ASCII letters are spelled out (`Étoile` → `u00c9toile`) instead of all
    collapsing to `_`, so distinct values no longer collide.
  - Only real Dart reserved words are suffixed. Contextual keywords such as
    `type`, `get` and `required` are legal member names and now generate as
    written (previously `type$`, …), so regenerating renames those members.
- An unquoted number in `enum_overrides.yaml` now matches a string enum that
  declares it as text (`"1"`).
- An override for a schema that generates to the same file as a later schema is
  reported as ignored, rather than as "not in any schema".
- No change to the published code. CI moved to the shared reusable workflow in
  CtrlAltDevelop/ci-workflows: formatting, `analyze --fatal-infos`, the tests,
  the example, a changelog entry per version, and a pana score with no points
  lost — the same gate across every package here.
- Dependency bounds are explicit ranges rather than carets — a floor that
  resolves on the supported SDK, the next major as the ceiling — so a consumer
  already on an older version in the same major is not forced to move.
- The README carries the pub, pub points, CI and licence badges the other
  packages here carry.

## 1.3.0

- **Enum member names are now read from the export itself.** OpenAPI has nowhere
  to put them, but most exporters write them into a vendor extension anyway, and
  `patch` now reads all three spellings: `x-enum-varnames`
  (openapi-generator, drf-spectacular), `x-enumNames` / `x-enum-names` (NSwag
  and the .NET exporters) and `x-ms-enum` (AutoRest, Azure). An export that
  carries them needs no `enum_overrides.yaml` entry at all, and the audit stops
  asking for one.
  - The list forms are zipped against `enum`, so a truncated or partly blank
    list names the values it reaches and the audit asks for the rest.
    `x-ms-enum` pairs each name with its value, so its order does not matter.
  - An override outranks the export **value by value**, so a project can rename
    only the members it disagrees with.
  - The audit reports how many enums took their names this way, and
    `AuditReport.schemaNamed` exposes the count. New `EnumEntry.schemaNames` and
    `EnumEntry.isSchemaNamed`.
- New **`DUPLICATE NAMES`** audit issue (a new `AuditIssue` value, so an
  exhaustive `switch` over it in your own code needs one more case): two values resolving to one Dart member
  name previously emitted an enum that did not compile, with no warning. They
  are now emitted as `name$1` / `name$2` and reported, with the shared
  identifier named in the report. Checked for string enums too, where a schema
  declaring both `Draft` and `draft` folds them onto one member without any
  override involved.
- **Fixed:** a string enum value containing `$` emitted `'USD$'`, which Dart
  reads as the start of an interpolation and refuses to compile. `$` is now
  escaped along with newlines, carriage returns and tabs.
- **Fixed:** an override or schema-declared name that was not already a legal
  Dart identifier emitted a file the analyser rejected. Characters Dart does not
  allow now become `_` (`in progress` → `in_progress`) and a leading digit gets a
  `$` in front of it (`2fa` → `$2fa`), alongside the existing reserved-word
  suffix.
- A command now loads only the config it actually reads, so a malformed
  `enum_overrides.yaml` no longer fails a `normalize` or `reorganize` run that
  never looks at it — and its parse error is reported with the same wording from
  every command.
- The version `--version` prints moved to `packageVersion` in the library, with
  a test holding it to `pubspec.yaml`, so a release cannot ship the previous
  number.
- The audit's closing line now says "fully named" rather than "fully
  overridden", since the names no longer have to come from an override.
- Internals: the four copies of read-schema-decode-rewrite in `EnumPatcher`
  collapsed onto one helper, and `ResolvedMembers` is now the single place that
  decides what a member is called — the auditor asks it rather than
  reimplementing the rules.

## 1.2.1

- Shorten the pubspec description to the 60–180 characters pub.dev scores, so
  the package no longer loses its "valid pubspec.yaml" points.

## 1.2.0

- New **`prepare`** command: rewrites an export into a shape a generator can
  make usable code out of, before `normalize` runs. Four opt-in passes, each
  idempotent, driven by a new `schema_prep.yaml`:
  - **`rename_schemas`** — exporters that inline their nested models name the
    resulting component after a hash of its shape
    (`e36568fca95941d68bfb36b27ea0de7e`), which generates a class nobody can
    read or import on purpose. Only the project knows what each one means, so
    the names come from config; every `$ref` is rewritten with them, and two
    entries may share a target so an exporter's duplicate shapes collapse onto
    one component.
  - **`hoist_enums`** — the same enum written inline on several properties
    generates one anonymous `Enum0`, `Enum1`, … per occurrence. Each occurrence
    whose values match becomes a `$ref` to a single named component.
  - **`json_only_requests`** — one request body declared under JSON,
    form-encoded and multipart makes the generator pick multipart, turning a
    plain POST into a per-field part list with no request model. The exact
    duplicates of the JSON schema are dropped; a media type declaring its own
    schema is left alone.
  - **`strip_response_envelopes`** — where the transport already strips a
    `{code, message, data, is_success}` wrapper, the response is pointed at its
    payload `$ref` so the client deserialises what actually reaches it. A
    schema qualifies only when every property it declares is a known envelope
    field, so a real model is never mistaken for a wrapper.
- Passes can be limited with `tags:`; the component passes then only touch the
  components those operations reach, so a schema shared with an unimplemented
  route is never rewritten on its behalf.
- `prepare` reports the hash-named components still in scope that it was given
  no name for, so the next run can name them instead of shipping the hash.
- New `--prep` / `-p` option (defaults to `schema_prep.yaml`; a missing file is
  not an error). New `SchemaPreparer`, `PreparationResult`, `SchemaPrep`,
  `SchemaPreps` and `EnumPatcher.prepareSchemas`, all exported.
- `audit --strict` now exits non-zero when the audit is not clean, as its help
  text always said. Previously `--strict` was honoured by `patch` only, so the
  read-only CI gate silently passed.
- README rewritten around the pipeline: the seven stages in order and what each
  one touches, the `scripts/generate_api.sh` runner to copy, what a run prints
  (first run and second), where the three config files live and which command
  reads which, and how to gate CI on `audit --strict` plus a clean tree.

## 1.1.0

- Schemas may now be **YAML as well as JSON**. Every command reads both, and a
  project can mix the two — the format comes from the file extension
  (`.yaml`/`.yml`/`.json`), falling back to sniffing the content for anything
  else.
- `normalize` writes each schema back in the format it read it in, so a YAML
  schema stays YAML. Multi-line strings are re-emitted as `|-` blocks and
  sequences keep the indentation OpenAPI exporters use, so the rewrite stays a
  small diff. Comments are not preserved.
- New `SchemaCodec`, `SchemaFormat` and `YamlEncoder`, all exported.
  `RegistryBuilder.decode` takes an optional `format`, and there is a
  `buildFromYaml` beside `buildFromJson`.
- `SchemaFormatException` moved from `registry_builder.dart` to
  `schema/schema_codec.dart`. No change if you import the package's single
  public library.
- Fixed `--version` reporting `0.2.0`.

## 1.0.0

First stable release. The API has settled across the `normalize`, `patch`,
`audit` and `reorganize` commands, so the package now commits to semantic
versioning — no breaking changes without a 2.0.0.

- **Breaking:** the SDK constraint is now `^3.13.0`. Verified against Dart
  3.13.0 and Flutter 3.47.0.
- Reformatted the whole package with the Dart 3.7+ formatter ("tall style").
  Formatting only — no behaviour changes.
- Bumped `args`, `meta`, `path`, `yaml`, `lints` and `test` to current.

## 0.2.0

- Added the `reorganize` command: groups the flat models `swagger_parser`
  emits into per-namespace folders, routes enums into an `enums/` subfolder,
  and strips the now-redundant namespace prefix from type names — rewriting
  every relative import, `part` directive, model URI and type reference across
  your sources. Cross-service name collisions keep their prefix so the result
  still compiles. Idempotent.
- Namespace groups are derived from the schema keys via
  `RegistryBuilder.namespacePrefixes`, so nothing has to be hard-coded; pass
  `groups` to `reorganizeModels` to override.
- **Breaking:** the `--config` and `--overrides` defaults are now
  `swagger_parser.yaml` and `enum_overrides.yaml` at the project root, instead
  of paths under a `swagger_tools/` folder. Pass `-c` / `-o` if your files live
  elsewhere.

## 0.1.0

Initial release.

- `patch` command — synthesises the enum files `swagger_parser` skips for
  query-parameter-only enums, and applies `enum_overrides.yaml` to the rest.
- `normalize` command — rewrites `{version}` path templates to a concrete
  version and qualifies bare `components.schemas` names with a namespace
  prefix, rewriting every matching `$ref`. Both passes are idempotent.
- `audit` command — reports integer enums with no override, overrides that do
  not name every value, and overrides naming values the schema dropped.
- `--strict` makes a non-clean audit exit non-zero, for CI.
- Library API — `RegistryBuilder`, `EnumAuditor`, `SchemaNormalizer`,
  `EnumPatcher` — with an `EnumEmitter` interface for non-`dart_mappable`
  back-ends.
- Emitted compute helpers use the `dart_mappable` mapper API
  (`XMapper.fromValue`, `toValue()`), which works when `enums_to_json: false`.
