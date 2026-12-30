import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'audit/audit_stats.dart';
import 'audit/enum_audit.dart';
import 'audit/report_filter.dart';
import 'config/schema_prep_config.dart';
import 'config/swagger_parser_config.dart';
import 'diff/line_diff.dart';
import 'emitter/dart_mappable_enum_emitter.dart';
import 'emitter/enum_emitter.dart';
import 'models/enum_entry.dart';
import 'models/enum_override.dart';
import 'normalizer/schema_normalizer.dart';
import 'output_scanner.dart';
import 'prepare/schema_preparer.dart';
import 'registry_builder.dart';
import 'reorganizer/model_reorganizer.dart';
import 'schema/schema_codec.dart';

/// One enum file a patch run wrote, or — in a dry run — would write.
class FileChange {
  const FileChange({
    required this.path,
    required this.before,
    required this.after,
  });

  /// Path of the file, relative to the project root.
  final String path;

  /// The current content, or `null` when the file does not exist yet.
  final String? before;
  final String after;

  bool get isNew => before == null;

  /// A unified-style diff of the change.
  String diff() => unifiedDiff(path: path, before: before, after: after);
}

/// What a patch run did.
class PatchResult {
  const PatchResult({
    required this.generated,
    required this.overridden,
    required this.report,
    required this.unknownOverrideKeys,
    this.shadowedOverrideKeys = const {},
    required this.unresolvedImports,
    this.changes = const [],
    this.dryRun = false,
  });

  /// The files whose content differs from what was on disk. In a dry run these
  /// are the files that were *not* written.
  final List<FileChange> changes;

  /// Whether nothing was written because the run was a dry run.
  final bool dryRun;

  /// Whether the run changed (or, in a dry run, would change) any file.
  bool get hasChanges => changes.isNotEmpty;

  /// The result as JSON-encodable data, audit included.
  Map<String, Object?> toJson() => {
        'dryRun': dryRun,
        'hasChanges': hasChanges,
        'generated': generated,
        'overridden': overridden,
        'changes': [
          for (final c in changes)
            {'path': c.path, 'action': c.isNew ? 'create' : 'update'},
        ],
        'unknownOverrideKeys': unknownOverrideKeys,
        'shadowedOverrideKeys': shadowedOverrideKeys,
        'unresolvedImports': unresolvedImports,
        'audit': report.toJson(),
      };

  /// Stems written because a client imported them but no file existed.
  final List<String> generated;

  /// Stems rewritten to apply an override, as `stem -> what changed`.
  final Map<String, String> overridden;

  final AuditReport report;

  /// Override keys that match no schema — usually a typo or a renamed schema.
  final List<String> unknownOverrideKeys;

  /// Override keys whose schema generates to the same file as a later one, as
  /// `key -> the schema that overwrote it`. The override is never applied.
  final Map<String, String> shadowedOverrideKeys;

  /// Imports that are missing and are not enums in any schema, so this package
  /// cannot synthesise them.
  final List<String> unresolvedImports;

  bool get didNothing => generated.isEmpty && overridden.isEmpty;
}

/// Normalises schemas, fills in enum files the generator skipped, applies
/// overrides, and audits coverage.
class EnumPatcher {
  EnumPatcher({
    required this.root,
    required this.config,
    EnumEmitter? emitter,
    RegistryBuilder? registryBuilder,
    OutputScanner? scanner,
    EnumAuditor? auditor,
    this.onlySchemes,
  })  : _emitter = emitter ??
            DartMappableEnumEmitter(
                useFlutterCompute: config.useFlutterCompute),
        _registryBuilder = registryBuilder ?? const RegistryBuilder(),
        _scanner = scanner ?? const OutputScanner(),
        _auditor = auditor ?? const EnumAuditor();

  /// The project root that all config paths are relative to.
  final String root;
  final SwaggerParserConfig config;

  /// Scheme names to limit preparation, normalisation, patching and the audit
  /// to; `null` means every configured scheme. [reorganizeModels] ignores it.
  final Set<String>? onlySchemes;

