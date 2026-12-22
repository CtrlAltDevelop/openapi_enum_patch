const schemaRefHead = '#/components/schemas/';

/// Rewrites every `$ref` and `discriminator.mapping` entry in [node] that
/// points at a component named in [renames].
void rewriteSchemaRefs(Object? node, Map<String, String> renames) {
  if (node is Map) {
    for (final key in node.keys.toList()) {
      final value = node[key];
      if (key == r'$ref' && value is String) {
        node[key] = _renamedRef(value, renames);
        continue;
      }
      if (key == 'discriminator' && value is Map) {
        _rewriteMapping(value['mapping'], renames);
      }
      rewriteSchemaRefs(value, renames);
    }
  } else if (node is List) {
    for (final item in node) {
      rewriteSchemaRefs(item, renames);
    }
  }
}

String _renamedRef(String ref, Map<String, String> renames) {
  if (!ref.startsWith(schemaRefHead)) return ref;
  final target = renames[ref.substring(schemaRefHead.length)];
  return target == null ? ref : '$schemaRefHead$target';
}

/// A mapping value is either a full `$ref` or a bare component name.
void _rewriteMapping(Object? mapping, Map<String, String> renames) {
  if (mapping is! Map) return;
  for (final key in mapping.keys.toList()) {
    final value = mapping[key];
    if (value is! String) continue;
    mapping[key] = renames[value] ?? _renamedRef(value, renames);
  }
}
