import 'package:yaml/yaml.dart';

import '../audit/enum_audit.dart';

/// What [pruneStaleNames] did to an overrides document.
class PruneResult {
  const PruneResult({
    required this.content,
    this.removed = const {},
    this.skipped = const {},
  });

  /// The document with the stale lines removed.
  final String content;

  /// Removed values, as `schema key -> values`.
  final Map<String, List<Object>> removed;

  /// Stale values left in place because they do not sit on a line of their own
  /// (a `{0: a, 1: b}` mapping, say) and must be removed by hand.
  final Map<String, List<Object>> skipped;

  bool get changed => removed.isNotEmpty;
}

/// Removes the `names:` lines [report] lists as stale from [yamlSource],
/// leaving every other line, comments included, exactly as written.
PruneResult pruneStaleNames(String yamlSource, AuditReport report) {
  final lines = yamlSource.split('\n');
  final drop = <int>{};
  final removed = <String, List<Object>>{};
  final skipped = <String, List<Object>>{};

  final document = loadYaml(yamlSource);
  final enums = document is Map ? document['enums'] : null;
  for (final finding in report.byIssue(AuditIssue.staleNames)) {
    final schemaKey = finding.entry.schemaKey;
    final entry = enums is Map ? enums[schemaKey] : null;
    final names = entry is Map ? entry['names'] : null;
    if (names is! YamlMap) continue;

    final stale = {for (final value in finding.values) '$value'};
    for (final node in names.nodes.entries) {
      final key = node.key as YamlNode;
      final value = '${key.value}';
      if (!stale.contains('${int.tryParse(value) ?? value}')) continue;

      final ownLine = _ownsLine(lines, key, node.value);
      if (ownLine) drop.add(key.span.start.line);
      ((ownLine ? removed : skipped)[schemaKey] ??= []).add(
        key.value as Object,
      );
    }
  }

  return PruneResult(
    content: [
      for (var i = 0; i < lines.length; i++)
        if (!drop.contains(i)) lines[i],
    ].join('\n'),
    removed: removed,
    skipped: skipped,
  );
}

/// Whether the `key: value` pair is the only thing on its line, so dropping the
/// line drops exactly that pair.
bool _ownsLine(List<String> lines, YamlNode key, YamlNode value) {
  final line = key.span.start.line;
  if (value.span.end.line != line) return false;
  final text = lines[line];
  final before = text.substring(0, key.span.start.column);
  final after = text.substring(value.span.end.column).trim();
  return before.trim().isEmpty && (after.isEmpty || after.startsWith('#'));
}
