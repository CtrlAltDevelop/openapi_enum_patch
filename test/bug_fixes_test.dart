import 'dart:io';

import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('oep_bugs_'));
  tearDown(() => root.deleteSync(recursive: true));

  File write(String path, String content) => File(p.join(root.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  ReorganizeResult reorganize(String output) =>
      const ModelReorganizer(groups: {'crm': 'Crm'}).run(
        modelsDir: Directory(p.join(root.path, output, 'models')),
        apiDir: Directory(p.join(root.path, output)),
        rewriteRoots: [Directory(p.join(root.path, 'lib'))],
      );

  test('reorganize rewrites imports of a custom output directory', () {
    write('lib/api/models/crm_user.dart', 'class CrmUser {}');
    final app = write(
      'lib/app.dart',
      "import 'package:app/api/models/crm_user.dart';\n",
    );

    reorganize('lib/api');

    expect(
      app.readAsStringSync(),
      "import 'package:app/api/models/crm/user.dart';\n",
    );
  });

  test('reorganize leaves identifiers that only share a prefix', () {
    write('lib/api/models/crm_user.dart', 'class CrmUser {}');
    final app = write(
      'lib/app.dart',
      'class CrmUserService {}\n'
          r'CrmUser a; CrmUserMapper b; CrmUserCopyWith<$R> c; '
          r'$CrmUserCopyWith d;'
          '\n',
    );

    reorganize('lib/api');

    expect(
      app.readAsStringSync(),
      'class CrmUserService {}\n'
      r'User a; UserMapper b; UserCopyWith<$R> c; $UserCopyWith d;'
      '\n',
    );
  });

  EnumPatcher patcher() => EnumPatcher(
        root: root.path,
        config: const SwaggerParserConfig(
          outputDirectory: 'lib/api',
          useFlutterCompute: false,
          schemes: [SchemeConfig(name: 'svc', schemaPath: 'schema.json')],
        ),
      );

  test('patch gives existing enum files the export-declared names', () {
    write(
      'schema.json',
      '{"components":{"schemas":{"Svc.Level":{"type":"integer",'
          '"enum":[0,1],"x-enum-varnames":["low","high"]}}}}',
    );
    final file = write(
      'lib/api/models/svc_level.dart',
      '@MappableEnum()\nenum SvcLevel { value0, value1 }\n',
    );

    final result = patcher().patch(const EnumOverrides.empty());

    expect(file.readAsStringSync(), contains('  low,'));
    expect(result.overridden, {'svc_level': 'export names'});
  });

  test('patch leaves an export-named enum of another serializer alone', () {
    write(
      'schema.json',
      '{"components":{"schemas":{"Svc.Level":{"type":"integer",'
          '"enum":[0],"x-enum-varnames":["low"]}}}}',
    );
    const content = '@JsonEnum()\nenum SvcLevel { value0 }\n';
    final file = write('lib/api/models/svc_level.dart', content);

    patcher().patch(const EnumOverrides.empty());

    expect(file.readAsStringSync(), content);
  });

  Map<String, Object?> polymorphic() => const SchemaCodec().decode('''
{"components":{"schemas":{
  "Pet":{"oneOf":[{"\$ref":"#/components/schemas/Cat"}],
    "discriminator":{"propertyName":"kind","mapping":{
      "cat":"#/components/schemas/Cat","kitty":"Cat","x":"Elsewhere"}}},
  "Cat":{"type":"object"}}}}''');

  Object? mappingOf(Map<String, Object?> document, String schema) =>
      ((((document['components']! as Map)['schemas'] as Map)[schema]
          as Map)['discriminator'] as Map)['mapping'];

  test('normalize rewrites discriminator.mapping', () {
    final document = polymorphic();

    const SchemaNormalizer().normalize(document, namespacePrefix: 'Svc');

    expect(mappingOf(document, 'Svc.Pet'), {
      'cat': '#/components/schemas/Svc.Cat',
      'kitty': 'Svc.Cat',
      'x': 'Elsewhere',
    });
  });

  test('prepare renames rewrite discriminator.mapping', () {
    final document = polymorphic();

    const SchemaPreparer().prepare(
      document,
      const SchemaPrep(renameSchemas: {'Cat': 'Feline'}),
    );

    expect(mappingOf(document, 'Pet'), {
      'cat': '#/components/schemas/Feline',
      'kitty': 'Feline',
      'x': 'Elsewhere',
    });
  });

  test('renaming onto a different existing component is refused', () {
    final document = const SchemaCodec().decode(
      '{"components":{"schemas":{'
      '"A":{"type":"string"},"B":{"type":"integer"}}}}',
    );

    expect(
      () => const SchemaPreparer().prepare(
        document,
        const SchemaPrep(renameSchemas: {'A': 'B'}),
      ),
      throwsA(isA<SchemaPrepFormatException>()),
    );
    expect((document['components']! as Map)['schemas'], hasLength(2));
  });

  test('renaming onto an identical component still collapses', () {
    final document = const SchemaCodec().decode(
      '{"components":{"schemas":{'
      '"A":{"type":"string","title":"a"},"B":{"type":"string"}}}}',
    );

    const SchemaPreparer().prepare(
      document,
      const SchemaPrep(renameSchemas: {'A': 'B'}),
    );

    expect((document['components']! as Map)['schemas'], hasLength(1));
  });
}
