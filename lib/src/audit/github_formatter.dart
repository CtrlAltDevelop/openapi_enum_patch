import 'enum_audit.dart';

/// Renders an [AuditReport] as GitHub Actions workflow commands, one
/// `::warning` annotation per finding. A clean report renders as nothing.
class GithubFormatter {
  const GithubFormatter({this.overridesPath = 'enum_overrides.yaml'});

  final String overridesPath;

  String format(AuditReport report) => [
        for (final finding in report.findings)
          '::warning file=${_property(overridesPath)},'
              'title=${_property(finding.issue.shortName)}::'
              '${_data('${finding.entry.schemaKey} (${finding.entry.className}) '
                  '${finding.detail == null ? '' : '${finding.detail} '}'
                  '[${finding.values.join(', ')}]')}\n',
      ].join();

  static String _data(String value) => value
      .replaceAll('%', '%25')
      .replaceAll('\r', '%0D')
      .replaceAll('\n', '%0A');

  static String _property(String value) =>
      _data(value).replaceAll(':', '%3A').replaceAll(',', '%2C');
}
