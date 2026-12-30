/// Name, complete and audit the integer enums that `swagger_parser` 2 generates
/// from an OpenAPI schema.
///
/// OpenAPI carries no member names for integer enums, so a generated client is
/// full of `field0`, `field1`, … This package writes the names of an
/// `enum_overrides.yaml` into the schema as `x-enum-varnames` before
/// generation, adds what the generator has no option for afterwards, and prints
/// an audit of every enum still missing names.
///
/// ```sh
/// dart run openapi_enum_patch prepare     # before normalize
/// dart run openapi_enum_patch normalize   # before name
/// dart run openapi_enum_patch name        # before swagger_parser
/// dart run openapi_enum_patch patch       # after swagger_parser
/// ```
library;

export 'src/annotator/enum_annotator.dart';
export 'src/audit/audit_baseline.dart';
export 'src/audit/audit_formatter.dart';
export 'src/audit/audit_stats.dart';
export 'src/audit/duplicate_enums.dart';
export 'src/audit/enum_audit.dart';
export 'src/audit/github_formatter.dart';
export 'src/audit/gitlab_formatter.dart';
export 'src/audit/junit_formatter.dart';
export 'src/audit/markdown_audit_formatter.dart';
export 'src/audit/report_filter.dart';
export 'src/audit/sarif_formatter.dart';
export 'src/config/schema_prep_config.dart';
export 'src/config/swagger_parser_config.dart';
export 'src/diff/enum_changes.dart';
export 'src/diff/line_diff.dart';
export 'src/enum_patcher.dart';
export 'src/inventory/enum_inventory.dart';
export 'src/models/enum_entry.dart';
export 'src/models/enum_override.dart';
export 'src/naming/dart_naming.dart';
export 'src/naming/name_case.dart';
export 'src/naming/resolved_members.dart';
export 'src/naming/schema_namer.dart';
export 'src/normalizer/schema_normalizer.dart';
export 'src/output_scanner.dart';
export 'src/overrides/name_suggestions.dart';
export 'src/overrides/override_merge.dart';
export 'src/overrides/override_prune.dart';
export 'src/overrides/override_scaffold.dart';
export 'src/prepare/schema_preparer.dart';
export 'src/registry_builder.dart';
export 'src/reorganizer/model_reorganizer.dart';
export 'src/schema/schema_codec.dart';
export 'src/schema/yaml_encoder.dart';
export 'src/version.dart';
