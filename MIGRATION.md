# Migrating from openapi_enum_patch 1.x to the swagger_parser 2 release

This release works with `swagger_parser` 2.x only (checked against 2.5.1). A
project staying on `swagger_parser` 1.x stays on `openapi_enum_patch` 1.7.0.

## What changed

1.x rewrote the generated Dart files after generation. `swagger_parser` 2 reads
`x-enum-varnames` itself, so the names now go **into the schema before
generation**:

```
1.x: prepare → normalize → swagger_parser → patch (rewrites enums)     → reorganize → build_runner
now: prepare → normalize → name → swagger_parser → patch (annotates)   → reorganize → build_runner
```

`patch` now only adds what the generator has no option for: per-value doc
comments, `@Deprecated`, and the per-enum `unknown` member.

## Steps

### 1. Upgrade the SDK and dependencies

`swagger_parser` 2 needs Dart `^3.13.0`.

```yaml
environment:
  sdk: ^3.13.0

dev_dependencies:
  swagger_parser: ^2.5.1
  openapi_enum_patch: ^2.0.0
```

The generated code may need newer `json_serializable`, `freezed`,
`dart_mappable_builder` and `retrofit_generator`; `dart pub get` will say so.

### 2. Rewrite `swagger_parser.yaml`

Before:

```yaml
swagger_parser:
  output_directory: lib/api_clients
  json_serializer: dart_mappable
  put_clients_in_folder: true
  use_flutter_compute: true
  schemes:
    - name: crm
      schema_path: schemas/crm.json
    - name: website
      schema_path: schemas/website.yaml
```

After:

```yaml
swagger_parser:
  output_directory: lib/api_clients
  generation:
    serializer: dart_mappable          # default is "plain"
    http_client: retrofit
    decode_responses_in_background: true
  inputs:
    crm:
      schema_path: schemas/crm.json
    website:
      schema_path: schemas/website.yaml
```

| 1.x key | 2.x key |
| --- | --- |
| `schemes: [{name: x, ...}]` | `inputs: {x: {...}}` |
| `json_serializer` | `generation.serializer` |
| `use_flutter_compute` | `generation.decode_responses_in_background` |
| `root_client_name` | `generation.root_api_class_name` |
| `fallback_client` | `generation.fallback_client_name` |
| `unknown_enum_value` | `generation.unknown_enum_values` (see step 5) |
| `path_method_name` | `generation.use_path_for_method_names` |
| `replacement_rules` | `generation.naming.replace_rules` |
| `skipped_parameters` | `generation.exclude_parameters` |
| `include_tags`, `exclude_tags`, `include_paths` | `generation.operation_filters` |

Unknown keys fail the run. See swagger_parser's `CONFIGURATION.md` for the rest.

Important details:

- Paths are now relative to **the config file's folder**, not to where you run
  the command. If the config is `openapi/swagger_parser.yaml`, write
  `schema_path: schemas/crm.json` and `output_directory: ../lib/api_clients`.
- Input ids are lowercase letters, digits and `_`. Each input is generated into
  `<output_directory>/<id>/`.
- `schema_prep.yaml` keys are the input ids, as they were the scheme names.

### 3. Add the `name` step to your script

```bash
dart run openapi_enum_patch prepare   -c "$CONFIG" -o "$OVERRIDES" -p "$PREP"
dart run openapi_enum_patch normalize -c "$CONFIG" -o "$OVERRIDES"
dart run openapi_enum_patch name      -c "$CONFIG" -o "$OVERRIDES"   # new
dart run swagger_parser -f "$CONFIG"
dart run openapi_enum_patch patch     -c "$CONFIG" -o "$OVERRIDES"
dart run openapi_enum_patch reorganize -c "$CONFIG" -o "$OVERRIDES"
dart run build_runner build
dart format lib
```

Or `dart run openapi_enum_patch run`. Drop `--serializer`: it is read from the
generated code now.

`name` edits your schema files. It keeps what the export wrote under
`x-openapi-enum-patch`, so removing an override and running it again restores
the original.

### 4. Delete the old output once

Remove the old output directory before the first 2.x run: the layout and file
ownership rules changed. The new layout is `<output>/<id>/<client>/models/`
plus `<output>/<id>/models/`, with `<output>/<id>/exports.dart` as the public
import.

### 5. Fix your code

| | 1.x | 2.x |
| --- | --- | --- |
| Unnamed member | `value0` | `field0`, negative: `fieldMinus1` |
| Acronyms in type names | `CrmEnumsAiStatus` | `CrmEnumsAIStatus` |
| Override `IN_PROGRESS` | `IN_PROGRESS` | `inProgress` |
| Override `class` / `values` | `class$` / `values$` | `class2` / `values2` |
| Override `2fa` | `$2fa` | `field2fa` |
| Two values, one name | `gold$1`, `gold$2` | `gold`, `gold2` |
| Raw value | `toValue()` | `value` / `toJson()` |

- `--name-case` still applies, but the generator camel-cases every name, so
  `snake` and `pascal` no longer show in the generated code.
- Unknown values: use `unknown:` per enum or `--unknown-member` as before. Such
  an enum gets a nullable `value`, and the unknown member cannot be sent back to
  the API (it encodes as `null` or is left out).
- `generation.unknown_enum_values: preserve` is the generator's own
  alternative. Do not combine it with `unknown:`; `patch` leaves its wrapper
  types alone, so they get no doc comments or `@Deprecated` either.
- Optional fields: check what your API expects for `null` versus a missing key.
  Generated models omit an unset optional property, and `date` values are sent
  as `YYYY-MM-DD` strings. Test your `PATCH` requests.
- The client and request APIs are different in 2.x (named parameters,
  `CancelToken`, `Options`, a root `Api` class). Let `dart analyze` list the
  call sites.

`patch` and `reorganize` edit generated files, so `swagger_parser --check`
reports them as changed. Check reproducibility by running the whole script and
`git diff --exit-code` instead.

## Library API changes

Removed: `EnumEmitter`, `DartMappableEnumEmitter`,
`JsonSerializableEnumEmitter`, `PatchResult.generated`,
`PatchResult.unresolvedImports`, `EnumPatcher(emitter:)`,
`SwaggerParserConfig.outputDirectory` and `.useFlutterCompute`,
`OutputScanner.missingModelStems` and `.clientFiles`. Enums used only as query
parameters no longer need synthesising: the generator writes them.

Added: `EnumPatcher.nameSchemas`, `nameEnums`, `annotateEnum`,
`EnumPatcher(unknownMember:)`, `SchemeConfig.outputDirectory`.
