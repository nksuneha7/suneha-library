import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/crash_reporting/crash_data_sanitizer.dart';
import 'package:my123/services/crash_reporting/crash_fingerprint_service.dart';
import 'package:my123/services/crash_reporting/crash_report_payload.dart';

void main() {
  group('CrashDataSanitizer', () {
    const sanitizer = CrashDataSanitizer();

    test('redacts email, phone, OTP, tokens, and URL query values', () {
      final value = sanitizer.sanitizeMessage(
        'a@b.com +919876543210 OTP: 123456 Bearer secret.token '
        'access_token=abcd https://host/path?token=secret',
      );
      expect(value, contains('[REDACTED_EMAIL]'));
      expect(value, contains('[REDACTED_PHONE]'));
      expect(value, contains('[REDACTED_OTP]'));
      expect(value, contains('[REDACTED_TOKEN]'));
      expect(value, contains('[REDACTED_QUERY]'));
      expect(value, isNot(contains('123456')));
      expect(value, isNot(contains('secret.token')));
    });

    test('redacts Windows and Unix user-local paths', () {
      final value = sanitizer.sanitizeStack(
        r'#0 work (C:\Users\owner\private\source.dart:10:2)'
        '\n#1 next (/home/owner/private/source.dart:20:4)',
      );
      expect(value, isNot(contains(r'C:\Users\owner')));
      expect(value, isNot(contains('/home/owner')));
      expect(value, contains('[REDACTED_LOCAL_PATH]'));
    });

    test('normalizes line endings and enforces maximum lengths', () {
      expect(sanitizer.sanitizeMessage('a\r\nb\rc'), 'a\nb\nc');
      expect(
        sanitizer.sanitizeMessage(List.filled(900, 'x').join()).length,
        CrashDataSanitizer.maxMessageLength,
      );
      expect(
        sanitizer.sanitizeStack(List.filled(15000, 'x').join()).length,
        CrashDataSanitizer.maxStackLength,
      );
    });

    test('rejects arbitrary context fields through an allowlist', () {
      final result = sanitizer.sanitizeContext({
        'screenName': 'fees',
        'studentName': 'prohibited',
        'amount': 100,
      });
      expect(result, {'screenName': 'fees'});
    });
  });

  group('CrashFingerprintService', () {
    const service = CrashFingerprintService();

    String fingerprint(
        {String message = 'Failed record 123',
        String stack = '#0 method (a.dart:12:4)'}) {
      return service.create(
        errorType: 'StateError',
        message: message,
        stackTrace: stack,
        routeName: '/fees',
        moduleName: 'fees',
        platform: 'android',
      );
    }

    test('equivalent changing numeric details stay grouped', () {
      expect(
          fingerprint(),
          fingerprint(
              message: 'Failed record 999', stack: '#0 method (a.dart:99:8)'));
    });

    test('different root causes produce different fingerprints', () {
      expect(fingerprint(), isNot(fingerprint(message: 'Permission denied')));
    });

    test('owner and device are not fingerprint inputs', () {
      final first = fingerprint();
      final second = fingerprint();
      expect(first, second);
      expect(first.length, 64);
    });
  });

  group('CrashReportPayload', () {
    test('round trips, copies, formats device identity, and compares by value',
        () {
      final payload = _payload();
      final restored =
          CrashReportPayload.fromMap(payload.toMap().cast<String, dynamic>());
      expect(restored, payload);
      expect(payload.deviceDisplayName, 'Samsung SM-A146B');
      expect(payload.shortInstallId, '...A91F');
      expect(payload.copyWith(status: CrashReportStatus.resolved).status,
          CrashReportStatus.resolved);
    });

    test('parses all statuses and rejects malformed maps', () {
      for (final status in CrashReportStatus.values) {
        expect(CrashReportStatusValue.parse(status.name), status);
      }
      final malformed = _payload().toMap()..['fatal'] = 'yes';
      expect(
          () => CrashReportPayload.fromMap(malformed.cast<String, dynamic>()),
          throwsFormatException);
      expect(
          () => CrashReportStatusValue.parse('closed'), throwsFormatException);
    });

    test('schema and maximum lengths are validated', () {
      expect(_payload().isValid, isTrue);
      expect(_payload(errorMessage: List.filled(501, 'x').join()).isValid,
          isFalse);
    });
  });
}

CrashReportPayload _payload({String errorMessage = 'Safe error'}) {
  return CrashReportPayload(
    fingerprint: List.filled(64, 'a').join(),
    ownerUid: 'owner-1',
    libraryId: 'default_library',
    deviceInstallId: '0123456789012345678901234567A91F',
    deviceManufacturer: 'Samsung',
    deviceModel: 'SM-A146B',
    platform: 'android',
    androidVersion: '15',
    androidSdkInt: 35,
    appVersion: '2.3.0',
    buildNumber: '45',
    environment: 'debug',
    routeName: '/fees',
    screenName: 'fees',
    moduleName: 'fees',
    operationName: 'load',
    errorType: 'StateError',
    errorMessage: errorMessage,
    stackTrace: '#0 method (a.dart:12:4)',
    fatal: false,
    source: 'test',
  );
}
