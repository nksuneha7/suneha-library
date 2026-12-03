import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/crash_reporting/crash_source_location.dart';

void main() {
  test('parses a standard application frame', () {
    final location = CrashSourceLocationParser.parse(
      '#0 SomeClass.someMethod '
      '(package:my123/screens/example.dart:123:45)',
    );

    expect(location?.file, 'lib/screens/example.dart');
    expect(location?.function, 'SomeClass.someMethod');
    expect(location?.line, 123);
    expect(location?.column, 45);
  });

  test('skips framework frames and selects the first app frame', () {
    final location = CrashSourceLocationParser.parse('''
#0 Element.markNeedsBuild (package:flutter/src/widgets/framework.dart:400:2)
#1 _StudentViewScreenState._openReceipt (package:my123/screens/student_view_screen.dart:657:18)
''');

    expect(location?.file, 'lib/screens/student_view_screen.dart');
    expect(location?.function, '_StudentViewScreenState._openReceipt');
  });

  test('ignores asynchronous suspension lines', () {
    final location = CrashSourceLocationParser.parse('''
<asynchronous suspension>
#1 FeeService.submit (package:my123/services/fee_service.dart:44:9)
''');

    expect(location?.function, 'FeeService.submit');
  });

  test('empty stack returns null safely', () {
    expect(CrashSourceLocationParser.parse(''), isNull);
    expect(CrashSourceLocationParser.parse(null), isNull);
  });

  test('malformed stack returns null safely', () {
    expect(CrashSourceLocationParser.parse('not a Dart stack frame'), isNull);
    expect(
      CrashSourceLocationParser.parse(
        '#0 bad (package:my123/screens/example.dart:not-a-line:4)',
      ),
      isNull,
    );
  });

  test('dependency frame is not selected over an app-owned frame', () {
    final location = CrashSourceLocationParser.parse('''
#0 FirebaseFirestore.get (package:cloud_firestore/src/firestore.dart:20:4)
#1 ReceiptController.load (package:my123/screens/receipt.dart:81:12)
''');

    expect(location?.file, 'lib/screens/receipt.dart');
    expect(location?.function, 'ReceiptController.load');
  });
}
