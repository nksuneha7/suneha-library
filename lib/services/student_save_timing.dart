import 'dart:async';

import 'package:flutter/foundation.dart';

/// Debug timings only; never includes student details or reservation tokens.
class StudentSaveTiming {
  final Stopwatch _total = Stopwatch()..start();

  Future<T> measure<T>(String phase, Future<T> Function() operation) async {
    final timer = Stopwatch()..start();
    try {
      return await operation();
    } finally {
      report(phase, timer);
    }
  }

  void report(String phase, Stopwatch timer) {
    if (kDebugMode) {
      debugPrint('[student-save] phase=$phase elapsedMs=${timer.elapsedMilliseconds}');
    }
  }

  void runActivity(Future<void> Function() operation) {
    unawaited(measure('activity_log', operation).catchError(
      (Object error, StackTrace stackTrace) {
        if (kDebugMode) {
          debugPrint(
              '[student-save] phase=activity_log failed type=${error.runtimeType}');
        }
      },
    ));
  }

  void finish() {
    _total.stop();
    if (kDebugMode) {
      debugPrint(
          '[student-save] phase=total elapsedMs=${_total.elapsedMilliseconds}');
    }
  }
}