  Iterable<SchemeConfig> get _schemes => config.schemes.where(
        (scheme) => onlySchemes?.contains(scheme.name) ?? true,
      );

  /// The file stems of the enums in [onlySchemes]; `null` when unfiltered.
  Set<String>? _selectedStems() => onlySchemes == null
      ? null
      : _registryBuilder
          .build([
            for (final scheme in _schemes)
              if (_read(scheme)?.document case final document?) document
          ])
          .entries
          .keys
          .toSet();

  final EnumEmitter _emitter;
  final RegistryBuilder _registryBuilder;
  final OutputScanner _scanner;
  final EnumAuditor _auditor;

  Directory get outputDir => Directory(p.join(root, config.outputDirectory));
  Directory get modelsDir =>
      Directory(p.join(outputDir.path, config.modelsSubdirectory));

  /// Rewrites each configured schema in place, applying the preparation passes
  /// [preps] declares for it. Run this *first*, before [normalizeSchemas].
  ///
  /// A scheme with no entry, or an entry that turns nothing on, is skipped —
  /// most exports need no preparation at all.
  Map<String, PreparationResult> prepareSchemas(
    SchemaPreps preps, {
    SchemaPreparer preparer = const SchemaPreparer(),
    bool dryRun = false,
  }) {
    final results = <String, PreparationResult>{};
    for (final scheme in _schemes) {
      final prep = preps.prepFor(scheme.name);
      if (prep.isEmpty) continue;

      final schema = _read(scheme);
      if (schema == null) continue;

      final result = preparer.prepare(
        schema.document,
        prep,
        namespacePrefix: _prefixFor(scheme),
      );
      if (result.changed && !dryRun) schema.write();
      results[scheme.name] = result;
    }
    return results;
  }

  /// Rewrites each configured schema in place, applying the `{version}` and
  /// namespace-prefix fixes. Run this *before* `swagger_parser`.
  List<NormalizationResult> normalizeSchemas({
    SchemaNormalizer normalizer = const SchemaNormalizer(),
    bool dryRun = false,
  }) {
    final results = <NormalizationResult>[];
    for (final scheme in _schemes) {
      final schema = _read(scheme);
      if (schema == null) continue;

      final result = normalizer.normalize(
        schema.document,
        namespacePrefix: _prefixFor(scheme),
      );
      if (result.changed) {
        // Rewritten in the format it was read in, so a YAML schema stays YAML.
        if (!dryRun) schema.write();
        results.add(result);
      }
    }
    return results;
  }

  /// The namespace prefix `normalize` gives [scheme]'s components.
  String? _prefixFor(SchemeConfig scheme) => !scheme.namespaced
      ? null
      : SchemaNormalizer.toNamespacePrefix(
          scheme.name.isNotEmpty
              ? scheme.name
              : p.basenameWithoutExtension(scheme.schemaPath),
        );

  /// Reads every configured schema and indexes the enums in them.
  EnumRegistry buildRegistry() => _registryBuilder.build(_documents());

  /// Like [buildRegistry], but reads and decodes each schema in its own
  /// isolate, so a project with several large exports parses them in parallel.
  /// Pass the result to [patch] or [patchDryRunReport] as `registry`.
  Future<EnumRegistry> buildRegistryParallel() async {
    final decoded = await Future.wait([
      for (final scheme in config.schemes)
        _decodeInIsolate(p.join(root, scheme.schemaPath), scheme.schemaPath),
    ]);
    return _registryBuilder.build([
      for (final d in decoded)
        if (d != null) d
    ]);
  }

  /// Groups the flat generated models into per-namespace folders and strips
  /// the redundant prefix from their type names.
  ///
  /// Run after [patch] and before `build_runner`. [rewriteRoots] are the source
  /// roots whose type references need updating, relative to [root].
  ReorganizeResult reorganizeModels({
    List<String> rewriteRoots = const ['lib', 'test'],
    Map<String, String>? groups,
    bool dryRun = false,
  }) {
    final prefixes = groups ?? _namespacePrefixes();
    if (prefixes.isEmpty) return const ReorganizeResult.noop();

    return ModelReorganizer(groups: prefixes).run(
      modelsDir: modelsDir,
      apiDir: outputDir,
      rewriteRoots: [for (final r in rewriteRoots) Directory(p.join(root, r))],
      dryRun: dryRun,
    );
  }

