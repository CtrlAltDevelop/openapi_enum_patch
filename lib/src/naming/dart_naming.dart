/// One `generation.naming.replace_rules` entry of a `swagger_parser.yaml`.
typedef ReplaceRule = ({String pattern, String replacement});

/// Reproduces the identifier conventions of `swagger_parser` 2, so this package
/// can predict the names it will emit without running the generator.
abstract final class DartNaming {
  static final RegExp _word = RegExp('[a-zA-Z0-9]+');
  static final RegExp _acronymBoundary = RegExp('([A-Z])([A-Z][a-z])');
  static final RegExp _wordBoundary = RegExp('([a-z0-9])([A-Z])');

  /// Member names the generator never emits bare; it suffixes them with `2`.
  static const reservedMemberNames = <String>{
    'fromJson', 'toJson', 'additionalProperties', 'hashCode', 'runtimeType',
    'noSuchMethod', 'toString', 'bool', 'int', 'num', 'double', 'abstract',
    'as', 'assert', 'async', 'augment', 'await', 'base', 'break', 'case',
    'catch', 'class', 'const', 'continue', 'covariant', 'default', 'deferred',
    'do', 'dynamic', 'else', 'enum', 'export', 'extends', 'extension',
    'external', 'factory', 'false', 'final', 'finally', 'for', 'Function',
    'get', 'hide', 'if', 'implements', 'import', 'in', 'interface', 'is',
    'late', 'library', 'mixin', 'new', 'null', 'of', 'on', 'operator',
    'required', 'rethrow', 'return', 'sealed', 'set', 'show', 'static',
    'super', 'switch', 'sync', 'this', 'throw', 'true', 'try', 'typedef',
    'var', 'void', 'when', 'while', 'with', 'yield', 'values', 'index',
    'name', 'byName', 'value', //
  };

  /// `CRM.Enums.account_type` → `CrmEnumsAccountType`; `AIStatus` stays.
  static String toClassName(
    String schemaKey, {
    bool preserveCasing = false,
    List<ReplaceRule> rules = const [],
  }) {
    final name = _join(
      applyRules(schemaKey, rules),
      type: true,
      preserveCase: preserveCasing,
    );
    return name.startsWith(RegExp('[0-9]')) || name.isEmpty
        ? 'Model$name'
        : name;
  }

  /// `CrmEnumsAIStatus` → `crm_enums_ai_status`.
  static String toFileStem(String className) => className
      .replaceAll(r'$', '_')
      .replaceAllMapped(_acronymBoundary, (m) => '${m[1]}_${m[2]}')
      .replaceAllMapped(_wordBoundary, (m) => '${m[1]}_${m[2]}')
      .toLowerCase();

  /// The enum member the generator makes of [label], before it resolves
  /// clashes: `IN_PROGRESS` → `inProgress`, `values` → `values2`.
  static String safeMemberName(String label, {String enumName = ''}) {
    var base = _join(label, type: false, preserveCase: false);
    if (base.isEmpty || base.startsWith(RegExp('[0-9]'))) base = 'field$base';
    var candidate = base;
    var suffix = 2;
    while (reservedMemberNames.contains(candidate) || candidate == enumName) {
      candidate = '$base${suffix++}';
    }
    return candidate;
  }

  /// [source] with every rule applied in order.
  static String applyRules(String source, List<ReplaceRule> rules) =>
      rules.fold(
        source,
        (name, rule) => name.replaceAll(RegExp(rule.pattern), rule.replacement),
      );

  static String _join(
    String source, {
    required bool type,
    required bool preserveCase,
  }) {
    final buffer = StringBuffer();
    for (final match in _word.allMatches(source)) {
      var word = match[0]!;
      if (!preserveCase && word == word.toUpperCase()) {
        word = word.toLowerCase();
      }
      final first = preserveCase
          ? word[0]
          : type || buffer.isNotEmpty
              ? word[0].toUpperCase()
              : word[0].toLowerCase();
      buffer.write('$first${word.substring(1)}');
    }
    return buffer.toString();
  }
}
