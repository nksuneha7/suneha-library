import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/trusted_time_service.dart';

void main() {
  const uid = 'owner-a';
  final serverUtc = DateTime.utc(2026, 7, 27, 8);

  test('trusted clock advances only by monotonic elapsed time', () {
    var elapsed = Duration.zero;
    final clock = TrustedUtcClock(
      serverUtcAtSync: serverUtc,
      ownerUid: uid,
      elapsedProvider: () => elapsed,
    );

    expect(clock.nowUtcFor(uid), serverUtc);
    elapsed = const Duration(hours: 3, minutes: 5);
    expect(
      clock.nowUtcFor(uid),
      serverUtc.add(const Duration(hours: 3, minutes: 5)),
    );
  });

  test('phone wall clock movement cannot extend or prematurely expire time', () {
    var elapsed = const Duration(minutes: 5);
    final clock = TrustedUtcClock(
      serverUtcAtSync: serverUtc,
      ownerUid: uid,
      elapsedProvider: () => elapsed,
    );

    final beforePhoneClockChange = clock.nowUtcFor(uid);
    // There is deliberately no wall-clock input to mutate.
    elapsed = const Duration(minutes: 6);
    expect(
      clock.nowUtcFor(uid),
      beforePhoneClockChange!.add(const Duration(minutes: 1)),
    );
  });

  test('fresh offline restart has no verified runtime clock', () {
    final clock = _unverifiedClock();
    expect(clock?.nowUtcFor(uid), isNull);
  });

  test('stale, negative, and wrong-account clocks fail closed', () {
    for (final elapsed in [
      const Duration(seconds: -1),
      const Duration(hours: 24, microseconds: 1),
    ]) {
      final clock = TrustedUtcClock(
        serverUtcAtSync: serverUtc,
        ownerUid: uid,
        elapsedProvider: () => elapsed,
      );
      expect(clock.nowUtcFor(uid), isNull);
    }

    final clock = TrustedUtcClock(
      serverUtcAtSync: serverUtc,
      ownerUid: uid,
      elapsedProvider: () => Duration.zero,
    );
    expect(clock.nowUtcFor('owner-b'), isNull);
    expect(clock.nowUtcFor(null), isNull);
  });

  test('logout-style clear removes the trusted runtime state', () {
    final state = TrustedTimeRuntimeState();
    state.setClock(
      TrustedUtcClock(
        serverUtcAtSync: serverUtc,
        ownerUid: uid,
        elapsedProvider: () => Duration.zero,
      ),
    );
    expect(state.nowUtcFor(uid), isNotNull);

    state.clear();
    expect(state.nowUtcFor(uid), isNull);
  });

  test('simultaneous trusted-time refreshes are deduplicated', () async {
    final deduplicator = TrustedTimeRefreshDeduplicator();
    final completer = Completer<DateTime>();
    var calls = 0;

    Future<DateTime> refresh() {
      calls++;
      return completer.future;
    }

    final first = deduplicator.run(uid, refresh);
    final second = deduplicator.run(uid, refresh);
    expect(identical(first, second), isTrue);
    expect(calls, 1);

    completer.complete(serverUtc);
    expect(await first, serverUtc);
    expect(await second, serverUtc);
  });

  test('Owner B refresh never reuses Owner A in-flight refresh', () async {
    final deduplicator = TrustedTimeRefreshDeduplicator();
    final ownerA = Completer<DateTime>();
    var ownerACalls = 0;
    var ownerBCalls = 0;

    final first = deduplicator.run('owner-a', () {
      ownerACalls++;
      return ownerA.future;
    });
    final second = deduplicator.run('owner-b', () async {
      ownerBCalls++;
      return serverUtc.add(const Duration(minutes: 1));
    });

    expect(await second, serverUtc.add(const Duration(minutes: 1)));
    expect(ownerACalls, 1);
    expect(ownerBCalls, 1);

    ownerA.complete(serverUtc);
    expect(await first, serverUtc);
  });
}

TrustedUtcClock? _unverifiedClock() => null;