  /// Reads every configured schema and derives the namespace prefixes.
  Map<String, String> _namespacePrefixes() =>
      _registryBuilder.namespacePrefixes(_documents());

  /// Every configured schema that exists on disk, decoded.
  List<Map<String, Object?>> _documents() => [
        for (final scheme in config.schemes)
          if (_read(scheme)?.document case final document?) document,
      ];

  /// Reads and decodes [scheme]'s document, or `null` when the file is not
  /// there — a scheme may be configured before its export has been downloaded.
  _SchemaFile? _read(SchemeConfig scheme) {
    final file = File(p.join(root, scheme.schemaPath));
    if (!file.existsSync()) return null;

    final content = file.readAsStringSync();
    final format = SchemaFormat.resolve(
      path: scheme.schemaPath,
      content: content,
    );
    return _SchemaFile(
      file: file,
      format: format,
      document: _registryBuilder.decode(
        content,
        source: scheme.schemaPath,
        format: format,
      ),
    );
  }

  /// Audits override coverage without writing anything.
  AuditReport patchDryRunReport(
    EnumOverrides overrides, {
    EnumRegistry? registry,
  }) =>
      _auditor.audit(
        registry: registry ?? buildRegistry(),
        overrides: overrides,
        generatedStems: _within(
          _selectedStems(),
          _scanner.generatedStems(modelsDir),
        ),
      );

  Set<String> _within(Set<String>? selected, Set<String> stems) =>
      selected == null ? stems : stems.intersection(selected);

  /// Runs the post-generation passes. Run this *after* `swagger_parser`.
  ///
  /// With [dryRun] nothing is written; [PatchResult.changes] lists what would
  /// be. A prebuilt [registry] (see [buildRegistryParallel]) skips re-reading
  /// the schemas.
  PatchResult patch(
    EnumOverrides overrides, {
    bool dryRun = false,
    EnumRegistry? registry,
  }) {
    registry ??= buildRegistry();
    final changes = <FileChange>[];
    final stemsByKey = registry.stemsBySchemaKey;
    final selected = _selectedStems();
    bool skip(String stem) => selected != null && !selected.contains(stem);

    final generated = <String>[];
    final generatedSet = <String>{};
    final unresolved = <String>[];

    // Pass 1 — synthesise files for enums the generator skipped.
    final missing = _scanner.missingModelStems(
      outputDir: outputDir,
      modelsDir: modelsDir,
    );
    for (final stem in missing.toList()..sort()) {
      final entry = registry.byStem(stem);
      if (entry == null) {
        unresolved.add(stem);
        continue;
      }
      if (skip(stem)) continue;
      _write(entry, overrides.overrideFor(entry.schemaKey), dryRun, changes);
      generated.add(stem);
      generatedSet.add(stem);
    }

    // Pass 2 — re-emit existing files so overrides take effect.
    final overridden = <String, String>{};
    final unknownKeys = <String>[];
    final shadowedKeys = <String, String>{};
    for (final entry in overrides.bySchemaKey.entries) {
      if (entry.value.isEmpty) continue;

      final stem = stemsByKey[entry.key];
      if (stem == null) {
        final winner = registry.shadowed[entry.key];
        if (winner != null) {
          shadowedKeys[entry.key] = winner;
        } else {
          unknownKeys.add(entry.key);
        }
        continue;
      }
      if (skip(stem)) continue;
      // Already written with overrides.
      if (generatedSet.contains(stem)) continue;
      if (!File(p.join(modelsDir.path, '$stem.dart')).existsSync()) continue;

      _write(registry.entries[stem]!, entry.value, dryRun, changes);
      overridden[stem] = entry.value.describe();
    }

    // Pass 3 — existing files take the names the export declares.
    for (final entry in registry.entries.entries) {
      final stem = entry.key;
      final named = entry.value.schemaNames.isNotEmpty ||
          entry.value.schemaDeprecations.isNotEmpty;
      if (!named || !entry.value.isIntegerEnum || skip(stem)) continue;
      if (generatedSet.contains(stem) || overridden.containsKey(stem)) continue;
      final override = overrides.overrideFor(entry.value.schemaKey);
      if (override.isNotEmpty) continue;
      final file = File(p.join(modelsDir.path, '$stem.dart'));
      if (!file.existsSync() || !_sameSerializer(entry.value, file)) continue;

      _write(entry.value, override, dryRun, changes);
      overridden[stem] = 'export names';
    }

    return PatchResult(
      generated: generated,
      overridden: overridden,
      unknownOverrideKeys: unknownKeys..sort(),
      shadowedOverrideKeys: shadowedKeys,
      unresolvedImports: unresolved..sort(),
      changes: changes,
      dryRun: dryRun,
      report: _auditor.audit(
        registry: registry,
        overrides: overrides,
        // A dry run wrote nothing, so the files it would generate count too.
        generatedStems: _within(selected, {
          ..._scanner.generatedStems(modelsDir),
          ...generatedSet,
        }),
      ),
    );
  }

