import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:test/test.dart';

const _entry = EnumEntry(
  schemaKey: 'CRM.Status',
  className: 'CrmStatus',
  fileStem: 'crm_status',
  values: [0, 1],
  isIntegerEnum: true,
);

void main() {
  test('renders findings as a markdown table', () {
    final report = AuditReport([
      const AuditFinding(
        issue: AuditIssue.missingOverride,
        entry: _entry,
        values: [0, 1],
      ),
    ]);

    final md = const MarkdownAuditFormatter().format(report);

    expect(md, startsWith('## Enum override audit'));
    expect(md, contains('| Issue | Schema | Class | Values |'));
    expect(
      md,
      contains('| MISSING OVERRIDE | `CRM.Status` | `CrmStatus` | 0, 1 |'),
    );
  });

  test('says so when the report is clean', () {
    expect(
      const MarkdownAuditFormatter().format(const AuditReport([])),
      contains('All generated integer enums are fully named.'),
    );
  });
}
