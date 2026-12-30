import '../models/enum_entry.dart';
import '../models/enum_override.dart';
import '../naming/name_case.dart';

/// Longest description, in words, that still reads as a member name.
const _maxWords = 4;

/// Guesses names for the integer values in [registry] that have none, as
/// `schema key -> value -> name`.
///
/// A guess comes from the value's short export description, or else from
/// another enum declaring exactly the same values that is already fully named.
/// They are only guesses: pass them to `scaffoldOverrides`, which writes them
/// commented out for someone to confirm.
Map<String, Map<Object, String>> suggestNames(
  EnumRegistry registry,
  EnumOverrides overrides,
) {
  Map<Object, String> namesOf(EnumEntry entry) => {
        ...entry.schemaNames,
        ...overrides.overrideFor(entry.schemaKey).alignedTo(entry.values).names,
      };
  String signature(EnumEntry entry) =>
      (entry.values.map((v) => '$v').toList()..sort()).join('\u0000');

  final integers = registry.sortedBySchemaKey.where((e) => e.isIntegerEnum);
  final twins = <String, Map<Object, String>>{};
  for (final entry in integers) {
    final names = namesOf(entry);
    if (entry.values.length > 1 && entry.values.every(names.containsKey)) {
      twins.putIfAbsent(signature(entry), () => names);
    }
  }

  final suggestions = <String, Map<Object, String>>{};
  for (final entry in integers) {
    final names = namesOf(entry);
    final guessed = <Object, String>{};
    for (final value in entry.values) {
      if (names.containsKey(value)) continue;
      final description = entry.schemaDescriptions[value];
      final guess = description != null &&
              description.trim().split(RegExp(r'\s+')).length <= _maxWords
          ? NameCase.camel.apply(description)
          : twins[signature(entry)]?[value];
      if (guess != null) guessed[value] = guess;
    }
    if (guessed.isNotEmpty) suggestions[entry.schemaKey] = guessed;
  }
  return suggestions;
}
