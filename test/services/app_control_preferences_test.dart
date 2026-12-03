import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/app_control_preferences.dart';

void main() {
  test('missing receipt preference defaults to true', () {
    expect(showFeeReceiptAfterPaymentFromLibrary(null), isTrue);
    expect(showFeeReceiptAfterPaymentFromLibrary(const {}), isTrue);
  });

  test('only an explicit false disables post-payment receipt', () {
    expect(
      showFeeReceiptAfterPaymentFromLibrary(
        const {'showFeeReceiptAfterPayment': false},
      ),
      isFalse,
    );
    expect(
      showFeeReceiptAfterPaymentFromLibrary(
        const {'showFeeReceiptAfterPayment': true},
      ),
      isTrue,
    );
  });
}
