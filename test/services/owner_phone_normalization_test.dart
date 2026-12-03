import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/owner_phone_normalization.dart';

void main() {
  test('Indian phone variants share one canonical login representation', () {
    expect(normalizeOwnerPhone('9999999999'), '+919999999999');
    expect(normalizeOwnerPhone('+919999999999'), '+919999999999');
    expect(normalizeOwnerPhone('91 99999 99999'), '+919999999999');
  });

  test('invalid short phone is not changed into a login alias', () {
    expect(normalizeOwnerPhone('123'), '123');
    expect(isLikelyOwnerPhone('123'), isFalse);
  });
}
