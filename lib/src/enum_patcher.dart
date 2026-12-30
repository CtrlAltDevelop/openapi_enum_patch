import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'audit/audit_stats.dart';
import 'audit/enum_audit.dart';
import 'audit/report_filter.dart';
import 'config/schema_prep_config.dart';
import 'config/swagger_parser_config.dart';
import 'diff/line_diff.dart';
import 'annotator/enum_annotator.dart';
import 'models/enum_entry.dart';
import 'models/enum_override.dart';
import 'naming/schema_namer.dart';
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
    required this.overridden,
    required this.report,
    required this.unknownOverrideKeys,
    this.shadowedOverrideKeys = const {},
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
        'overridden': overridden,
        'changedFiles': [for (final c in changes) c.path],
        'unknownOverrideKeys': unknownOverrideKeys,
        'shadowedOverrideKeys': shadowedOverrideKeys,
        'audit': report.toJson(),
      };

  /// File stem to a human-readable summary of what was added to it.
  final Map<String, String> overridden;

  final AuditReport report;

  /// Override keys that match no schema — usually a typo or a renamed schema.
  final List<String> unknownOverrideKeys;

  /// Override keys whose schema generates to the same file as a later one, as
  /// `key -> the schema that overwrote it`. The override is never applied.
  final Map<String, String> shadowedOverrideKeys;

  bool get didNothing => overridden.isEmpty;
}

/// Prepares, normalises and names schemas, annotates the generated enums, and
/// audits coverage.
class EnumPatcher {
  EnumPatcher({
    required this.root,
    required this.config,
    this.unknownMember,
    RegistryBuilder? registryBuilder,
    OutputScanner? scanner,
    EnumAuditor? auditor,
    this.onlySchemes,
  })  : _registryBuilder = registryBuilder ?? const RegistryBuilder(),
        _scanner = scanner ?? const OutputScanner(),
        _auditor = auditor ?? const EnumAuditor();

  /// When set, every annotated enum gets a member of this name for values the
  /// schema does not declare.
  final String? unknownMember;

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
  Set<String>? _selectedStems() {
    if (onlySchemes == null) return null;
    return _build(_schemes).entries.keys.toSet();
  }

  EnumRegistry _build(Iterable<SchemeConfig> schemes) {
    final found = <SchemeConfig>[];
    final documents = <Map<String, Object?>>[];
    for (final scheme in schemes) {
      final schema = _read(scheme);
      if (schema == null) continue;
      found.add(scheme);
      documents.add(schema.document);
    }
    return _registryBuilder.build(documents, schemes: found);
  }

  final RegistryBuilder _registryBuilder;
  final OutputScanner _scanner;
  final EnumAuditor _auditor;

  List<Directory> get _outputDirs => [
        for (final dir in config.outputDirectories)
          Directory(p.join(root, dir)),
      ];

  Set<String> _generatedStems(EnumRegistry registry) {
    final stems = <String>{};
    for (final output in _outputDirs) {
      for (final dir in _scanner.modelsDirs(output)) {
        stems.addAll(_scanner.generatedStems(dir));
      }
      // A class name finds a file whatever `file_suffix` calls it.
      final classes = _scanner.enumFiles(output).keys.toSet();
      stems.addAll([
        for (final e in registry.all)
          if (classes.contains(e.className)) e.fileStem,
      ]);
    }
    return stems;
  }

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

  /// Writes the names [overrides] and the export give each enum into the
  /// schemas. Run this after [normalizeSchemas] and *before* `swagger_parser`.
  ///
  /// Returns the schema paths that changed (or, in a dry run, would change).
  List<String> nameSchemas(
    EnumOverrides overrides, {
    EnumRegistry? registry,
    bool dryRun = false,
  }) {
    registry ??= buildRegistry();
    final changed = <String>[];
    for (final scheme in _schemes) {
      final schema = _read(scheme);
      if (schema == null) continue;
      if (!nameEnums(
        schema.document,
        registry: registry,
        overrides: overrides,
        enumRules: scheme.enumRules,
      )) {
        continue;
      }
      if (!dryRun) schema.write();
      changed.add(scheme.schemaPath);
    }
    return changed;
  }

