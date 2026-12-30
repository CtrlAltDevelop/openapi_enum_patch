import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:test/test.dart';

void main() {
  Map<String, Object?> document() => const SchemaCodec().decode(
        '{"components":{"schemas":{"S":{"type":"integer",'
        '"enum":[0,-1,null],"x-enumNames":["off","gone","none"]}}}}',
      );
  Map<Object?, Object?> schema(Map<String, Object?> d) =>
      ((d['components']! as Map)['schemas'] as Map)['S'] as Map;
  bool name(Map<String, Object?> d, EnumOverrides overrides) => nameEnums(
        d,
        registry: const RegistryBuilder().build([d]),
        overrides: overrides,
      );

  const overrides = EnumOverrides({
    'S': EnumOverride(names: {0: 'IDLE'}, extra: [5]),
  });

  test('writes one label per position, extras included, and is stable', () {
    final d = document();

    expect(name(d, overrides), isTrue);
    expect(schema(d)['enum'], [0, -1, null, 5]);
    expect(
      schema(d)['x-enum-varnames'],
      ['idle', 'gone', 'null', 'field5'],
    );
    expect(schema(d).containsKey('x-enumNames'), isFalse);
    expect(name(d, overrides), isFalse);
  });

  test('removing an override restores what the export wrote', () {
    final d = document();
    name(d, overrides);
    name(d, const EnumOverrides.empty());

    expect(schema(d)['enum'], [0, -1, null]);
    expect(schema(d)['x-enum-varnames'], ['off', 'gone', 'null']);
    expect(
      const RegistryBuilder().build([d]).bySchemaKey('S')!.schemaNames,
      {0: 'off', -1: 'gone'},
    );
  });
}
