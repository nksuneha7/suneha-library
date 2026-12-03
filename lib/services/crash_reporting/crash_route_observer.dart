import 'package:flutter/material.dart';

import 'crash_reporting_service.dart';

class CrashRouteObserver extends NavigatorObserver {
  CrashRouteObserver(this.service);

  final CrashReportingService service;

  void _track(Route<dynamic>? route) {
    if (route == null) return;
    final routeName = route.settings.name ?? route.runtimeType.toString();
    service.setScreen(routeName: routeName, screenName: routeName);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _track(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _track(previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _track(newRoute);
}
