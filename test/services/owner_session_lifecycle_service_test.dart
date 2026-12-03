import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/owner_session_lifecycle_service.dart';

void main() {
  test('logout invalidates Owner A and clears owner-scoped runtime state', () {
    var cleanupCount = 0;
    final runtime = OwnerSessionRuntime(
      initialUid: 'owner-a',
      onTransition: (_, __) => cleanupCount++,
    );
    final ownerA = runtime.synchronize('owner-a');

    final signedOut = runtime.synchronize(null);

    expect(cleanupCount, 1);
    expect(signedOut.uid, isNull);
    expect(runtime.isCurrent(ownerA, null), isFalse);
  });

  test('Owner B receives a fresh generation without restarting the app', () {
    final runtime = OwnerSessionRuntime(initialUid: 'owner-a');
    final ownerA = runtime.synchronize('owner-a');
    runtime.synchronize(null);
    final ownerB = runtime.synchronize('owner-b');

    expect(ownerB.uid, 'owner-b');
    expect(ownerB.generation, greaterThan(ownerA.generation));
    expect(runtime.isCurrent(ownerB, 'owner-b'), isTrue);
    expect(runtime.isCurrent(ownerA, 'owner-b'), isFalse);
  });

  test('same-owner auth emissions do not create duplicate generations', () {
    var cleanupCount = 0;
    final runtime = OwnerSessionRuntime(
      initialUid: 'owner-a',
      onTransition: (_, __) => cleanupCount++,
    );

    final first = runtime.synchronize('owner-a');
    final second = runtime.synchronize('owner-a');

    expect(second.generation, first.generation);
    expect(cleanupCount, 0);
  });

  test('A to B to A switching invalidates every older token', () {
    final runtime = OwnerSessionRuntime(initialUid: 'owner-a');
    final firstA = runtime.synchronize('owner-a');
    runtime.synchronize(null);
    final ownerB = runtime.synchronize('owner-b');
    runtime.synchronize(null);
    final secondA = runtime.synchronize('owner-a');

    expect(runtime.isCurrent(firstA, 'owner-a'), isFalse);
    expect(runtime.isCurrent(ownerB, 'owner-a'), isFalse);
    expect(runtime.isCurrent(secondA, 'owner-a'), isTrue);
  });

  test('offline state cannot make a previous-owner token current again', () {
    final runtime = OwnerSessionRuntime(initialUid: 'owner-a');
    final ownerA = runtime.synchronize('owner-a');
    runtime.synchronize(null);
    final ownerB = runtime.synchronize('owner-b');

    expect(runtime.isCurrent(ownerA, 'owner-b'), isFalse);
    expect(runtime.isCurrent(ownerB, 'owner-b'), isTrue);
  });

  test('login after a clean signed-out state does not clear fresh Owner B data',
      () {
    expect(
      shouldClearOwnerRuntimeForAuthTransition(
        previousUid: null,
        nextUid: 'owner-b',
      ),
      isFalse,
    );
    expect(
      shouldClearOwnerRuntimeForAuthTransition(
        previousUid: 'owner-a',
        nextUid: 'owner-b',
      ),
      isTrue,
    );
  });
}
