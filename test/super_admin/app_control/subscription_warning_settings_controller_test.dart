import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/user_app_control_service.dart';
import 'package:my123/super_admin/modules/app_control/controllers/subscription_warning_settings_controller.dart';
import 'package:my123/super_admin/modules/app_control/repositories/subscription_warning_settings_repository.dart';

void main() {
  test('live config updates without recreating the controller', () async {
    final source = _FakeSettingsSource();
    final controller = SubscriptionWarningSettingsController(repository: source)
      ..start();

    source.emit(3);
    await Future<void>.delayed(Duration.zero);
    expect(controller.savedDays, 3);

    source.emit(5);
    await Future<void>.delayed(Duration.zero);
    expect(controller.savedDays, 5);
    expect(controller.draftText, '5');
    controller.dispose();
  });

  test('save rejects values outside one to thirty', () {
    expect(
      SubscriptionWarningSettingsController.validateWarningDays('0'),
      isNotNull,
    );
    expect(
      SubscriptionWarningSettingsController.validateWarningDays('31'),
      isNotNull,
    );
    expect(
      SubscriptionWarningSettingsController.validateWarningDays('5'),
      isNull,
    );
  });

  test('duplicate save taps create only one write', () async {
    final source = _FakeSettingsSource();
    final controller = SubscriptionWarningSettingsController(repository: source)
      ..start();
    source.emit(3);
    await Future<void>.delayed(Duration.zero);
    controller.selectPreset(7);

    final first = controller.save();
    final second = controller.save();
    expect(identical(first, second), isTrue);
    expect(source.writeCount, 1);

    source.completeSave();
    await Future.wait([first, second]);
    expect(controller.savedDays, 7);
    controller.dispose();
  });

  test('remote refresh preserves an unsaved local selection', () async {
    final source = _FakeSettingsSource();
    final controller = SubscriptionWarningSettingsController(repository: source)
      ..start();
    source.emit(3);
    await Future<void>.delayed(Duration.zero);
    controller.selectPreset(14);

    source.emit(5);
    await Future<void>.delayed(Duration.zero);
    expect(controller.savedDays, 5);
    expect(controller.draftDays, 14);
    expect(controller.hasUnsavedChanges, isTrue);
    controller.dispose();
  });
}

class _FakeSettingsSource implements SubscriptionWarningSettingsDataSource {
  final StreamController<UserAppControlConfig> _stream =
      StreamController.broadcast();
  Completer<void>? _save;
  int writeCount = 0;

  void emit(int days) {
    _stream.add(UserAppControlConfig.fromMap({
      'subscriptionExpiryWarningDays': days,
    }));
  }

  void completeSave() => _save?.complete();

  @override
  Stream<UserAppControlConfig> watchSettings() => _stream.stream;

  @override
  Future<void> updateWarningDays(int days) {
    writeCount++;
    _save = Completer<void>();
    return _save!.future;
  }
}
