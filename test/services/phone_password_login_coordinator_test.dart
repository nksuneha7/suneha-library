import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/phone_password_login_coordinator.dart';

void main() {
  test('phone login sends credentials only to secure token backend', () async {
    final coordinator = PhonePasswordLoginCoordinator<String>();
    String? requestedPhone;
    String? requestedPassword;
    String? receivedToken;

    final result = await coordinator.login(
      phone: '+919999999999',
      password: 'existing-password',
      requestCustomToken: (phone, password) async {
        requestedPhone = phone;
        requestedPassword = password;
        return 'custom-token';
      },
      signInWithCustomToken: (token) async {
        receivedToken = token;
        return 'owner-a';
      },
    );

    expect(requestedPhone, '+919999999999');
    expect(requestedPassword, 'existing-password');
    expect(receivedToken, 'custom-token');
    expect(result, 'owner-a');
  });

  test('stale phone token cannot authenticate after a newer request', () async {
    final coordinator = PhonePasswordLoginCoordinator<String>();
    final firstToken = Completer<String>();
    var signInCalls = 0;

    final first = coordinator.login(
      phone: '+919999999999',
      password: 'first-password',
      requestCustomToken: (_, __) => firstToken.future,
      signInWithCustomToken: (_) async {
        signInCalls++;
        return 'owner-a';
      },
    );
    final second = coordinator.login(
      phone: '+918888888888',
      password: 'second-password',
      requestCustomToken: (_, __) async => 'second-token',
      signInWithCustomToken: (_) async {
        signInCalls++;
        return 'owner-b';
      },
    );

    expect(await second, 'owner-b');
    firstToken.complete('stale-token');
    await expectLater(first, throwsA(isA<StalePhoneLoginException>()));
    expect(signInCalls, 1);
  });

  test('another login method can invalidate a pending phone token', () async {
    final coordinator = PhonePasswordLoginCoordinator<String>();
    final token = Completer<String>();
    var signedIn = false;
    final pending = coordinator.login(
      phone: '+919999999999',
      password: 'password',
      requestCustomToken: (_, __) => token.future,
      signInWithCustomToken: (_) async {
        signedIn = true;
        return 'owner-a';
      },
    );

    coordinator.invalidate();
    token.complete('stale-token');

    await expectLater(pending, throwsA(isA<StalePhoneLoginException>()));
    expect(signedIn, isFalse);
  });
}
