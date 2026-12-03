import 'dart:async';

import 'owner_session_lifecycle_service.dart';

enum DashboardLoadStatus { loaded, failed, stale }

class DashboardLoadResult<T> {
  const DashboardLoadResult._({
    required this.status,
    this.data,
    this.error,
    this.stackTrace,
  });

  const DashboardLoadResult.loaded(T data)
      : this._(status: DashboardLoadStatus.loaded, data: data);

  const DashboardLoadResult.failed(Object error, StackTrace stackTrace)
      : this._(
          status: DashboardLoadStatus.failed,
          error: error,
          stackTrace: stackTrace,
        );

  const DashboardLoadResult.stale() : this._(status: DashboardLoadStatus.stale);

  final DashboardLoadStatus status;
  final T? data;
  final Object? error;
  final StackTrace? stackTrace;
}

class DashboardLoadCoordinator<T> {
  int _requestVersion = 0;
  bool _disposed = false;

  Future<DashboardLoadResult<T>> load({
    required OwnerSessionToken session,
    required bool Function(OwnerSessionToken session) isCurrentSession,
    required Future<T> Function() loadData,
    Future<void> Function()? runMaintenance,
    void Function(Object error, StackTrace stackTrace)? onMaintenanceError,
  }) async {
    final requestVersion = ++_requestVersion;
    if (runMaintenance != null) {
      unawaited(
        _runMaintenance(runMaintenance, onMaintenanceError),
      );
    }

    try {
      final data = await loadData();
      if (!_isCurrent(
        requestVersion,
        session,
        isCurrentSession,
      )) {
        return const DashboardLoadResult.stale();
      }
      return DashboardLoadResult.loaded(data);
    } catch (error, stackTrace) {
      if (!_isCurrent(
        requestVersion,
        session,
        isCurrentSession,
      )) {
        return const DashboardLoadResult.stale();
      }
      return DashboardLoadResult.failed(error, stackTrace);
    }
  }

  void invalidate() {
    _requestVersion++;
  }

  void dispose() {
    _disposed = true;
    invalidate();
  }

  bool _isCurrent(
    int requestVersion,
    OwnerSessionToken session,
    bool Function(OwnerSessionToken session) isCurrentSession,
  ) {
    return !_disposed &&
        requestVersion == _requestVersion &&
        isCurrentSession(session);
  }

  Future<void> _runMaintenance(
    Future<void> Function() operation,
    void Function(Object error, StackTrace stackTrace)? onError,
  ) async {
    try {
      await operation();
    } catch (error, stackTrace) {
      onError?.call(error, stackTrace);
    }
  }
}
