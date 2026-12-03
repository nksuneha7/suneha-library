import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/play_owner_binding.dart';

void main() {
  test('opaque binding is stable, owner-specific and matches backend vector',
      () {
    final binding = playOwnerBinding('owner-A');
    expect(binding,
        '98335437cf202818493d43387edfcea62763f02b44e0cbda82231c518d50b8ce');
    expect(binding, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(binding, playOwnerBinding('owner-A'));
    expect(binding, isNot(playOwnerBinding('owner-B')));
    expect(binding, isNot(contains('owner-A')));
    expect(() => playOwnerBinding(''), throwsArgumentError);
  });
}