  /// Reads every configured schema and indexes the enums in them.
  EnumRegistry buildRegistry() => _build(config.schemes);

  /// Like [buildRegistry], but reads and decodes each schema in its own
  /// isolate, so a project with several large exports parses them in parallel.
  /// Pass the result to [patch] or [patchDryRunReport] as `registry`.
  Future<EnumRegistry> buildRegistryParallel() async {
    final decoded = await Future.wait([
      for (final scheme in config.schemes)
        _decodeInIsolate(p.join(root, scheme.schemaPath), scheme.schemaPath),
    ]);
    return _registryBuilder.build(
      [
        for (final d in decoded)
          if (d != null) d,
      ],
      schemes: [
        for (final (i, d) in decoded.indexed)
          if (d != null) config.schemes[i],
      ],
    );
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

    var result = const ReorganizeResult.noop();
    for (final output in _outputDirs) {
      for (final models in _scanner.modelsDirs(output)) {
        result = result.merge(
          ModelReorganizer(groups: prefixes).run(
            modelsDir: models,
            apiDir: output,
            rewriteRoots: [
              for (final r in rewriteRoots) Directory(p.join(root, r)),
            ],
            dryRun: dryRun,
          ),
        );
      }
    }
    return result;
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
  }) {
    registry ??= buildRegistry();
    return _auditor.audit(
      registry: registry,
      overrides: overrides,
      generatedStems: _within(_selectedStems(), _generatedStems(registry)),
    );
  }

  Set<String> _within(Set<String>? selected, Set<String> stems) =>
      selected == null ? stems : stems.intersection(selected);

  /// Annotates the generated enums with per-value docs, deprecations and
  /// unknown members. Run this *after* `swagger_parser`; the names themselves
  /// go in before it, with [nameSchemas].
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
    final selected = _selectedStems();
    final files = {
      for (final output in _outputDirs) ..._scanner.enumFiles(output),
    };

    final changes = <FileChange>[];
    final overridden = <String, String>{};
    for (final MapEntry(key: stem, value: entry) in registry.entries.entries) {
      final file = files[entry.className];
      if (file == null || (selected != null && !selected.contains(stem))) {
        continue;
      }
      final override = overrides.overrideFor(entry.schemaKey);
      final before = file.readAsStringSync();
      final after = annotateEnum(
        before.replaceAll('\r\n', '\n'),
        className: entry.className,
        entry: entry,
        override: override,
        unknownMember: unknownMember,
      );
      if (before.replaceAll('\r\n', '\n') == after) continue;
      changes.add(
        FileChange(
          path: p.relative(file.path, from: root),
          before: before,
          after: after,
        ),
      );
      overridden[stem] =
          override.isEmpty ? 'export annotations' : override.describe();
      if (!dryRun) file.writeAsStringSync(after);
    }

    final known = registry.stemsBySchemaKey;
    final unknownKeys = <String>[];
    final shadowedKeys = <String, String>{};
    for (final MapEntry(:key, :value) in overrides.bySchemaKey.entries) {
      if (value.isEmpty || known.containsKey(key)) continue;
      final winner = registry.shadowed[key];
      if (winner != null) {
        shadowedKeys[key] = winner;
      } else {
        unknownKeys.add(key);
      }
    }

    return PatchResult(
      overridden: overridden,
      unknownOverrideKeys: unknownKeys..sort(),
      shadowedOverrideKeys: shadowedKeys,
      changes: changes,
      dryRun: dryRun,
      report: patchDryRunReport(overrides, registry: registry),
    );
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
    final all = registry ?? buildRegistry();
    final generated = _within(_selectedStems(), _generatedStems(all));
    return AuditStats.of(
      all.all.where(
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
