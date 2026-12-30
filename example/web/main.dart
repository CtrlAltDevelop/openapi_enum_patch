// Browser playground for the package, published to GitHub Pages.
//
// Imports `src/` files directly: the public barrel pulls in dart:io, which
// does not exist on the web.
import 'dart:convert';
import 'dart:js_interop';

import 'package:openapi_enum_patch/src/audit/audit_formatter.dart';
import 'package:openapi_enum_patch/src/audit/audit_stats.dart';
import 'package:openapi_enum_patch/src/audit/enum_audit.dart';
import 'package:openapi_enum_patch/src/models/enum_override.dart';
import 'package:openapi_enum_patch/src/naming/schema_namer.dart';
import 'package:openapi_enum_patch/src/registry_builder.dart';

const _sampleSchema = '''
{
  "openapi": "3.0.1",
  "info": { "title": "CRM", "version": "1" },
  "components": {
    "schemas": {
      "CRM.Enums.AccountStatus": { "type": "integer", "enum": [0, 1, 2, 3] },
      "CRM.Enums.Tier": {
        "type": "integer",
        "enum": [0, 1],
        "x-enum-varnames": ["bronze", "gold"]
      },
      "CRM.Enums.Currency": { "type": "string", "enum": ["usd", "eur"] }
    }
  }
}
''';

const _sampleOverrides = '''
enums:
  "CRM.Enums.AccountStatus":
    names:
      0: active
      1: archived
      2: disabled
''';

@JS('document')
external _Document get _document;

extension type _Document(JSObject _) implements JSObject {
  external _Element getElementById(String id);
}

extension type _Element(JSObject _) implements JSObject {
  external String value;
  external String className;
  external String textContent;
  external void addEventListener(String type, JSFunction listener);
}

_Element _el(String id) => _document.getElementById(id);

void main() {
  final schema = _el('schema')..value = _sampleSchema;
  final overrides = _el('overrides')..value = _sampleOverrides;

  void run() => _render(schema.value, overrides.value);

  for (final input in [schema, overrides]) {
    input.addEventListener('input', ((JSAny _) => run()).toJS);
  }
  run();
}

void _render(String schemaSource, String overridesSource) {
  final audit = _el('audit');
  final enums = _el('enums');
  audit.className = '';

  try {
    final document = const RegistryBuilder().decode(schemaSource);
    final registry = const RegistryBuilder().build([document]);
    final overrideSet = EnumOverrides.parse(overridesSource);

    final report =
        const AuditFormatter(overridesPath: 'enum_overrides.yaml').format(
      const EnumAuditor().audit(registry: registry, overrides: overrideSet),
    );
    final stats = AuditStats.of(registry.all, overrideSet);
    audit.textContent = '$report\n  ${stats.describe()}';

    // What swagger_parser gets to read.
    nameEnums(document, registry: registry, overrides: overrideSet);
    enums.textContent = const JsonEncoder.withIndent('  ').convert(document);
  } on Object catch (e) {
    audit.className = 'err';
    audit.textContent = e.toString();
    enums.textContent = '';
  }
}
