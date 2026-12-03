import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/user_app_control_service.dart';
import 'package:my123/super_admin/modules/app_control/models/app_settings_model.dart';

void main() {
  test('safe defaults expose supported features and hide unsupported ones', () {
    final owner = UserAppControlConfig.empty().ownerProfile;

    expect(owner.quickActions, isTrue);
    expect(owner.helpSupport, isTrue);
    expect(owner.notifications, isTrue);
    expect(owner.connectedDevices, isFalse);
    expect(owner.invoices, isFalse);
    expect(owner.theme, isFalse);
    expect(owner.language, isFalse);
    expect(owner.canRate, isFalse);
    expect(owner.canOpenPrivacy, isFalse);
  });

  test('admin model round-trips profile controls and configured URLs', () {
    final settings = AppSettingsModel.fromMap({
      'ownerProfile': {
        'quickActions': false,
        'connectedDevices': true,
        'rateUs': true,
        'playStoreUrl': 'https://play.google.com/store/apps/details?id=test',
      },
    });
    final mapped = settings.toMap();
    final owner = Map<String, dynamic>.from(mapped['ownerProfile'] as Map);

    expect(owner['quickActions'], isFalse);
    expect(owner['connectedDevices'], isTrue);
    expect(owner['rateUs'], isTrue);
    expect(owner['playStoreUrl'], contains('play.google.com'));
  });

  test('owner parser requires a valid URL before external row can appear', () {
    final invalid = UserAppControlConfig.fromMap({
      'ownerProfile': {'rateUs': true, 'playStoreUrl': 'not-a-url'},
    }).ownerProfile;
    final valid = UserAppControlConfig.fromMap({
      'ownerProfile': {
        'rateUs': true,
        'playStoreUrl': 'https://play.google.com/store/apps/details?id=test',
      },
    }).ownerProfile;

    expect(invalid.canRate, isFalse);
    expect(valid.canRate, isTrue);
  });
}
