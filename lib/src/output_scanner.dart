import 'dart:io';

import 'package:path/path.dart' as p;

/// Reads the generator's output tree to find what was produced and what is
/// missing.
class OutputScanner {
  const OutputScanner();

  static final RegExp _enum = RegExp(r'^enum (\w+) \{', multiLine: true);
  static const _partSuffixes = ['.mapper.dart', '.g.dart', '.freezed.dart'];

  /// Every generated model file, folded back to the flat stem the generator
  /// originally emitted.
  ///
  /// The audit may run right after generation (files still flat) or against a
  /// tree that has since been reorganised into per-service folders, so
  /// `crm/enums/account_status.dart` is also reported as
  /// `crm_enums_account_status`.
  Set<String> generatedStems(Directory modelsDir) {
    if (!modelsDir.existsSync()) return {};

    final stems = <String>{};
    for (final file in modelsDir
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      if (_partSuffixes.any(file.path.endsWith)) continue;

      final parts = p.split(
        p.withoutExtension(p.relative(file.path, from: modelsDir.path)),
      );
      if (parts.length == 1) {
        stems.add(parts.single);
        continue;
      }
      final group = parts.first;
      final name = parts.last;
      stems.add('${group}_$name');
      if (parts.length >= 3 && parts[1] == 'enums') {
        stems.add('${group}_enums_$name');
      }
    }
    return stems;
  }

  /// Every `models` directory below [outputDir]: swagger_parser 2 writes one
  /// per client and a shared one.
  List<Directory> modelsDirs(Directory outputDir) {
    if (!outputDir.existsSync()) return const [];
    return outputDir
        .listSync(recursive: true, followLinks: false)
        .whereType<Directory>()
        .where((dir) => p.basename(dir.path) == 'models')
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  /// The file declaring each enum below [outputDir], as `class name -> file`.
  Map<String, File> enumFiles(Directory outputDir) => {
        for (final dir in modelsDirs(outputDir))
          for (final file in dir
              .listSync(recursive: true, followLinks: false)
              .whereType<File>()
              .where((file) => file.path.endsWith('.dart')))
            for (final match in _enum.allMatches(file.readAsStringSync()))
              match.group(1)!: file,
      };
}