  /// Whether [file] carries the annotation this emitter writes, so a file
  /// nobody asked to override is never switched to another serializer.
  bool _sameSerializer(EnumEntry entry, File file) {
    final annotation = _enumAnnotation.stringMatch(
      _emitter.emit(entry, const EnumOverride()),
    );
    return annotation != null && file.readAsStringSync().contains(annotation);
  }

  static final RegExp _enumAnnotation = RegExp(r'@\w+Enum\b');

  void _write(
    EnumEntry entry,
    EnumOverride override,
    bool dryRun,
    List<FileChange> changes,
  ) {
    final file = File(p.join(modelsDir.path, '${entry.fileStem}.dart'));
    final before = file.existsSync() ? file.readAsStringSync() : null;
    final after = _emitter.emit(entry, override);
    // A checkout that converts line endings to CRLF is not a change, and an
    // unchanged file is left alone so build_runner does not see it as touched.
    if (before?.replaceAll('\r\n', '\n') == after) return;
    changes.add(
      FileChange(
        path: p.relative(file.path, from: root),
        before: before,
        after: after,
      ),
    );
    if (dryRun) return;
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(after);
  }
}

/// Coverage figures for what an [EnumPatcher] would audit.
extension EnumPatcherStats on EnumPatcher {
  /// Name coverage of the generated enums, honouring
  /// [EnumPatcher.onlySchemes]. [ignore] and [only] are the patterns of
  /// [filterReport].
  AuditStats stats(
    EnumOverrides overrides, {
    EnumRegistry? registry,
    Iterable<String> ignore = const [],
    Iterable<String> only = const [],
  }) {
    final generated =
        _within(_selectedStems(), _scanner.generatedStems(modelsDir));
    return AuditStats.of(
      (registry ?? buildRegistry()).all.where(
            (e) =>
                generated.contains(e.fileStem) &&
                (only.isEmpty || matchesSchemaKey(e.schemaKey, only)) &&
                !matchesSchemaKey(e.schemaKey, ignore),
          ),
      overrides,
    );
  }
}

/// One configured schema, read from disk and decoded, ready to be rewritten in
/// the format it arrived in.
class _SchemaFile {
  const _SchemaFile({
    required this.file,
    required this.format,
    required this.document,
  });

  final File file;
  final SchemaFormat format;
  final Map<String, Object?> document;

  /// Writes [document] back over [file], keeping its original format.
  void write() =>
      file.writeAsStringSync(const SchemaCodec().encode(document, format));
}

/// Reads and decodes one schema off the calling isolate; `null` when the file
/// is not there. Top-level so the isolate closure captures only two strings.
Future<Map<String, Object?>?> _decodeInIsolate(
  String path,
  String schemaPath,
) =>
    Isolate.run(() {
      final file = File(path);
      if (!file.existsSync()) return null;
      final content = file.readAsStringSync();
      return const SchemaCodec().decode(
        content,
        source: schemaPath,
        format: SchemaFormat.resolve(path: schemaPath, content: content),
      );
    });
